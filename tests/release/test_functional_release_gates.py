"""Synthetic functional release policy: no real signing, GitHub or Apple call."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from test_review_policy import extract_runs
from test_signing_validation import PolicyTests

ROOT = Path(__file__).resolve().parents[2]
REPO = "gustavo-veloso/ai-personal-trainer-ios"
SHA, HEAD = "a"*40, "b"*40
EXPORT = ".github/workflows/ios-functional-export-validation.yml"
UPLOAD = ".github/workflows/ios-functional-owner-only-upload.yml"
CI = ".github/workflows/functional-beta-preparation-ci.yml"
MOCK = r'''#!/usr/bin/env python3
import json, os, sys
route = sys.argv[2]
case = os.environ["CASE"]
repo = os.environ["GITHUB_REPOSITORY"]
sha, head = os.environ["EXPECTED_SHA"], "b"*40
if "/git/ref/heads/main" in route:
    print("d"*40 if case == "stale" else sha)
    sys.exit(0)
if "/environments/testflight/deployment-branch-policies" in route:
    value = json.loads(os.environ["BRANCHES"])
elif "/environments/testflight" in route:
    value = json.loads(os.environ["POLICY"])
    if case == "policy": value["can_admins_bypass"] = True
elif "/actions/runs/123/jobs" in route:
    steps = ["Test release policy and identity", "Test TrainerCore", "Build and run workout UI tests",
             "Archive unsigned functional Release for iPhone"]
    value = {"jobs":[{"name":"build-test","conclusion":"success","steps":[
        {"name":s,"conclusion":"failure" if case == "step" and s == steps[-1] else "success"} for s in steps]}]}
elif "/actions/runs/123" in route:
    value = {"name":"Functional beta preparation CI","head_sha":head,
        "head_repository":{"full_name":repo},"head_branch":"chore/functional-beta-preparation",
        "event":"pull_request","status":"completed","conclusion":"failure" if case == "run" else "success",
        "run_attempt":1,"actor":{"login":"gustavo-veloso"},"triggering_actor":{"login":"gustavo-veloso"},
        "path":".github/workflows/functional-beta-preparation-ci.yml",
        "pull_requests":[{"number":43,"base":{"ref":"other" if case == "base" else "main"}}]}
elif "/pulls/43" in route:
    value = {"merged":case != "unmerged","merge_commit_sha":"e"*40 if case == "merge" else sha,
        "head":{"sha":"f"*40 if case == "head" else head,"repo":{"full_name":repo},"ref":"chore/functional-beta-preparation"},
        "base":{"ref":"main"},"user":{"login":"gustavo-veloso"}}
elif "/actions/runs/456/jobs" in route:
    value = {"jobs":[{"name":"gate","conclusion":"success"},{"name":"local-export","conclusion":"success",
        "steps":[{"name":"Validate local internal-only IPA","conclusion":"failure" if case == "step" else "success"}]}]}
elif "/actions/runs/456" in route:
    value = {"head_sha":"f"*40 if case == "head" else sha,"head_repository":{"full_name":repo},
        "head_branch":"main","event":"workflow_dispatch","status":"completed",
        "conclusion":"failure" if case == "run" else "success","run_attempt":1,
        "actor":{"login":"gustavo-veloso"},"triggering_actor":{"login":"gustavo-veloso"},
        "path":".github/workflows/ios-internal-export-validation.yml" if case == "legacy" else
             ".github/workflows/ios-functional-export-validation.yml"}
else:
    sys.exit(2)
print(json.dumps(value))
'''


class FunctionalGateTests(unittest.TestCase):
    def test_workflow_boundaries(self):
        for filename, token in ((EXPORT,"EXPORT_FUNCTIONAL_BUILD_2_ONLY"), (UPLOAD,"UPLOAD_FUNCTIONAL_INTERNAL_ONLY_BUILD_2")):
            source = (ROOT/filename).read_text()
            self.assertIn("workflow_dispatch:", source)
            self.assertNotIn("pull_request:", source)
            self.assertNotIn("workflow_run:", source)
            gate, protected = source.split("  local-export:" if filename == EXPORT else "  internal-upload:", 1)
            self.assertNotIn("secrets.", gate)
            self.assertNotIn("environment: testflight", gate)
            self.assertIn("environment: testflight", protected)
            self.assertIn("needs.gate.result == 'success'", protected)
            self.assertIn(token, protected)
            self.assertEqual(source.count("github.run_attempt == '1'"), 2)
            self.assertEqual(source.count("scripts/release/check_signing_policy.py"), 2)
            self.assertNotIn("actions: write", source)
            self.assertNotIn("contents: write", source)
            self.assertNotIn("upload-artifact", source)
            for block in extract_runs(source):
                subprocess.run(["bash", "-n"], input=block, text=True, check=True)
        export = (ROOT/EXPORT).read_text()
        self.assertNotIn("ASC_API_", export)
        self.assertNotIn("upload_internal.sh", export)
        ci = (ROOT/CI).read_text()
        for forbidden in ("secrets.", "environment: testflight", "id-token: write", "actions: write", "upload_internal.sh"):
            self.assertNotIn(forbidden, ci)
        self.assertIn("CODE_SIGNING_ALLOWED=NO", ci)
        for block in extract_runs(ci):
            subprocess.run(["bash", "-n"], input=block, text=True, check=True)

    def test_gate_requires_exact_approved_release_and_evidence(self):
        policy = PolicyTests()
        policy.setUp()
        for file, cases in ((EXPORT,("valid","stale","policy","run","step","base","unmerged","merge","head","confirmation","invalid_id")),
                            (UPLOAD,("valid","stale","policy","run","step","head","legacy","confirmation","invalid_id","other_tester"))):
            source = (ROOT/file).read_text()
            gate = extract_runs(source)[0]
            for case in cases:
                with self.subTest(file=file, case=case), tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    bin_dir, runner = root/"bin", root/"runner"
                    bin_dir.mkdir(); runner.mkdir()
                    (bin_dir/"gh").write_text(MOCK)
                    (bin_dir/"git").write_text('#!/bin/sh\nprintf "%s\\n" "$GITHUB_SHA"\n')
                    for tool in bin_dir.iterdir(): tool.chmod(0o700)
                    token = "EXPORT_FUNCTIONAL_BUILD_2_ONLY" if file == EXPORT else "UPLOAD_FUNCTIONAL_INTERNAL_ONLY_BUILD_2"
                    env = dict(os.environ, PATH=str(bin_dir)+os.pathsep+os.environ["PATH"], CASE=case,
                        GITHUB_REPOSITORY=REPO, GITHUB_SHA=SHA, EXPECTED_SHA=SHA, RUNNER_TEMP=str(runner),
                        CONFIRMATION="OLD" if case == "confirmation" else token,
                        CI_RUN="bad/id" if case == "invalid_id" else "123",
                        EXPORT_RUN="bad/id" if case == "invalid_id" else "456",
                        OWNER_ONLY_CONFIRMED="false" if case == "other_tester" else "true",
                        POLICY=json.dumps(policy.env), BRANCHES=json.dumps(policy.branches))
                    run = subprocess.run(["bash"],input=gate,cwd=ROOT,env=env,text=True,capture_output=True)
                    self.assertEqual(run.returncode == 0, case == "valid",run.stdout+run.stderr)
                    self.assertEqual(list(runner.iterdir()), [])
