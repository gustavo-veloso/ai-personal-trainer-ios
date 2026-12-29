"""Test the actual B02 prepare shell block against deterministic GitHub API fixtures."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[2]
REVIEW = (ROOT / ".github/workflows/claude-ios.yml").read_text()
CI = (ROOT / ".github/workflows/ios-ci.yml").read_text()
REPO = "gustavo-veloso/ai-personal-trainer-ios"
HEAD = "a" * 40
OWNER = {"login": "gustavo-veloso"}
PREFIX = f"repos/{REPO}/"
PR_PATH = PREFIX + "pulls/7"
FILES_PATH = PR_PATH + "/files?per_page=10"
RUNS_PATH = PREFIX + "actions/workflows/claude-ios.yml/runs?event=workflow_run&per_page=100"
CI_ID_PATH = PREFIX + "actions/workflows/ios-ci.yml"
CI_RUN_PATH = PREFIX + "actions/runs/123"
JOBS_PATH = CI_RUN_PATH + "/jobs?per_page=100"

def shell_blocks(source):
    return [textwrap.dedent(x) for x in re.findall(
        r"^        run: \|\n((?:^          [^\n]*\n|^\n)+)", source, re.M)]

PREPARE = shell_blocks(REVIEW)[0]

class PolicyTests(unittest.TestCase):
    def setUp(self):
        self.fixtures = {
            PR_PATH: {
                "state": "open", "draft": False, "user": OWNER,
                "base": {"ref": "main"},
                "head": {"repo": {"full_name": REPO},
                         "ref": "feat/b02-ios-bootstrap", "sha": HEAD},
                "changed_files": 1,
            },
            FILES_PATH: [{"filename": "AITrainer/App/AITrainerApp.swift", "status": "added", "patch": "+pass"}],
            RUNS_PATH: {"total_count": 1, "workflow_runs": [{"id": 42}]},
            CI_ID_PATH: {"id": 99},
            CI_RUN_PATH: {
                "workflow_id": 99, "status": "completed", "conclusion": "success",
                "event": "pull_request", "run_attempt": 1, "head_sha": HEAD,
                "head_repository": {"full_name": REPO},
                "head_branch": "feat/b02-ios-bootstrap",
                "actor": OWNER, "triggering_actor": OWNER,
            },
            JOBS_PATH: {"jobs": [{"name": "build-test", "conclusion": "success",
                "steps": [{"name": "Build and run launch UI test", "conclusion": "success"}]}]},
        }

    def invoke(self, expected, **overrides):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "responses.json").write_text(json.dumps(self.fixtures))
            gh = root / "gh"
            gh.write_text("""#!/usr/bin/env python3
import json, os, subprocess, sys
args = sys.argv[1:]
assert args[0] == "api"
response = json.load(open(os.environ["FIXTURES"]))[args[1]]
if "--jq" in args:
    subprocess.run(["jq", "-r", args[args.index("--jq")+1]],
                   input=json.dumps(response), text=True, check=True)
else:
    print(json.dumps(response))
""")
            gh.chmod(0o755)
            output = root / "output"
            env = dict(os.environ, PATH=tmp + ":" + os.environ["PATH"],
                       FIXTURES=str(root / "responses.json"), REPO=REPO,
                       PR="7", HEAD_SHA=HEAD, CI_RUN="123", EVENT="workflow_run",
                       GITHUB_RUN_ID="42", GITHUB_RUN_ATTEMPT="1",
                       GITHUB_OUTPUT=str(output))
            env.update(overrides)
            result = subprocess.run(["bash", "-c", PREPARE], env=env,
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode == 0, expected, result.stderr)
            if expected:
                lines = dict(line.split("=", 1) for line in output.read_text().splitlines())
                self.assertEqual(lines["head_sha"], HEAD)
                self.assertEqual(lines["pr"], "7")
                self.assertEqual(lines["ci_run"], env["CI_RUN"])
                self.assertEqual(json.loads(lines["diff"])[0]["filename"], "AITrainer/App/AITrainerApp.swift")
            else:
                self.assertFalse(output.exists())

    def test_valid_auto(self):
        self.invoke(True)

    def test_all_eight_b02_files(self):
        self.fixtures[FILES_PATH].extend(
            {"filename": name, "status": "added", "patch": "+test"}
            for name in [
                "AITrainer.xcodeproj/project.pbxproj",
                "AITrainer.xcodeproj/xcshareddata/xcschemes/AITrainer.xcscheme",
                "AITrainer/Features/Today/ContentView.swift",
                "AITrainer/Resources/Localization/en.lproj/Localizable.strings",
                "AITrainer/Resources/Localization/pt-BR.lproj/Localizable.strings",
                "AITrainerUITests/LaunchTests.swift",
                "README.md",
            ]
        )
        self.fixtures[PR_PATH]["changed_files"] = 8
        self.invoke(True)

    def test_ninth_file_rejected(self):
        self.fixtures[PR_PATH]["changed_files"] = 9
        self.invoke(False)

    def test_unapproved_swift_file_rejected(self):
        self.fixtures[FILES_PATH][0]["filename"] = "AITrainer/App/Other.swift"
        self.invoke(False)

    def test_manual_dispatch_rejected(self):
        self.invoke(False, EVENT="workflow_dispatch", CI_RUN="")

    def test_bad_pr_input(self):
        self.invoke(False, PR="7;echo bad")

    def test_auto_wrong_pr(self):
        self.invoke(False, PR="8")

    def test_wrong_sha(self):
        self.invoke(False, HEAD_SHA="b" * 40)

    def test_draft(self):
        self.fixtures[PR_PATH]["draft"] = True
        self.invoke(False)

    def test_fork(self):
        self.fixtures[PR_PATH]["head"]["repo"]["full_name"] = "other/fork"
        self.invoke(False)

    def test_non_owner_pr(self):
        self.fixtures[PR_PATH]["user"] = {"login": "other"}
        self.invoke(False)

    def test_wrong_branch(self):
        self.fixtures[PR_PATH]["head"]["ref"] = "feat/other"
        self.invoke(False)

    def test_out_of_scope_file(self):
        self.fixtures[FILES_PATH][0]["filename"] = ".github/workflows/bad.yml"
        self.invoke(False)

    def test_traversal(self):
        self.fixtures[FILES_PATH][0]["filename"] = "AITrainer/../bad.swift"
        self.invoke(False)

    def test_oversize_diff(self):
        self.fixtures[FILES_PATH][0]["patch"] = "x" * 33000
        self.invoke(False)

    def test_wrong_file_count(self):
        self.fixtures[PR_PATH]["changed_files"] = 2
        self.invoke(False)

    def test_wrong_ci_workflow(self):
        self.fixtures[CI_RUN_PATH]["workflow_id"] = 100
        self.invoke(False)

    def test_failed_ci(self):
        self.fixtures[CI_RUN_PATH]["conclusion"] = "failure"
        self.invoke(False)

    def test_skipped_test_job(self):
        self.fixtures[JOBS_PATH]["jobs"][0]["conclusion"] = "skipped"
        self.invoke(False)

    def test_failed_test_step(self):
        self.fixtures[JOBS_PATH]["jobs"][0]["steps"][0]["conclusion"] = "failure"
        self.invoke(False)

    def test_ci_fork(self):
        self.fixtures[CI_RUN_PATH]["head_repository"]["full_name"] = "other/fork"
        self.invoke(False)

    def test_wrong_ci_actor(self):
        self.fixtures[CI_RUN_PATH]["triggering_actor"] = {"login": "other"}
        self.invoke(False)

    def test_ci_rerun(self):
        self.fixtures[CI_RUN_PATH]["run_attempt"] = 2
        self.invoke(False)

    def test_review_rerun(self):
        self.invoke(False, GITHUB_RUN_ATTEMPT="2")

    def test_budget_exhausted(self):
        self.fixtures[RUNS_PATH]["total_count"] = 4
        self.invoke(False)

    def test_missing_current_run(self):
        self.fixtures[RUNS_PATH]["workflow_runs"] = [{"id": 41}]
        self.invoke(False)

    def test_shell_syntax(self):
        for shell in shell_blocks(REVIEW) + shell_blocks(CI):
            subprocess.run(["bash", "-n"], input=shell, text=True, check=True)

    def test_separation(self):
        self.assertNotIn("secrets.", CI)
        self.assertNotIn("id-token:", CI)
        self.assertNotIn("pull_request_target:", CI)
        self.assertNotIn("write", re.sub(r"^#.*$", "", CI, flags=re.M))
        self.assertIn("ref: ${{ github.sha }}", REVIEW)
        self.assertNotIn("ref: ${{ github.event.pull_request.head.sha }}", REVIEW)
        self.assertNotIn("download-artifact", REVIEW)
        self.assertIn("pull-requests: write", REVIEW.split("  publish:", 1)[1])
        self.assertNotIn("pull-requests: write", REVIEW.split("  publish:", 1)[0])
        self.assertIn("github.event.workflow_run.conclusion == 'success'", REVIEW)
        self.assertIn("github.event.workflow_run.head_repository.full_name == github.repository", REVIEW)
        self.assertIn("github.event.pull_request.head.repo.full_name == github.repository", CI)
        self.assertIn("runs-on: macos-26", CI)
        self.assertIn('github.event.pull_request.number == 7', CI)
        self.assertNotIn("workflow_dispatch:", REVIEW)
        self.assertIn('ref: ${{ github.event.pull_request.head.sha }}', CI)
        self.assertIn("CODE_SIGNING_ALLOWED=NO test", CI)
        self.assertIn('git rev-parse HEAD', CI)

if __name__ == "__main__":
    unittest.main()
