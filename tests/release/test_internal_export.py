"""Synthetic IPA, platform-tool and workflow boundary tests. No Apple or GitHub access."""
import base64
import json
from datetime import datetime
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/release"))
from check_export import APP, REQUIRED, verify_ipa
from check_signing import BUNDLE_ID, fingerprint
from export_options import make_options
from test_review_policy import extract_runs
import test_signing_validation as signing_fixtures

TEAM = "TESTTEAM01"
NAME = "Synthetic Distribution"
CERT = b"synthetic certificate"
UUID = "00000000-0000-4000-8000-000000000001"
ENTITLEMENTS = {"application-identifier": TEAM + "." + BUNDLE_ID,
                "com.apple.developer.team-identifier": TEAM, "get-task-allow": False}
INFO = {
    "CFBundleIdentifier": BUNDLE_ID, "CFBundleShortVersionString": "0.0.1",
    "CFBundleDisplayName": "Upplus.ai", "CFBundleVersion": "1",
    "MinimumOSVersion": "17.0", "CFBundleSupportedPlatforms": ["iPhoneOS"],
    "UIDeviceFamily": [1], "CFBundleExecutable": "AITrainer", "CFBundlePackageType": "APPL",
    "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon"}},
}
PROFILE = {
    "Name": NAME, "TeamIdentifier": [TEAM], "ApplicationIdentifierPrefix": [TEAM],
    "Entitlements": ENTITLEMENTS, "ExpirationDate": datetime(2099, 1, 1),
    "UUID": UUID, "DeveloperCertificates": [CERT],
}

MOCK = r'''#!/usr/bin/env python3
import base64, os, pathlib, plistlib, shutil, sys, zipfile
tool = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
case = os.environ["CASE"]
assert not any(key in os.environ for key in (
    "APPLE_DISTRIBUTION_P12_BASE64", "APPLE_DISTRIBUTION_P12_PASSWORD", "APPLE_PROFILE_BASE64", "ASC_API_PRIVATE_KEY"))
record = tool + (":" + args[0] if tool in ("security", "codesign") else "")
if tool == "xcodebuild":
    record += ":export" if "-exportArchive" in args else (":help" if "-help" in args else ":archive")
if tool == "xcrun" and args[0] == "altool":
    record += ":" + args[1]
with open(os.environ["EVENTS"], "a") as stream:
    stream.write(record + "\n")
if tool == "base64":
    sys.stdout.buffer.write(base64.b64decode(sys.stdin.buffer.read(), validate=True))
elif tool == "openssl":
    print("synthetic-keychain-password")
elif tool == "security":
    if args[0] == "cms":
        shutil.copyfile(os.environ["PROFILE"], args[5])
    elif args[0] == "find-identity":
        print(os.environ["IDENTITIES"])
elif tool == "xcodebuild":
    assert "-allowProvisioningUpdates" not in args
    assert not any("authenticationKey" in arg for arg in args)
    if "-help" in args:
        print("testFlightInternalTestingOnly" if case not in ("no_internal_option", "upload_no_internal_option") else "other option")
    elif "-exportArchive" in args:
        assert pathlib.Path(os.environ["INSTALLED"]).is_file()
        options = plistlib.loads(pathlib.Path(args[args.index("-exportOptionsPlist")+1]).read_bytes())
        assert options["destination"] == "export"
        assert options["method"] == "app-store-connect"
        assert options["signingStyle"] == "manual"
        assert options["testFlightInternalTestingOnly"] is True
        assert options["manageAppVersionAndBuildNumber"] is False
        if case == "export_failure":
            sys.exit(65)
        archive = pathlib.Path(args[args.index("-archivePath")+1])
        export = pathlib.Path(args[args.index("-exportPath")+1])
        export.mkdir()
        app = archive / "Products/Applications/AITrainer.app"
        with zipfile.ZipFile(export/"AITrainer.ipa", "w") as ipa:
            for path in app.rglob("*"):
                if not path.is_file():
                    continue
                relative = "Payload/AITrainer.app/" + str(path.relative_to(app))
                if case == "missing_asset" and relative.endswith("Assets.car"):
                    continue
                payload = path.read_bytes()
                if case == "wrong_metadata" and relative.endswith("Info.plist"):
                    info = plistlib.loads(payload)
                    info["CFBundleVersion"] = "2"
                    payload = plistlib.dumps(info)
                if case in ("wrong_profile", "upload_wrong_profile") and relative.endswith("embedded.mobileprovision"):
                    payload = b"wrong"
                ipa.writestr(relative, payload)
    else:
        assert args[-1] == "archive"
        assert pathlib.Path(os.environ["INSTALLED"]).is_file()
        archive = pathlib.Path(args[args.index("-archivePath")+1])
        app = archive / "Products/Applications/AITrainer.app"
        (app/"_CodeSignature").mkdir(parents=True)
        (app/"_CodeSignature/CodeResources").write_bytes(b"fixture")
        (app/"Info.plist").write_bytes(pathlib.Path(os.environ["INFO"]).read_bytes())
        for name in ("AITrainer", "Assets.car", "embedded.mobileprovision"):
            (app/name).write_bytes(b"synthetic")
        (archive/"Info.plist").write_bytes(plistlib.dumps({"ApplicationProperties": {
            "ApplicationPath": "Applications/AITrainer.app"}}))
elif tool == "codesign":
    is_export = "/extracted/" in args[-1]
    if "--verify" in args and is_export and case == "wrong_signature":
        sys.exit(1)
    if "--entitlements" in args:
        sys.stdout.buffer.write(pathlib.Path(os.environ["ENTITLEMENTS"]).read_bytes())
    if "--extract-certificates" in args:
        pathlib.Path("codesign0").write_bytes(
            b"wrong" if is_export and case == "wrong_certificate" else pathlib.Path(os.environ["CERT"]).read_bytes())
elif tool == "xcrun":
    if args[0] == "altool":
        if args[1] == "--help":
            print("--validate-app --upload-app --apiKey --apiIssuer")
        else:
            assert args[1] in ("--validate-app", "--upload-app")
            assert pathlib.Path(args[args.index("-f")+1]).is_file()
            key = pathlib.Path(os.environ["API_PRIVATE_KEYS_DIR"])/("AuthKey_"+args[args.index("--apiKey")+1]+".p8")
            assert key.read_text() == "synthetic-upload-key\n"
            assert key.stat().st_mode & 0o777 == 0o600
            if case == "upload_validation_failure" and args[1] == "--validate-app":
                sys.exit(1)
            if case == "upload_failure" and args[1] == "--upload-app":
                sys.exit(1)
    if "/extracted/" in " ".join(args) and case == "wrong_arch":
        sys.exit(1)
elif tool == "ditto":
    assert args[:2] == ["-x", "-k"]
    with zipfile.ZipFile(args[2]) as ipa:
        ipa.extractall(args[3])
else:
    sys.exit(99)
'''


class InternalExportTests(unittest.TestCase):
    def test_options_are_local_manual_and_internal_only(self):
        options = make_options(BUNDLE_ID, TEAM, NAME, internal_only=True)
        self.assertEqual(options["destination"], "export")
        self.assertEqual(options["method"], "app-store-connect")
        self.assertEqual(options["signingStyle"], "manual")
        self.assertIs(options["testFlightInternalTestingOnly"], True)
        self.assertIs(options["manageAppVersionAndBuildNumber"], False)
        self.assertNotIn("testFlightInternalTestingOnly", make_options(BUNDLE_ID, TEAM, NAME))

    def test_ipa_container_and_unsafe_entries(self):
        for case in ("valid", "missing", "traversal", "symlink", "other_app", "duplicate", "multiple", "corrupt"):
            with self.subTest(case=case), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                ipa = root / "AITrainer.ipa"
                with zipfile.ZipFile(ipa, "w") as archive:
                    for name in REQUIRED:
                        if case != "missing" or name.endswith("Info.plist"):
                            archive.writestr(name, b"fixture")
                    if case == "traversal":
                        archive.writestr("Payload/../bad", b"fixture")
                    if case == "symlink":
                        entry = zipfile.ZipInfo(APP+"/link")
                        entry.create_system = 3
                        entry.external_attr = (stat.S_IFLNK | 0o777) << 16
                        archive.writestr(entry, b"/tmp")
                    if case == "other_app":
                        archive.writestr("Payload/Other.app/Info.plist", b"fixture")
                    if case == "duplicate":
                        archive.writestr(APP+"/info.plist", b"fixture")
                if case == "multiple":
                    (root/"Other.ipa").write_bytes(ipa.read_bytes())
                if case == "corrupt":
                    ipa.write_bytes(b"not a zip")
                if case == "valid":
                    self.assertEqual(verify_ipa(root), ipa)
                else:
                    with self.assertRaises((ValueError, zipfile.BadZipFile)):
                        verify_ipa(root)

    def test_mocked_sign_and_export_cleanup(self):
        cases = ("valid", "signing_only", "export_failure", "no_internal_option", "missing_asset",
                 "wrong_metadata", "wrong_profile", "wrong_signature", "wrong_certificate", "wrong_arch",
                 "upload_valid", "upload_validation_failure", "upload_failure", "upload_no_internal_option",
                 "upload_wrong_profile", "upload_denied", "upload_bad_key_id", "upload_wrong_sha",
                 "functional_export_valid", "functional_export_denied", "upload_functional_valid",
                 "upload_functional_legacy_confirmation", "upload_functional_wrong_identity")
        for case in cases:
            with self.subTest(case=case), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                home, runner, bin_dir = (root/n for n in ("home", "runner", "bin"))
                for folder in (home, runner, bin_dir):
                    folder.mkdir()
                for name in ("base64", "openssl", "security", "xcodebuild", "codesign", "xcrun", "ditto"):
                    tool = bin_dir/name
                    tool.write_text(MOCK, encoding="utf-8")
                    tool.chmod(0o700)
                info = INFO
                if "functional" in case and case != "upload_functional_wrong_identity":
                    info = dict(INFO, CFBundleShortVersionString="0.1.0", CFBundleVersion="2")
                for name, data in (("profile", PROFILE), ("info", info), ("entitlements", ENTITLEMENTS)):
                    (root/name).write_bytes(plistlib.dumps(data))
                (root/"cert").write_bytes(CERT)
                installed = home/"Library/Developer/Xcode/UserData/Provisioning Profiles"/(UUID+".mobileprovision")
                encoded = base64.b64encode(b"synthetic").decode()
                env = dict(os.environ, PATH=str(bin_dir)+os.pathsep+os.environ["PATH"],
                           HOME=str(home), RUNNER_TEMP=str(runner), DEVELOPER_DIR=str(root),
                           APPLE_DISTRIBUTION_P12_BASE64=encoded, APPLE_PROFILE_BASE64=encoded,
                           APPLE_DISTRIBUTION_P12_PASSWORD="synthetic-password",
                           APPLE_BUNDLE_ID=BUNDLE_ID, APPLE_TEAM_ID=TEAM, APPLE_PROFILE_NAME=NAME,
                           CASE=case, EVENTS=str(root/"events"), PROFILE=str(root/"profile"),
                           INFO=str(root/"info"), ENTITLEMENTS=str(root/"entitlements"),
                           CERT=str(root/"cert"), INSTALLED=str(installed),
                           IDENTITIES=f'1) {fingerprint(CERT)} "Apple Distribution: Synthetic"')
                script = "validate_signing.sh" if case == "signing_only" else "validate_export.sh"
                if case.startswith("functional_export"):
                    env.update(GITHUB_ACTIONS="true", GITHUB_REPOSITORY="gustavo-veloso/ai-personal-trainer-ios",
                               GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch",
                               GITHUB_ACTOR="gustavo-veloso", GITHUB_TRIGGERING_ACTOR="gustavo-veloso",
                               GITHUB_RUN_ATTEMPT="1", CONFIRMATION="EXPORT_FUNCTIONAL_BUILD_2_ONLY",
                               EXPECTED_SHA="b"*40 if case == "functional_export_denied" else "a"*40,
                               GITHUB_SHA="a"*40)
                if case.startswith("upload_"):
                    script = "upload_internal.sh"
                    env.update(GITHUB_ACTIONS="true", GITHUB_REPOSITORY="gustavo-veloso/ai-personal-trainer-ios",
                               GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch",
                               GITHUB_ACTOR="gustavo-veloso", GITHUB_TRIGGERING_ACTOR="gustavo-veloso",
                               GITHUB_RUN_ATTEMPT="1", CONFIRMATION="UPLOAD_INTERNAL_ONLY_BUILD_1",
                               OWNER_ONLY_CONFIRMED="false" if case == "upload_denied" else "true",
                               EXPECTED_SHA="b"*40 if case == "upload_wrong_sha" else "a"*40, GITHUB_SHA="a"*40,
                               ASC_API_KEY_ID="../invalid" if case == "upload_bad_key_id" else "TESTKEY001",
                               ASC_API_ISSUER_ID="00000000-0000-4000-8000-000000000001",
                               ASC_API_PRIVATE_KEY="synthetic-upload-key")
                    if "functional" in case and case != "upload_functional_legacy_confirmation":
                        env["CONFIRMATION"] = "UPLOAD_FUNCTIONAL_INTERNAL_ONLY_BUILD_2"
                run = subprocess.run(["bash", "scripts/release/"+script], cwd=ROOT, env=env,
                                     capture_output=True, text=True)
                self.assertEqual(run.returncode == 0, case in ("valid", "signing_only", "upload_valid", "functional_export_valid", "upload_functional_valid"),
                                 run.stdout+run.stderr)
                self.assertNotIn("synthetic-password", run.stdout+run.stderr)
                self.assertNotIn("synthetic-upload-key", run.stdout+run.stderr)
                self.assertEqual(list(runner.iterdir()), [])
                self.assertFalse(installed.exists())
                if case in ("upload_denied", "upload_bad_key_id", "upload_wrong_sha", "functional_export_denied"):
                    self.assertFalse((root/"events").exists())
                    continue
                log = (root/"events").read_text().splitlines()
                self.assertEqual(log.count("xcrun:--upload-app"), int(case in ("upload_valid", "upload_failure", "upload_functional_valid")))
                self.assertEqual(log.count("xcrun:--validate-app"), int(case in (
                    "upload_valid", "upload_validation_failure", "upload_failure", "upload_functional_valid")))
                if "xcrun:--upload-app" in log:
                    self.assertLess(log.index("xcrun:--validate-app"), log.index("xcrun:--upload-app"))
                self.assertIn("security:delete-keychain", log)
                self.assertIn("xcodebuild:archive", log)
                self.assertEqual("xcodebuild:export" in log, case not in ("signing_only", "no_internal_option", "upload_no_internal_option",
                    "upload_functional_legacy_confirmation", "upload_functional_wrong_identity"))
                if case == "valid":
                    self.assertIn("Local internal-only IPA verified", run.stdout)

    def test_gate_rejects_missing_confirmation_stale_commit_and_unsafe_policy(self):
        source = (ROOT/".github/workflows/ios-internal-export-validation.yml").read_text()
        blocks = extract_runs(source)
        self.assertEqual(len(blocks), 3)
        for block in blocks:
            subprocess.run(["bash", "-n"], input=block, text=True, check=True)
        policy = signing_fixtures.PolicyTests()
        policy.setUp()
        for case in ("valid", "confirmation", "sha", "stale", "unsafe"):
            with self.subTest(case=case), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                bin_dir = root/"bin"
                runner = root/"runner"
                bin_dir.mkdir()
                runner.mkdir()
                environment = dict(policy.env)
                if case == "unsafe":
                    environment["can_admins_bypass"] = True
                (root/"env.json").write_text(json.dumps(environment))
                (root/"branches.json").write_text(json.dumps(policy.branches))
                (bin_dir/"git").write_text('#!/bin/sh\nprintf "%s\\n" "$GITHUB_SHA"\n')
                (bin_dir/"gh").write_text("""#!/bin/sh
case "$2" in
  */git/ref/heads/main) printf '%s\\n' "$MOCK_MAIN" ;;
  */environments/testflight) cat "$MOCK_ENV" ;;
  */deployment-branch-policies*) cat "$MOCK_BRANCHES" ;;
  *) exit 1 ;;
esac
""")
                for tool in bin_dir.iterdir():
                    tool.chmod(0o700)
                sha = "a"*40
                env = dict(os.environ, PATH=str(bin_dir)+os.pathsep+os.environ["PATH"],
                           EXPECTED_SHA="b"*40 if case == "sha" else sha, GITHUB_SHA=sha,
                           CONFIRMATION="OTHER" if case == "confirmation" else "EXPORT_ONLY",
                           MOCK_MAIN="b"*40 if case == "stale" else sha,
                           MOCK_ENV=str(root/"env.json"), MOCK_BRANCHES=str(root/"branches.json"),
                           GITHUB_REPOSITORY="gustavo-veloso/ai-personal-trainer-ios",
                           RUNNER_TEMP=str(runner))
                run = subprocess.run(["bash"], cwd=ROOT, input=blocks[0], text=True, env=env,
                                     capture_output=True)
                self.assertEqual(run.returncode == 0, case == "valid", run.stdout+run.stderr)
                self.assertEqual(list(runner.iterdir()), [])

    def test_workflow_boundary(self):
        workflow = (ROOT/".github/workflows/ios-internal-export-validation.yml").read_text()
        ci = (ROOT/".github/workflows/internal-export-preparation-ci.yml").read_text()
        self.assertIn("workflow_dispatch:", workflow)
        for forbidden in ("pull_request", "workflow_run", "ASC_API_", "upload-artifact", "altool", "notarytool"):
            self.assertNotIn(forbidden, workflow)
        self.assertEqual(set(re.findall(r"secrets\.([A-Z0-9_]+)", workflow)), {
            "APPLE_DISTRIBUTION_P12_BASE64", "APPLE_DISTRIBUTION_P12_PASSWORD", "APPLE_PROFILE_BASE64"})
        gate, job = workflow.split("  local-export:", 1)
        self.assertNotIn("secrets.", gate)
        self.assertNotIn("environment: testflight", gate)
        self.assertIn("environment: testflight", job)
        self.assertIn("needs: gate", job)
        self.assertIn("inputs.confirmation == 'EXPORT_ONLY'", job)
        self.assertIn("github.run_attempt == '1'", job)
        self.assertEqual(workflow.count("scripts/release/check_signing_policy.py"), 2)
        for forbidden in ("secrets.", "environment: testflight", "id-token: write", "actions: write"):
            self.assertNotIn(forbidden, ci)
        shell = (ROOT/"scripts/release/validate_export.sh").read_text()
        self.assertIn("source scripts/release/verified_export.sh", shell)
        shared = (ROOT/"scripts/release/verified_export.sh").read_text()
        self.assertIn("-exportArchive", shared)
        self.assertNotIn("altool", shared)
        self.assertNotIn("ASC_API_", shared)
        for value in ("-allowProvisioningUpdates", "altool", "iTMSTransporter", "upload-artifact"):
            self.assertNotIn(value, shell)
        for name in ("signed_archive.sh", "validate_signing.sh", "validate_export.sh"):
            subprocess.run(["bash", "-n", "scripts/release/"+name], cwd=ROOT, check=True)


if __name__ == "__main__":
    unittest.main()
