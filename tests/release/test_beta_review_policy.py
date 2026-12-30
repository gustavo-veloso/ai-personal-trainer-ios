"""Synthetic checks for the bounded B05 review; never call GitHub or Claude."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/claude-beta-preparation.yml"
CI = ROOT / ".github/workflows/beta-review-policy-ci.yml"
SHA = "a" * 40
REPO = "gustavo-veloso/ai-personal-trainer-ios"
ICON = "AITrainer/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
APPROVED_ICON = "33bb6df9130ed26bbf2c444f3210b17fe97fb57d"

MOCK = r'''#!/usr/bin/env python3
import json, os, sys
route = sys.argv[2]
case = os.environ["CASE"]
sha = os.environ["HEAD_SHA"]
repo = os.environ["REPO"]
if "/runs?event=" in route:
    result = {"total_count": 4 if case == "budget" else 1, "workflow_runs": [{"id": 123}]}
elif route.endswith("/jobs?per_page=100"):
    result = {"jobs":[{"name":"unsigned-beta-checks","conclusion":"success","steps":[
        {"name":"Validate source and synthetic release checks","conclusion":"failure" if case == "source" else "success"},
        {"name":"Build and verify unsigned Release archive","conclusion":"failure" if case == "archive" else "success"},
        {"name":"Test launch on compatible iPhone simulator","conclusion":"failure" if case == "simulator" else "success"}]}]}
elif "/actions/runs/" in route:
    result = {"name":"iOS beta preparation",
        "path":".github/workflows/wrong.yml" if case == "path" else ".github/workflows/ios-beta-preparation.yml",
        "status":"completed","conclusion":"failure" if case == "ci" else "success",
        "event":"pull_request","run_attempt":2 if case == "retry" else (3 if case == "retry3" else 1),
        "head_repository":{"full_name":repo},"head_sha":"b"*40 if case == "ci_sha" else sha,
        "head_branch":"other" if case == "branch" else "chore/b05-release-preparation",
        "actor":{"login":"gustavo-veloso"},"triggering_actor":{"login":"other" if case == "actor" else "gustavo-veloso"}}
elif "/files?" in route:
    text = {"filename":"private/other.txt" if case == "file" else "scripts/release/check_archive.py",
            "status":"modified","patch": "x"*49000 if case == "size" else "@@ synthetic fixture"}
    if case == "missing_patch":
        text.pop("patch")
    icon = {"filename":os.environ["ICON"],"status":"added",
            "sha":"b"*40 if case == "icon_sha" else os.environ["APPROVED_ICON"]}
    if case == "icon_patch":
        icon["patch"] = "unexpected binary patch"
    result = [text, icon]
    if case == "duplicate":
        result = [text, text]
    if case == "missing_icon":
        result = [text, {"filename":"README.md","status":"modified","patch":"@@ dummy"}]
elif "/pulls/17" in route and "--jq" in sys.argv:
    if case == "head_error":
        sys.exit(1)
    print("b"*40 if case == "stale" else sha)
    sys.exit(0)
elif "/pulls/17" in route:
    result = {"state":"closed" if case == "closed" else "open","draft":case == "draft",
        "user":{"login":"gustavo-veloso"},"base":{"ref":"main"},
        "head":{"repo":{"full_name":repo},"ref":"chore/b05-release-preparation","sha":sha},
        "changed_files":3 if case == "count" else 2}
else:
    sys.exit("Unexpected mock route")
print(json.dumps(result))
'''


def extract_runs(source):
    blocks = []
    lines = source.splitlines()
    for i, line in enumerate(lines):
        if line.strip() != "run: |":
            continue
        indent = len(line) - len(line.lstrip()) + 2
        block = []
        for child in lines[i+1:]:
            if child.strip() and not child.startswith(" " * indent):
                break
            block.append(child[indent:] if child else "")
        blocks.append("\n".join(block) + "\n")
    return blocks


class BetaReviewPolicyTests(unittest.TestCase):
    def setUp(self):
        self.source = WORKFLOW.read_text(encoding="utf-8")
        self.blocks = extract_runs(self.source)
        self.assertEqual(len(self.blocks), 3)

    def test_policy(self):
        self.assertIn("workflow_dispatch:", self.source)
        for trigger in ("pull_request:", "pull_request_target:", "workflow_run:"):
            self.assertNotIn(trigger, self.source)
        for setting in ("github.ref == 'refs/heads/main'", "github.actor == 'gustavo-veloso'",
                        "github.triggering_actor == 'gustavo-veloso'", "PR: '17'",
                        "github.run_attempt == 1", "persist-credentials: false",
                        "--max-turns 3", "approved icon; metadata only"):
            self.assertIn(setting, self.source)
        self.assertEqual(self.source.count("secrets."), 1)
        self.assertIn("secrets.CLAUDE_CODE_OAUTH_TOKEN", self.source)
        for forbidden in ("environment:", "pull-requests: write", "contents: write",
                          "actions: write", "issues: write"):
            self.assertNotIn(forbidden, self.source)
        ci = CI.read_text(encoding="utf-8")
        self.assertNotIn("secrets.", ci)
        self.assertNotIn("id-token: write", ci)
        self.assertIn("persist-credentials: false", ci)

    def test_bash_syntax(self):
        for block in self.blocks:
            subprocess.run(["bash", "-n"], input=block, text=True, check=True)

    @unittest.skipUnless(shutil.which("jq"), "jq required for synthetic guard tests")
    def test_guards(self):
        cases = ("valid", "retry", "retry3", "budget", "path", "ci", "ci_sha", "branch",
                 "actor", "source", "archive", "simulator", "closed", "draft", "file",
                 "missing_patch", "icon_sha", "icon_patch", "duplicate", "missing_icon",
                 "count", "size", "stale", "head_error")
        for case in cases:
            with self.subTest(case=case), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                gh = root / "gh"
                gh.write_text(MOCK, encoding="utf-8")
                gh.chmod(0o700)
                output = root / "output"
                env = dict(os.environ, PATH=str(root)+os.pathsep+os.environ["PATH"],
                           CASE=case, HEAD_SHA=SHA, REPO=REPO, PR="17",
                           CI_RUN="456", GITHUB_RUN_ID="123", GITHUB_RUN_ATTEMPT="1",
                           GITHUB_OUTPUT=str(output), ICON=ICON, APPROVED_ICON=APPROVED_ICON)
                ran = subprocess.run(["bash"], input=self.blocks[0], text=True, env=env,
                                     capture_output=True)
                if case in ("valid", "retry"):
                    self.assertEqual(ran.returncode, 0, ran.stderr)
                    result = dict(line.split("=",1) for line in output.read_text().splitlines())
                    self.assertEqual(result["head_sha"], SHA)
                    self.assertEqual(result["ci_run"], "456")
                    files = json.loads(result["diff"])
                    icon = next(f for f in files if f["filename"] == ICON)
                    self.assertEqual(icon, {"filename":ICON,"status":"added","sha":APPROVED_ICON,
                                            "binary":"approved icon; metadata only"})
                else:
                    self.assertNotEqual(ran.returncode, 0, case)
                    self.assertFalse(output.exists(), case)

    def test_result_validator(self):
        approved = {"verdict":"APPROVE","summary":"Synthetic review","findings":[]}
        changes = {"verdict":"CHANGES_REQUESTED","summary":"Synthetic finding","findings":["fix fixture"]}
        for case, result, tool_use, valid in (
            ("approve", approved, False, True), ("changes", changes, False, True),
            ("bad_approval", dict(approved, findings=["unexpected"]), False, False),
            ("empty_changes", dict(changes, findings=[]), False, False),
            ("bad_schema", dict(approved, unknown=True), False, False),
            ("tool_use", approved, True, False)):
            with self.subTest(case=case), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                execution = root / "claude-execution-output.json"
                messages = [{"type":"result","subtype":"success","is_error":False,
                             "result":json.dumps(result)}]
                if tool_use:
                    messages.insert(0, {"type":"assistant","message":{"content":[{"type":"tool_use"}]}})
                execution.write_text(json.dumps(messages), encoding="utf-8")
                output = root / "output"
                env = dict(os.environ, EXECUTION_FILE=str(execution), CONCLUSION="success",
                           RUNNER_TEMP=str(root), GITHUB_OUTPUT=str(output))
                run = subprocess.run(["bash"], input=self.blocks[1], text=True,
                                     env=env, capture_output=True)
                self.assertEqual(run.returncode == 0, valid, run.stderr)
                self.assertEqual(output.exists(), valid)
                if valid:
                    self.assertEqual(json.loads(output.read_text().split("=",1)[1]), result)


if __name__ == "__main__":
    unittest.main()
