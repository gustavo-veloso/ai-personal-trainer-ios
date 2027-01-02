"""Synthetic tests only. No real signing input or Apple service is used."""
import base64
import copy
import os
from datetime import datetime, timezone
from pathlib import Path
import plistlib
import re
import sys
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/release"))
from check_signing import BUNDLE_ID, check_archive, check_profile, check_profile_allowlist, fingerprint
from check_signing_policy import validate_policy

TEAM = "TESTTEAM01"
NAME = "Synthetic Distribution"
CERT = b"synthetic certificate bytes"
NOW = datetime(2026, 1, 1, tzinfo=timezone.utc)
UUID = "00000000-0000-4000-8000-000000000001"


class SigningTests(unittest.TestCase):
    def setUp(self):
        self.entitlements = {
            "application-identifier": TEAM + "." + BUNDLE_ID,
            "com.apple.developer.team-identifier": TEAM,
            "get-task-allow": False,
        }
        self.profile = {
            "Name": NAME,
            "TeamIdentifier": [TEAM],
            "ApplicationIdentifierPrefix": [TEAM],
            "Entitlements": self.entitlements.copy(),
            "ExpirationDate": datetime(2027, 1, 1),
            "UUID": UUID,
            "DeveloperCertificates": [CERT],
        }
        self.identities = f'  1) {fingerprint(CERT)} "Apple Distribution: Synthetic"\n     1 valid identities found'

    def verify(self):
        return check_profile(self.profile, self.identities, BUNDLE_ID, TEAM, NAME, NOW)

    def test_valid_profile(self):
        self.assertEqual(self.verify(), UUID)

    def test_invalid_profile_fields(self):
        for key, value in [
            ("Name", "Wrong"),
            ("TeamIdentifier", ["WRONGTEAM1"]),
            ("ApplicationIdentifierPrefix", ["WRONGTEAM1"]),
            ("UUID", "../../bad"),
            ("ExpirationDate", datetime(2025, 1, 1)),
            ("ProvisionedDevices", []),
            ("ProvisionsAllDevices", True),
            ("DeveloperCertificates", [b"wrong"]),
            ("DeveloperCertificates", [CERT, CERT]),
        ]:
            with self.subTest(key=key, value=value):
                original = self.profile.copy()
                self.profile[key] = value
                with self.assertRaises(ValueError):
                    self.verify()
                self.profile = original

    def test_wrong_entitlements(self):
        for key, value in [
            ("application-identifier", TEAM + ".com.example.other"),
            ("com.apple.developer.team-identifier", "WRONGTEAM1"),
            ("get-task-allow", True),
        ]:
            with self.subTest(key=key):
                self.profile["Entitlements"] = {**self.entitlements, key: value}
                with self.assertRaises(ValueError):
                    self.verify()

    def test_missing_or_ambiguous_identity(self):
        good = self.identities
        for value in ("0 valid identities found", good + "\n" + good):
            self.identities = value
            with self.assertRaises(ValueError):
                self.verify()

    def test_archive_checks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = root / "Products/Applications/AITrainer.app"
            app.mkdir(parents=True)
            (app / "_CodeSignature").mkdir()
            (app / "embedded.mobileprovision").touch()
            (app / "AITrainer").touch()
            (app / "Assets.car").write_bytes(b"synthetic asset catalog")
            with (root / "Info.plist").open("wb") as stream:
                plistlib.dump({"ApplicationProperties": {
                    "ApplicationPath": "Applications/AITrainer.app"}}, stream)
            info = {
                "CFBundleIdentifier": BUNDLE_ID,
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
            with (app / "Info.plist").open("wb") as stream:
                plistlib.dump(info, stream)
            check_archive(root, self.entitlements, CERT, self.profile, BUNDLE_ID, TEAM)
            with self.assertRaises(ValueError):
                check_archive(root, {**self.entitlements, "aps-environment": "production"},
                              CERT, self.profile, BUNDLE_ID, TEAM)
            with self.assertRaises(ValueError):
                check_archive(root, self.entitlements, b"wrong", self.profile, BUNDLE_ID, TEAM)
            with self.assertRaises(ValueError):
                check_archive(root, {**self.entitlements, "get-task-allow": True},
                              CERT, self.profile, BUNDLE_ID, TEAM)
            with self.assertRaises(ValueError):
                check_archive(root, self.entitlements, CERT, self.profile, BUNDLE_ID, TEAM, "functional")
            functional = dict(info, CFBundleShortVersionString="0.1.0", CFBundleVersion="2")
            (app / "Info.plist").write_bytes(plistlib.dumps(functional))
            check_archive(root, self.entitlements, CERT, self.profile, BUNDLE_ID, TEAM, "functional")
            with self.assertRaises(ValueError):
                check_archive(root, self.entitlements, CERT, self.profile, BUNDLE_ID, TEAM)
            (app / "Info.plist").write_bytes(plistlib.dumps(info))
            (app / "Assets.car").unlink()
            with self.assertRaises(ValueError):
                check_archive(root, self.entitlements, CERT, self.profile, BUNDLE_ID, TEAM)
            (app / "Assets.car").write_bytes(b"synthetic asset catalog")
            (app / "embedded.mobileprovision").unlink()
            with self.assertRaises(ValueError):
                check_archive(root, self.entitlements, CERT, self.profile, BUNDLE_ID, TEAM)


    def test_profile_entitlement_allowlist(self):
        allowed = {"keychain-access-groups": [TEAM + ".*", "com.apple.token"],
                   "aps-environment": "production", "extra-profile-only": True}
        check_profile_allowlist({"keychain-access-groups": [TEAM + ".app"],
                                 "aps-environment": "production"}, allowed, TEAM)
        for claims in ({"keychain-access-groups": ["OTHER.app"]},
                       {"aps-environment": "development"},
                       {"other": True}, {"keychain-access-groups": TEAM + ".app"}):
            with self.subTest(claims=claims), self.assertRaises(ValueError):
                check_profile_allowlist(claims, allowed, TEAM)

    def test_signing_script_failure_paths(self):
        # Replace only platform tools; use the real shell and profile validator.
        mock = r'''#!/usr/bin/env python3
import base64, os, pathlib, shutil, sys
tool = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
assert not any(key in os.environ for key in (
    "APPLE_DISTRIBUTION_P12_BASE64", "APPLE_DISTRIBUTION_P12_PASSWORD", "APPLE_PROFILE_BASE64"))
with open(os.environ["EVENTS"], "a") as stream:
    stream.write(tool + (":" + args[0] if tool == "security" else "") + "\n")
if tool == "base64":
    sys.stdout.buffer.write(base64.b64decode(sys.stdin.buffer.read(), validate=True))
elif tool == "openssl":
    print("synthetic-keychain-password")
elif tool == "security":
    if args[0] == "cms":
        shutil.copyfile(os.environ["FIXTURE"], args[5])
    elif args[0] == "find-identity":
        print(os.environ["IDENTITIES"])
elif tool == "xcodebuild":
    assert pathlib.Path(os.environ["INSTALLED"]).is_file()
    sys.exit(42)
'''
        for case in ("build-failure", "existing-profile", "empty-input"):
            with self.subTest(case=case), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                home, runner, bin_dir = (root / name for name in ("home", "runner", "bin"))
                for folder in (home, runner, bin_dir):
                    folder.mkdir()
                for name in ("base64", "openssl", "security", "xcodebuild"):
                    tool = bin_dir / name
                    tool.write_text(mock)
                    tool.chmod(0o700)
                fixture = root / "profile.plist"
                profile = {**self.profile, "ExpirationDate": datetime(2099, 1, 1)}
                fixture.write_bytes(plistlib.dumps(profile))
                installed = (home / "Library/Developer/Xcode/UserData/Provisioning Profiles"
                             / (UUID + ".mobileprovision"))
                if case == "existing-profile":
                    installed.parent.mkdir(parents=True)
                    installed.write_bytes(b"existing")
                events = root / "events"
                encoded = base64.b64encode(b"synthetic").decode()
                env = dict(os.environ, PATH=str(bin_dir) + os.pathsep + os.environ["PATH"],
                           HOME=str(home), RUNNER_TEMP=str(runner), DEVELOPER_DIR=str(root),
                           APPLE_DISTRIBUTION_P12_BASE64=encoded, APPLE_PROFILE_BASE64=encoded,
                           APPLE_DISTRIBUTION_P12_PASSWORD="synthetic-password",
                           APPLE_BUNDLE_ID=BUNDLE_ID, APPLE_TEAM_ID=TEAM, APPLE_PROFILE_NAME=NAME,
                           EVENTS=str(events), FIXTURE=str(fixture),
                           IDENTITIES=self.identities, INSTALLED=str(installed))
                if case == "empty-input":
                    env["APPLE_DISTRIBUTION_P12_PASSWORD"] = ""
                result = subprocess.run(["bash", "scripts/release/validate_signing.sh"],
                                        cwd=ROOT, env=env, capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("synthetic-password", result.stdout + result.stderr)
                self.assertEqual(list(runner.iterdir()), [])
                if case == "empty-input":
                    self.assertFalse(events.exists())
                    continue
                log = events.read_text().splitlines()
                self.assertIn("security:delete-keychain", log)
                if case == "existing-profile":
                    self.assertEqual(installed.read_bytes(), b"existing")
                    self.assertNotIn("xcodebuild", log)
                    self.assertIn("already installed", result.stderr)
                else:
                    self.assertIn("xcodebuild", log)
                    self.assertIn("Signed Xcode archive failed", result.stderr)
                    self.assertFalse(installed.exists())


class PolicyTests(unittest.TestCase):
    def setUp(self):
        self.env = {
            "name": "testflight",
            "can_admins_bypass": False,
            "protection_rules": [{
                "type": "required_reviewers",
                "prevent_self_review": False,
                "reviewers": [{"type": "User", "reviewer": {"login": "gustavo-veloso"}}],
            }],
            "deployment_branch_policy": {
                "protected_branches": False, "custom_branch_policies": True,
            },
        }
        self.branches = {"total_count": 1, "branch_policies": [{"name": "main", "type": "branch"}]}

    def test_expected_policy(self):
        validate_policy(self.env, self.branches)

    def test_unsafe_environment(self):
        for key, value in [
            ("can_admins_bypass", True),
            ("can_admins_bypass", None),
            ("can_admins_bypass", "false"),
            ("protection_rules", []),
            ("deployment_branch_policy", None),
            ("name", "other"),
        ]:
            with self.subTest(key=key):
                with self.assertRaises(ValueError):
                    validate_policy({**self.env, key: value}, self.branches)
        missing = self.env.copy()
        del missing["can_admins_bypass"]
        with self.assertRaises(ValueError):
            validate_policy(missing, self.branches)
        wrong = copy.deepcopy(self.env)
        wrong["protection_rules"][0]["reviewers"][0]["reviewer"]["login"] = "other"
        with self.assertRaises(ValueError):
            validate_policy(wrong, self.branches)

    def test_unsafe_branch_policy(self):
        for entries in [
            {"total_count": 0, "branch_policies": []},
            {"total_count": 1, "branch_policies": [{"name": "*"}]},
            {"total_count": 1, "branch_policies": [{"name": "main", "type": "tag"}]},
            {"total_count": 2, "branch_policies": [{"name": "main"}, {"name": "*"}]},
        ]:
            with self.subTest(entries=entries):
                with self.assertRaises(ValueError):
                    validate_policy(self.env, entries)


class WorkflowBoundaryTests(unittest.TestCase):
    def test_no_pull_request_trigger_or_upload_credentials(self):
        workflow = (ROOT / ".github/workflows/ios-signing-validation.yml").read_text()
        self.assertIn("  workflow_dispatch:", workflow)
        self.assertNotIn("pull_request", workflow)
        self.assertNotIn("workflow_run", workflow)
        self.assertNotIn("ASC_API_", workflow)
        self.assertEqual(set(re.findall(r"secrets\.([A-Z0-9_]+)", workflow)), {
            "APPLE_DISTRIBUTION_P12_BASE64",
            "APPLE_DISTRIBUTION_P12_PASSWORD",
            "APPLE_PROFILE_BASE64",
        })
        gate, signed = workflow.split("  signed-archive:", 1)
        self.assertNotIn("secrets.", gate)
        self.assertNotIn("environment: testflight", gate)
        self.assertIn("environment: testflight", signed)
        self.assertIn("needs: gate", signed)
        self.assertIn("github.ref == 'refs/heads/main'", signed)
        self.assertIn("github.run_attempt == '1'", signed)
        for value in ("upload-artifact", "altool", "notarytool", "exportArchive"):
            self.assertNotIn(value, workflow)
            self.assertNotIn(value, (ROOT / "scripts/release/validate_signing.sh").read_text())


if __name__ == "__main__":
    unittest.main()
