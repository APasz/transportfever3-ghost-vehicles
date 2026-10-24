"""Check the mod using the installed game's Teal compiler and Lua 5.3."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from check_descriptions import DescriptionParser, MARKUP_PATTERN, game_locales, validate_catalogue
from mod_footer import read_source_url, render_footer, split_footer
from mod_metadata import load_object, validate_metadata_localisations, with_translations


def check_localization(mod_root: Path, game_root: Path) -> None:
    locales = game_locales(game_root)
    languages, keys = validate_catalogue(mod_root / "strings.json", locales)
    texts = validate_metadata_localisations(load_object(mod_root / "_metadata/modinfo.json"), locales)
    catalogue_locales = load_object(mod_root / "strings.json").keys()
    assert texts.keys() == catalogue_locales, "Metadata and UI languages must match"
    for locale, text in texts.items():
        for field, value in text.items():
            assert not MARKUP_PATTERN.search(value), f"{locale}.{field}: metadata must be plain text"
    description = (mod_root / "_metadata/description.html").read_text()
    parser = DescriptionParser()
    parser.feed(description)
    parser.finish()
    body, footer = split_footer(description)
    assert footer == render_footer(read_source_url(mod_root)), "Description must use the shared footer"
    assert description == with_translations(body, texts).rstrip() + "\n\n" + footer, (
        "Description translations differ from metadata; regenerate with the shared footer tool"
    )
    print(f"Localisation: {languages} languages, {keys} UI strings each; metadata, HTML and shared footer: OK")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game-dir", type=Path, required=True)
    parser.add_argument("--build", action="store_true", help="Regenerate mod parameters and the Lua script resource")
    args = parser.parse_args()
    mod_root = Path(__file__).resolve().parents[1]
    for link, target in (
        ("logging_def.d.tl", "logging_def.d.tl"),
        ("content/ghost_vehicles/logging.lua", "content/logging.lua"),
    ):
        path = mod_root / link
        assert path.is_symlink() and path.resolve(strict=True) == (
            mod_root.parent / "_logging" / target
        ).resolve(strict=True), f"Expected a symlink to the shared logger: {link}"
    manifest = json.loads((mod_root / "mod.json").read_text())
    # TpF3's JSON reader requires doubles if other parameters specify numeric choices.
    for definition in manifest["params"]:
        assert all(type(value) is float for value in definition.get("numbers", [])), (
            "Mod parameter numbers must be JSON doubles (for example, 50.0)"
        )
    for mask in (mod_root / "content").rglob("*_cblend@2x.tga"):
        icon = mask.with_name(mask.name.replace("_cblend", ""))
        icon_width, icon_height, _ = struct.unpack_from("<HHB", icon.read_bytes(), 12)
        width, height, depth = struct.unpack_from("<HHB", mask.read_bytes(), 12)
        assert (width, height, depth) == (icon_width, icon_height, 8)

    with tempfile.TemporaryDirectory(prefix="ghost-vehicles-check-") as directory:
        temporary_root = Path(directory)
        with ZipFile(args.game_dir / "base/content/base.zip") as archive:
            for name in ("tl.lua", "model_metadata_util.lua"):
                (temporary_root / name).write_bytes(archive.read("base/" + name))
        for reference, kind, model in (
            ("plane", "plane", "junkers_ju_52"),
            ("plane_performance", "plane", "fokker_100"),
            ("helicopter", "helicopter", "bell_47"),
            ("helicopter_performance", "helicopter", "bell_206_l_long_ranger"),
            ("tram", "tram", "caf_urbos3"),
            ("ship", "ship", "oita_hovercraft"),
            ("waggon", "waggon", "liquid_3_uglx"),
        ):
            with ZipFile(args.game_dir / f"base/content/vehicle/{kind}/{model}.zip") as archive:
                (temporary_root / f"{reference}_reference.mdl").write_bytes(archive.read(f"{model}/{model}.mdl"))
        subprocess.run(
            [
                "lua5.3", str(mod_root / "tools/check.lua"),
                str(args.game_dir.resolve()), str(mod_root), str(temporary_root),
                "build" if args.build else "check",
            ],
            check=True,
        )
        parameters = json.loads((temporary_root / "mod_params.json").read_text())
        if args.build:
            manifest["params"] = parameters
            (mod_root / "mod.json").write_text(json.dumps(manifest, indent=4) + "\n")
        assert manifest["params"] == parameters, "Mod parameters are stale; run tools/check.py --build"
    for path in mod_root.rglob("*.json"):
        json.loads(path.read_text())
    check_localization(mod_root, args.game_dir)
    catalog: dict[str, str] = json.loads((mod_root / "strings.json").read_text())["en"]
    text = (mod_root / "mod.json").read_text() + "".join(
        path.read_text() for path in (mod_root / "content").rglob("*.tl")
    )
    assert set(re.findall(r'"(APASZ_GHOST_[A-Z_]+)"', text)) == catalog.keys()
    for phase, expected_function in (("runScript", "runFn"), ("postRunScript", "postRunFn")):
        resource, separator, function = manifest[phase]["fileName"].partition("@")
        assert separator and function == expected_function
        prefix = manifest["modId"] + "::/"
        assert resource.startswith(prefix)
        script_path = mod_root / "content" / (resource.removeprefix(prefix) + ".lua")
        assert script_path.is_file(), f"Missing native Lua script resource: {script_path}"
    print("Manifest, translations, icon masks, and shared logger symlinks: OK")


if __name__ == "__main__":
    main()
