"""Static release boundary checks. No real credentials or network."""
from pathlib import Path
import re
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


class OwnerOnlyUploadPolicy(unittest.TestCase):
    def test_separate_manual_protected_upload(self):
        text = (ROOT/".github/workflows/ios-owner-only-upload.yml").read_text()
        gate, protected = text.split("  internal-upload:", 1)
        self.assertIn("workflow_dispatch:", text)
        self.assertNotIn("pull_request:", text)
        self.assertNotIn("workflow_run:", text)
        self.assertNotIn("secrets.", gate)
        self.assertNotIn("environment: testflight", gate)
        self.assertIn("53006507581", gate)
        self.assertIn("87e2df2bb2210042d7ee536d6e8bd513bcdc51e1", gate)
        self.assertIn("owner_only_confirmed == true", protected)
        self.assertIn("UPLOAD_INTERNAL_ONLY_BUILD_1", protected)
        self.assertIn("environment: testflight", protected)
        self.assertIn("needs.gate.result == 'success'", protected)
        self.assertEqual(text.count("github.run_attempt == '1'"), 2)
        self.assertEqual(text.count("scripts/release/check_signing_policy.py"), 2)
        self.assertEqual(text.count("secrets.ASC_API_PRIVATE_KEY"), 1)
        self.assertEqual(set(re.findall(r"secrets\.([A-Z0-9_]+)", text)), {
            "APPLE_DISTRIBUTION_P12_BASE64", "APPLE_DISTRIBUTION_P12_PASSWORD",
            "APPLE_PROFILE_BASE64", "ASC_API_PRIVATE_KEY"})
        for forbidden in ("upload-artifact", "contents: write", "actions: write", "id-token: write",
                          "pull-requests: write", "allowProvisioningUpdates"):
            self.assertNotIn(forbidden, text)
        ci = (ROOT/".github/workflows/internal-upload-preparation-ci.yml").read_text()
        for forbidden in ("secrets.", "environment: testflight", "id-token: write", "actions: write",
                          "bash scripts/release/upload_internal.sh"):
            self.assertNotIn(forbidden, ci)
        for script in ("verified_export.sh", "upload_internal.sh", "validate_export.sh"):
            subprocess.run(["bash", "-n", str(ROOT/"scripts/release"/script)], check=True)

    def test_only_one_upload_and_only_after_verified_local_package(self):
        script = (ROOT/"scripts/release/upload_internal.sh").read_text()
        self.assertEqual(script.count("xcrun altool --upload-app"), 1)
        self.assertLess(script.index("source scripts/release/verified_export.sh"),
                        script.index("xcrun altool --validate-app"))
        self.assertLess(script.index("xcrun altool --validate-app"),
                        script.index("xcrun altool --upload-app"))
        self.assertLess(script.index("export -n ASC_API_PRIVATE_KEY"),
                        script.index("source scripts/release/verified_export.sh"))
        self.assertNotIn("allowProvisioningUpdates", script)

    def test_gate_requires_owner_confirmation_current_commit_and_prior_success(self):
        import json
        import os
        import tempfile
        from test_review_policy import extract_runs
        from test_signing_validation import PolicyTests

        source = (ROOT/".github/workflows/ios-owner-only-upload.yml").read_text()
        blocks = extract_runs(source)
        self.assertEqual(len(blocks), 3)
        for block in blocks:
            subprocess.run(["bash", "-n"], input=block, text=True, check=True)
        policy = PolicyTests()
        policy.setUp()
        sha = "a"*40
        for case in ("ok", "owner_not_confirmed", "stale_main", "bad_policy", "failed_evidence", "wrong_evidence", "failed_export"):
            with self.subTest(case=case), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                bin_dir = root/"bin"
                temp_dir = root/"runner"
                bin_dir.mkdir()
                temp_dir.mkdir()
                env_json = dict(policy.env)
                if case == "bad_policy":
                    env_json["can_admins_bypass"] = True
                evidence = dict(
                    head_sha="bad" if case == "wrong_evidence" else "87e2df2bb2210042d7ee536d6e8bd513bcdc51e1",
                    event="workflow_dispatch", status="completed",
                    conclusion="failure" if case == "failed_evidence" else "success", head_branch="main",
                    run_attempt=1, actor={"login": "gustavo-veloso"}, triggering_actor={"login": "gustavo-veloso"},
                    path=".github/workflows/ios-internal-export-validation.yml")
                job_data = {"jobs": [
                    {"name": "gate", "conclusion": "success"},
                    {"name": "local-export", "conclusion": "failure" if case == "failed_export" else "success",
                     "steps": [{"name": "Validate local internal-only IPA", "conclusion": "success"}]}
                ]}
                for name, value in (("env", env_json), ("branches", policy.branches),
                                    ("evidence", evidence), ("jobs", job_data)):
                    (root/name).write_text(json.dumps(value))
                (bin_dir/"git").write_text('#!/bin/sh\nprintf "%s\\n" "$GITHUB_SHA"\n')
                (bin_dir/"gh").write_text("""#!/bin/sh
case "$2" in
  */git/ref/heads/main) printf '%s\\n' "$MOCK_MAIN" ;;
  */environments/testflight) cat "$MOCK_ROOT/env" ;;
  */deployment-branch-policies*) cat "$MOCK_ROOT/branches" ;;
  */actions/runs/53006507581/jobs*) cat "$MOCK_ROOT/jobs" ;;
  */actions/runs/53006507581) cat "$MOCK_ROOT/evidence" ;;
  *) exit 1 ;;
esac
""")
                for path in bin_dir.iterdir():
                    path.chmod(0o700)
                env = dict(os.environ, PATH=str(bin_dir)+os.pathsep+os.environ["PATH"],
                           EXPECTED_SHA=sha, GITHUB_SHA=sha, CONFIRMATION="UPLOAD_INTERNAL_ONLY_BUILD_1",
                           OWNER_ONLY_CONFIRMED="false" if case == "owner_not_confirmed" else "true",
                           MOCK_MAIN="b"*40 if case == "stale_main" else sha,
                           MOCK_ROOT=str(root), RUNNER_TEMP=str(temp_dir),
                           GITHUB_REPOSITORY="gustavo-veloso/ai-personal-trainer-ios")
                run = subprocess.run(["bash"], input=blocks[0], cwd=ROOT, env=env,
                                     capture_output=True, text=True)
                self.assertEqual(run.returncode == 0, case == "ok", run.stdout+run.stderr)
                self.assertEqual(list(temp_dir.iterdir()), [])
