import plistlib
from pathlib import Path
import tempfile
import unittest

from scripts.release.check_archive import verify_archive
from scripts.release.export_options import make_options


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.app = self.root / "Products/Applications/AITrainer.app"
        self.app.mkdir(parents=True)
        self.info = {
            "CFBundleIdentifier": "com.gustavoveloso.aipersonaltrainer",
            "CFBundleShortVersionString": "0.0.1",
            "CFBundleDisplayName": "Upplus.ai",
            "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon"}},
            "CFBundleVersion": "1",
            "MinimumOSVersion": "17.0",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "UIDeviceFamily": [1],
            "CFBundleExecutable": "AITrainer",
            "CFBundlePackageType": "APPL",
        }
        self.write_info()
        (self.app / "AITrainer").write_bytes(b"synthetic test only")
        (self.app / "Assets.car").write_bytes(b"synthetic asset catalog")
        (self.root / "Info.plist").write_bytes(plistlib.dumps({
            "ApplicationProperties": {"ApplicationPath": "Applications/AITrainer.app"}
        }))

    def write_info(self):
        (self.app / "Info.plist").write_bytes(plistlib.dumps(self.info))

    def test_valid_unsigned_archive(self):
        verify_archive(self.root)

    def test_functional_identity_and_legacy_isolation(self):
        with self.assertRaises(ValueError):
            verify_archive(self.root, "functional")
        self.info.update(CFBundleShortVersionString="0.1.0", CFBundleVersion="2")
        self.write_info()
        verify_archive(self.root, "functional")
        with self.assertRaises(ValueError):
            verify_archive(self.root)
        self.info["CFBundleVersion"] = "1"
        self.write_info()
        with self.assertRaises(ValueError):
            verify_archive(self.root, "functional")

    def test_wrong_metadata(self):
        for key, invalid in (
            ("CFBundleIdentifier", "com.other.app"),
            ("CFBundleShortVersionString", "9.0"),
            ("CFBundleVersion", "2"),
            ("CFBundleDisplayName", "Wrong"),
            ("CFBundleIcons", {"CFBundlePrimaryIcon": {"CFBundleIconName": "Wrong"}}),
            ("MinimumOSVersion", "26.0"),
            ("CFBundleSupportedPlatforms", ["iPhoneSimulator"]),
            ("UIDeviceFamily", [1, 2]),
        ):
            with self.subTest(key=key):
                original = self.info[key]
                self.info[key] = invalid
                self.write_info()
                with self.assertRaises(ValueError):
                    verify_archive(self.root)
                self.info[key] = original
                self.write_info()

    def test_missing_compiled_icon(self):
        (self.app / "Assets.car").unlink()
        with self.assertRaises(ValueError):
            verify_archive(self.root)

    def test_missing_executable(self):
        (self.app / "AITrainer").unlink()
        with self.assertRaises(ValueError):
            verify_archive(self.root)

    def test_reject_embedded_profile(self):
        (self.app / "embedded.mobileprovision").touch()
        with self.assertRaises(ValueError):
            verify_archive(self.root)

    def test_reject_signature(self):
        (self.app / "_CodeSignature").mkdir()
        with self.assertRaises(ValueError):
            verify_archive(self.root)

    def test_reject_non_app_archive(self):
        (self.root / "Info.plist").write_bytes(plistlib.dumps({}))
        with self.assertRaises(ValueError):
            verify_archive(self.root)


class ExportOptionsTests(unittest.TestCase):
    def test_synthetic_manual_export(self):
        config = make_options("org.synthetic.trainer", "DEMO123456", "Synthetic Profile")
        self.assertEqual(config["destination"], "export")
        self.assertEqual(config["method"], "app-store-connect")
        self.assertEqual(config["signingStyle"], "manual")
        self.assertEqual(config["signingCertificate"], "Apple Distribution")
        self.assertEqual(config["provisioningProfiles"], {
            "org.synthetic.trainer": "Synthetic Profile"
        })
        self.assertFalse(config["manageAppVersionAndBuildNumber"])
        self.assertEqual(plistlib.loads(plistlib.dumps(config)), config)

    def test_reject_placeholder_and_wildcard(self):
        for bundle in ("com.example.aipersonaltrainer", "org.synthetic.*", "invalid"):
            with self.subTest(bundle=bundle), self.assertRaises(ValueError):
                make_options(bundle, "DEMO123456", "Synthetic Profile")

    def test_reject_invalid_team(self):
        with self.assertRaises(ValueError):
            make_options("org.synthetic.trainer", "INVALID", "Synthetic Profile")

    def test_reject_invalid_profile(self):
        for profile in ("", "  ", "line\nbreak"):
            with self.subTest(profile=profile), self.assertRaises(ValueError):
                make_options("org.synthetic.trainer", "DEMO123456", profile)


if __name__ == "__main__":
    unittest.main()
