"""Validate the B05 icon source and release identity without signing or network."""
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import textwrap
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


class SimulatorSelectionTests(unittest.TestCase):
    """Execute the same selector used by the beta preparation workflow."""

    @classmethod
    def setUpClass(cls):
        workflow = (ROOT / ".github/workflows/ios-beta-preparation.yml").read_text()
        match = re.search(r"simctl list devices available -j \| python3 -c '([\s\S]*?)'\)", workflow)
        if not match:
            raise AssertionError("Cannot locate the simulator selector")
        cls.selector = textwrap.dedent(match.group(1))

    @staticmethod
    def device(index, name="iPhone 17", available=True):
        return {"name": name, "isAvailable": available,
                "udid": f"00000000-0000-0000-0000-{index:012d}"}

    def select(self, versions):
        inventory = {"devices": {
            "com.apple.CoreSimulator.SimRuntime." + runtime: devices
            for runtime, devices in versions.items()
        }}
        return subprocess.run([sys.executable, "-c", self.selector],
                              input=json.dumps(inventory), text=True, capture_output=True)

    def test_selects_latest_compatible_runtime_numerically(self):
        old, minor, latest = (self.device(i) for i in (1, 2, 3))
        result = self.select({"iOS-9-3": [self.device(9)], "iOS-17-0": [old],
                              "iOS-26-2": [minor], "iOS-26-10": [latest]})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), latest["udid"])

    def test_patch_version_and_availability(self):
        valid = self.device(1)
        result = self.select({
            "iOS-27-0": [self.device(2, available=False), self.device(3, name="iPad")],
            "iOS-26-2": [self.device(4)],
            "iOS-26-2-1": [valid, {"name": "iPhone 17", "isAvailable": True, "udid": "bad"}],
            "watchOS-99-0": [self.device(5)],
            "iOS-invalid": [self.device(6)]
        })
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), valid["udid"])

    def test_iOS_17_is_accepted(self):
        valid = self.device(1, name="iPhone 15")
        result = self.select({"iOS-17-0": [valid]})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), valid["udid"])

    def test_no_compatible_iphone_fails_closed(self):
        result = self.select({
            "iOS-16-7": [self.device(1)],
            "iOS-26-2": [self.device(2, name="iPad"), self.device(3, available=False)],
            "tvOS-26-2": [self.device(4)]
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")
        self.assertIn("No available iPhone simulator", result.stderr)
