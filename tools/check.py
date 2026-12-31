"""Check Ghost Vehicles with the game's Teal compiler and Lua 5.3."""

from __future__ import annotations

import argparse
import json
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import cast
from zipfile import ZipFile

MOD_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(MOD_ROOT.parent / "tools"))
from check_descriptions import (
    MARKUP_PATTERN,
    DescriptionParser,
    game_locales,
    validate_catalogue,
)
from mod_footer import read_source_url, render_footer, split_footer
from mod_metadata import (
    load_object,
    require_text,
    validate_metadata_localisations,
    with_translations,
)

SCRIPT_NAME = "mod.script"
ICON_SIZES = {
    "_store.tga": 112,
    "_icon_small@2x.tga": 112,
    "_icon_small_cblend@2x.tga": 112,
    "_icon20@2x.tga": 40,
    "_icon20_cblend@2x.tga": 40,
}


def check_localization(mod_root: Path, game_root: Path, used: set[str]) -> None:
    locales = game_locales(game_root)
    strings = mod_root / "strings.json"
    languages, keys = validate_catalogue(strings, locales)
    catalogues = load_object(strings)
    texts = validate_metadata_localisations(
        load_object(mod_root / "_metadata/modinfo.json"), locales
    )
    if texts.keys() != catalogues.keys():
        raise ValueError("Metadata and UI languages must match")
    for locale, text in texts.items():
        for field, value in text.items():
            if not isinstance(value, str) or MARKUP_PATTERN.search(value):
                raise ValueError(f"Use plain text in {locale}.{field}")

    english = cast(dict[str, str], catalogues["en"])
    if used != english.keys():
        raise ValueError(
            f"Missing UI keys {sorted(used - english.keys())}. Unused keys {sorted(english.keys() - used)}."
        )

    description = (mod_root / "_metadata/description.html").read_text(encoding="utf-8")
    parser = DescriptionParser()
    parser.feed(description)
    parser.finish()
    body, footer = split_footer(description)
    if footer != render_footer(read_source_url(mod_root)):
        raise ValueError("Use the shared description footer")
    if description != with_translations(body, texts).rstrip() + "\n\n" + footer:
        raise ValueError("Regenerate the description translations from modinfo.json")
    print(
        f"Checked {keys} UI strings in {languages} languages, metadata, HTML and the shared footer."
    )


def check_icon(icon: Path) -> None:
    """Check the TGA header and every raw or run-length encoded pixel packet."""
    size = next(
        (size for suffix, size in ICON_SIZES.items() if icon.name.endswith(suffix)),
        None,
    )
    if size is None:
        raise ValueError(f"Unexpected icon name in {icon}")
    data = icon.read_bytes()
    if len(data) < 18:
        raise ValueError(f"Truncated TGA header in {icon}")
    mask = "_cblend" in icon.name
    width, height, depth = struct.unpack_from("<HHB", data, 12)
    if (width, height, depth) != (size, size, 8 if mask else 32):
        raise ValueError(f"Incorrect dimensions or pixel depth in {icon}")
    image_type = data[2]
    if data[1] or image_type not in ((3, 11) if mask else (2, 10)):
        raise ValueError(f"Expected a grayscale mask or RGBA icon in {icon}")
    if data[17] & 0x0F != (0 if mask else 8):
        raise ValueError(f"Incorrect alpha depth in {icon}")
    if mask and not icon.with_name(icon.name.replace("_cblend", "")).is_file():
        raise ValueError(f"No matching icon for {icon}")

    offset = 18 + data[0]
    remaining = width * height
    while remaining:
        count = remaining
        repeated = False
        if image_type in (10, 11):
            if offset >= len(data):
                raise ValueError(f"Missing TGA packet in {icon}")
            header = data[offset]
            offset += 1
            count = (header & 0x7F) + 1
            repeated = bool(header & 0x80)
        end = offset + (1 if repeated else count) * (depth // 8)
        if count > remaining or end > len(data):
            raise ValueError(f"Incorrect TGA pixel count in {icon}")
        if mask and any(data[offset:end]):
            raise ValueError(f"Use a black colour mask in {icon}")
        remaining -= count
        offset = end


def check_resources(mod_root: Path, manifest: dict[str, object]) -> None:
    for link, target in (
        ("logging_def.d.tl", "logging_def.d.tl"),
        ("content/ghost_vehicles/logging.lua", "content/logging.lua"),
    ):
        path = mod_root / link
        if not path.is_symlink() or not path.samefile(
            mod_root.parent / "_logging" / target
        ):
            raise ValueError(f"Link {link} to the shared logger")
    for phase, function in (("runScript", "runFn"), ("postRunScript", "postRunFn")):
        resource = manifest.get(phase)
        expected = f"{manifest['modId']}::/{SCRIPT_NAME}@{function}"
        if (
            not isinstance(resource, dict)
            or "fileName" not in resource
            or resource["fileName"] != expected
        ):
            raise ValueError(f"Set {phase}.fileName to {expected}")
    icons = sorted((mod_root / "content/vehicle").rglob("*.tga"))
    if not icons:
        raise ValueError("No vehicle icons found")
    for icon in icons:
        check_icon(icon)
    print(
        f"Checked {len(icons)} vehicle icons, script hooks and logger links.",
        flush=True,
    )


def extract_references(game_root: Path, destination: Path) -> None:
    content = game_root / "base/content"
    modules = {
        "base": (
            "tl.lua",
            "mod.lua",
            "base_mod.lua",
            "post_run_util.tl",
            "filefilterutil.lua",
            "metadataanimationutil.lua",
            "model_metadata_util.lua",
            "vehicle_metadata_util.lua",
            "vehicle_stats_data.lua",
        ),
        "scripts": ("mathutil.lua", "stringutil.lua", "mat4.tl", "vec3.tl", "vec4.tl"),
        "gui": ("line_vehicle_mgmt/vehicle_store_util.tl",),
    }
    for folder, names in modules.items():
        with ZipFile(content / f"{folder}.zip") as archive:
            for name in names:
                _ = archive.extract(f"{folder}/{name}", destination)
    for reference, kind, model in (
        ("plane", "plane", "junkers_ju_52"),
        ("plane_performance", "plane", "fokker_100"),
        ("helicopter", "helicopter", "bell_47"),
        ("helicopter_performance", "helicopter", "bell_206_l_long_ranger"),
        ("tram", "tram", "caf_urbos3"),
        ("locomotive", "train", "br_246_traxx"),
        ("flatbed", "waggon", "flatbed_5_rnoos644"),
        ("ship", "ship", "oita_hovercraft"),
        ("waggon", "waggon", "liquid_3_uglx"),
    ):
        with ZipFile(content / f"vehicle/{kind}/{model}.zip") as archive:
            _ = (destination / f"{reference}_reference.mdl").write_bytes(
                archive.read(f"{model}/{model}.mdl")
            )


def teal_sources(root: Path) -> list[Path]:
    """Load declarations before checking the modules and entry points."""
    return [
        path.relative_to(root)
        for pattern in ("*.d.tl", "content/**/*.tl", "src/**/*.tl")
        for path in sorted(root.glob(pattern))
        if path.is_file()
    ]


def check_mod(mod_root: Path, game_root: Path, build: bool) -> None:
    manifest_path = mod_root / "mod.json"
    manifest = load_object(manifest_path)
    mod_id = require_text(manifest.get("modId"), "modId")
    check_resources(mod_root, manifest)
    with tempfile.TemporaryDirectory(prefix="ghost-vehicles-check-") as directory:
        temporary = Path(directory)
        extract_references(game_root, temporary)
        _ = subprocess.run(
            [
                "lua5.3",
                mod_root / "tools/check.lua",
                mod_root,
                temporary,
                mod_id,
                *teal_sources(mod_root),
            ],
            env={**os.environ, "TF3_GAME_DIR": str(game_root)},
            check=True,
        )
        script = (temporary / f"{SCRIPT_NAME}.lua").read_bytes()
        parameters = (temporary / "mod_params.json").read_text(encoding="utf-8")
        used = (temporary / "ui_keys.txt").read_text(encoding="utf-8").splitlines()

    check_localization(mod_root, game_root, set(used))
    runtime = mod_root / "content" / f"{SCRIPT_NAME}.lua"
    # Compare JSON types too. Python considers False, 0 and 0.0 equal.
    generated = cast(list[object], json.loads(parameters))
    stale_params = json.dumps(manifest.get("params"), sort_keys=True) != json.dumps(
        generated, sort_keys=True
    )
    stale_script = not runtime.is_file() or runtime.read_bytes() != script
    if not build and (stale_params or stale_script):
        raise ValueError(
            "Generated files are missing or stale. Run tools/check.py --build."
        )
    if stale_params:
        manifest["params"] = generated
        _ = manifest_path.write_text(
            json.dumps(manifest, indent=4) + "\n", encoding="utf-8"
        )
    if stale_script:
        _ = runtime.write_bytes(script)
    print("The manifest and Lua script match the Teal source.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    _ = parser.add_argument(
        "--game-dir",
        type=Path,
        default=os.getenv("TF3_GAME_DIR") or None,
    )
    _ = parser.add_argument(
        "--build",
        action="store_true",
        help="Update the parameters and Lua script after validation",
    )
    args = parser.parse_args()
    game_root = cast(Path | None, args.game_dir)
    if game_root is None:
        game_root = (
            Path.home() / ".local/share/Steam/steamapps/common/Transport Fever 3"
        )
    check_mod(MOD_ROOT, game_root.resolve(), cast(bool, args.build))


if __name__ == "__main__":
    main()
