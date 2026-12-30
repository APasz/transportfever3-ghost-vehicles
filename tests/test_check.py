"""Regression checks for the offline validator."""

from __future__ import annotations

import struct
import tempfile
import unittest
from pathlib import Path

from tools.check import MOD_ROOT, check_icon, check_resources, teal_sources


class CheckerTests(unittest.TestCase):
    def test_teal_source_discovery(self) -> None:
        sources = [
            Path("types.d.tl"),
            Path("content/vehicles/nested/model.tl"),
            Path("src/new_module.tl"),
        ]
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for path in [*sources, Path("all_def.tl"), Path("content/mod.script.lua")]:
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).touch()
            self.assertEqual(teal_sources(root), sources)

    def test_misdirected_hook(self) -> None:
        manifest: dict[str, object] = {
            "modId": "example",
            "runScript": {"fileName": "example::/ghost_vehicles/logging@runFn"},
        }
        with self.assertRaisesRegex(ValueError, "runScript.fileName"):
            check_resources(MOD_ROOT, manifest)

    def test_compressed_mask(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "bus_icon20@2x.tga").touch()
            mask = root / "bus_icon20_cblend@2x.tga"
            header = struct.pack("<2xB9xHHBx", 11, 40, 40, 8)
            # One repeated pixel per row, followed by one raw row.
            rows = bytes((0x80 | 39, 0)) * 39
            last_row = bytes([39]) + bytes(40)
            _ = mask.write_bytes(header + rows + last_row)
            check_icon(mask)
            for message, payload in (
                ("Missing TGA packet", rows),
                ("pixel count", rows + last_row[:-1]),
                ("pixel count", rows + bytes((0x80 | 40, 0))),
                ("black colour mask", rows + bytes((0x80 | 39, 1))),
                ("black colour mask", rows + last_row[:-1] + bytes([1])),
            ):
                with self.subTest(message=message, size=len(payload)):
                    _ = mask.write_bytes(header + payload)
                    with self.assertRaisesRegex(ValueError, message):
                        check_icon(mask)
