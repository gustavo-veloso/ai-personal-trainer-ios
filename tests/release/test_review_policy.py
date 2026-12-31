"""Synthetic tests for the bounded B04 review workflow; no GitHub or Claude access."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/claude-release-preflight.yml"
SHA = "a" * 40
REPO = "gustavo-veloso/ai-personal-trainer-ios"
MOCK = r'''#!/usr/bin/env python3
import json, os, sys
route = sys.argv[2]
case = os.environ["CASE"]
sha = os.environ["HEAD_SHA"]
repo = os.environ["REPO"]
if "/runs?event=" in route:
    result = {"total_count": 4 if case == "budget" else 1, "workflow_runs": [{"id": 123}]}
elif route.endswith("/jobs?per_page=100"):
    result = {"jobs":[{"name":"unsigned-archive","conclusion":"success","steps":[
        {"name":"Test release preparation","conclusion":"success"},
        {"name":"Archive unsigned Release for a physical iPhone","conclusion":"failure" if case == "step" else "success"}]}]}
elif "/actions/runs/" in route:
    result = {"name":"iOS release preflight","path":".github/workflows/wrong.yml" if case == "path" else ".github/workflows/ios-release-preflight.yml",
        "status":"completed","conclusion":"failure" if case == "ci" else "success","event":"pull_request","run_attempt":2 if case == "retry" else (3 if case == "retry3" else 1),
        "head_repository":{"full_name":repo},"head_sha": "b"*40 if case == "ci_sha" else sha,
        "head_branch":"chore/b04-release-preflight","actor":{"login":"gustavo-veloso"},"triggering_actor":{"login":"gustavo-veloso"}}
elif "/files?" in route:
    result = [{"filename":"unapproved/private.txt" if case == "file" else "scripts/release/check_archive.py",
        "status":"modified","patch":"x"*33000 if case == "size" else "@@ synthetic fixture"}]
elif "/pulls/11" in route and "--jq" in sys.argv:
    print("b"*40 if case == "stale" else sha)
    sys.exit(0)
elif "/pulls/11" in route:
    result = {"state":"closed" if case == "closed" else "open","draft":False,"user":{"login":"gustavo-veloso"},
      "base":{"ref":"main"},"head":{"repo":{"full_name":repo},"ref":"chore/b04-release-preflight","sha":sha},"changed_files":1}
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


class TestReviewPolicy(unittest.TestCase):
    def setUp(self):
        self.source = WORKFLOW.read_text(encoding="utf-8")
        self.blocks = extract_runs(self.source)
        self.assertEqual(len(self.blocks), 3)

    def test_policy(self):
        self.assertIn("workflow_dispatch:", self.source)
        self.assertNotIn("pull_request:", self.source)
        self.assertNotIn("workflow_run:", self.source)
        self.assertIn("github.ref == 'refs/heads/main'", self.source)
        self.assertIn("PR: '11'", self.source)
        self.assertIn("github.run_attempt == 1", self.source)
        self.assertIn("persist-credentials: false", self.source)
        self.assertEqual(self.source.count("secrets."), 1)
        self.assertIn("secrets.CLAUDE_CODE_OAUTH_TOKEN", self.source)
        self.assertNotIn("environment:", self.source)
        self.assertNotIn("pull-requests: write", self.source)
        self.assertNotIn("contents: write", self.source)
        self.assertNotIn("actions: write", self.source)

    def test_bash_syntax(self):
        for block in self.blocks:
            subprocess.run(["bash", "-n"], input=block, text=True, check=True)

    @unittest.skipUnless(shutil.which("jq"), "jq required for synthetic guard tests")
    def test_guards(self):
        for case in ("valid", "retry", "retry3", "budget", "path", "ci", "ci_sha", "step", "closed", "file", "size", "stale"):
            with self.subTest(case=case), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                gh = root / "gh"
                gh.write_text(MOCK, encoding="utf-8")
                gh.chmod(0o700)
                output = root / "output"
                env = dict(os.environ, PATH=str(root)+os.pathsep+os.environ["PATH"],
                           CASE=case, HEAD_SHA=SHA, REPO=REPO, PR="11",
                           CI_RUN="456", GITHUB_RUN_ID="123", GITHUB_RUN_ATTEMPT="1",
                           GITHUB_OUTPUT=str(output))
                ran = subprocess.run(["bash"], input=self.blocks[0], text=True, env=env,
                                     capture_output=True)
                if case in ("valid", "retry"):
                    self.assertEqual(ran.returncode, 0, ran.stderr)
                    self.assertIn("head_sha="+SHA, output.read_text())
                else:
                    self.assertNotEqual(ran.returncode, 0)
                    self.assertFalse(output.exists())
                    if case == "size":
                        self.assertIn("Review diff exceeds the allowed size", ran.stderr)
                    elif case == "stale":
                        self.assertIn("Review head changed", ran.stderr)


if __name__ == "__main__":
    unittest.main()
