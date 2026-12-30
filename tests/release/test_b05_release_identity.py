"""Validate the B05 icon source and release identity without signing or network."""
import json
from pathlib import Path
import struct
import unittest
import zlib

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "AITrainer/Resources/Assets.xcassets/AppIcon.appiconset"


class ReleaseIdentityTests(unittest.TestCase):
    def test_icon_source_is_opaque_1024_rgb_png(self):
        manifest = json.loads((CATALOG / "Contents.json").read_text())
        self.assertEqual(manifest["images"], [{"filename": "AppIcon.png", "idiom": "universal",
                                               "platform": "ios", "size": "1024x1024"}])
        data = (CATALOG / "AppIcon.png").read_bytes()
        self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n")
        offset = 8
        chunks = []
        while offset < len(data):
            self.assertGreaterEqual(len(data) - offset, 12)
            length = struct.unpack_from(">I", data, offset)[0]
            end = offset + 12 + length
            self.assertLessEqual(end, len(data))
            kind = data[offset + 4:offset + 8]
            payload = data[offset + 8:offset + 8 + length]
            checksum = struct.unpack_from(">I", data, end - 4)[0]
            self.assertEqual(zlib.crc32(kind + payload) & 0xffffffff, checksum)
            if kind == b"IHDR":
                self.assertEqual(struct.unpack(">IIBBBBB", payload), (1024, 1024, 8, 2, 0, 0, 0))
            chunks.append(kind)
            offset = end
        self.assertEqual(chunks[0], b"IHDR")
        self.assertEqual(chunks.count(b"IHDR"), 1)
        self.assertEqual(chunks[-1], b"IEND")
        self.assertIn(b"IDAT", chunks)
        self.assertNotIn(b"tRNS", chunks)

    def test_project_configures_release_identity(self):
        project = (ROOT / "AITrainer.xcodeproj/project.pbxproj").read_text()
        self.assertEqual(project.count('INFOPLIST_KEY_CFBundleDisplayName = "Upplus.ai";'), 2)
        self.assertEqual(project.count("MARKETING_VERSION = 0.0.1;"), 2)
        self.assertEqual(project.count("CURRENT_PROJECT_VERSION = 1;"), 2)
        self.assertEqual(project.count("ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;"), 2)
        self.assertIn("Resources/Assets.xcassets;", project)
        for language in ("en", "pt-BR"):
            strings = (ROOT / f"AITrainer/Resources/Localization/{language}.lproj/Localizable.strings").read_text()
            self.assertIn('"app.title" = "Upplus.ai";', strings)
