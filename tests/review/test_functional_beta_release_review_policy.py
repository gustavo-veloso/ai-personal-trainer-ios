"""Synthetic checks for the bounded functional beta release review; never call GitHub or Claude."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/claude-functional-beta-release.yml"
CI = ROOT / ".github/workflows/functional-beta-release-review-policy-ci.yml"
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
    result = {"jobs":[{"name":"build-test","conclusion":"success","steps":[
        {"name":"Test TrainerCore","conclusion":"failure" if case == "step" else "success"},
        {"name":"Build and run workout UI tests","conclusion":"failure" if case == "ui_step" else "success"},
        {"name":"Test release policy and identity","conclusion":"failure" if case == "policy_step" else "success"},
        {"name":"Archive unsigned functional Release for iPhone","conclusion":"failure" if case == "archive_step" else "success"}]}]}
elif "/actions/runs/" in route:
    result = {"name":"Functional beta preparation CI",
        "path":".github/workflows/wrong.yml" if case == "path" else ".github/workflows/functional-beta-preparation-ci.yml",
        "status":"completed","conclusion":"failure" if case == "ci" else "success",
        "event":"pull_request","pull_requests":[{"number":44,"base":{"ref":"other" if case == "base" else "main"}}],"run_attempt":2 if case == "retry" else (3 if case == "retry3" else 1),
        "head_repository":{"full_name":repo},"head_sha":"b"*40 if case == "ci_sha" else sha,
        "head_branch":"other" if case == "branch" else "chore/functional-beta-preparation",
        "actor":{"login":"gustavo-veloso"},"triggering_actor":{"login":"other" if case == "actor" else "gustavo-veloso"}}
elif "/files?" in route:
    item = {"filename":"private/other.txt" if case == "file" else "scripts/release/upload_internal.sh",
            "status":"modified","patch": "x"*81000 if case == "size" else "@@ synthetic fixture"}
    if case == "missing_patch":
        item.pop("patch")
    if case == "empty_patch":
        item["patch"] = ""
    result = [item, item] if case == "duplicate" else [item]
elif "/pulls/44" in route and "--jq" in sys.argv:
    if case == "head_error":
        sys.exit(1)
    print("b"*40 if case == "stale" else sha)
    sys.exit(0)
elif "/pulls/44" in route:
    result = {"state":"closed" if case == "closed" else "open","draft":case == "draft",
        "user":{"login":"gustavo-veloso"},"base":{"ref":"main"},
        "head":{"repo":{"full_name":repo},"ref":"chore/functional-beta-preparation","sha":sha},
        "changed_files":2 if case in ("count", "duplicate") else 1}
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


class TrainerCoreReviewPolicyTests(unittest.TestCase):
    def setUp(self):
        self.source = WORKFLOW.read_text(encoding="utf-8")
        self.blocks = extract_runs(self.source)
        self.assertEqual(len(self.blocks), 3)

    def test_policy(self):
        self.assertIn("workflow_dispatch:", self.source)
        for trigger in ("pull_request:", "pull_request_target:", "workflow_run:"):
            self.assertNotIn(trigger, self.source)
        for setting in ("github.ref == 'refs/heads/main'", "github.actor == 'gustavo-veloso'",
                        "github.triggering_actor == 'gustavo-veloso'", "PR: '44'",
                        "github.run_attempt == 1", "persist-credentials: false",
                        "--max-turns 3", "Functional beta"):
            self.assertIn(setting, self.source)
        self.assertIn("--json-schema", self.source)
        self.assertIn('additionalProperties":false', self.source)
        self.assertIn('--disallowedTools "Read,mcp__*"', self.source)
        self.assertIn(".total_count <= 3", self.source)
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
                 "actor", "step", "ui_step", "policy_step", "archive_step", "base", "closed", "draft", "file",
                 "missing_patch", "empty_patch", "duplicate",
                 "count", "size", "stale", "head_error")
        for case in cases:
            with self.subTest(case=case), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                gh = root / "gh"
                gh.write_text(MOCK, encoding="utf-8")
                gh.chmod(0o700)
                output = root / "output"
                env = dict(os.environ, PATH=str(root)+os.pathsep+os.environ["PATH"],
                           CASE=case, HEAD_SHA=SHA, REPO=REPO, PR="44",
                           CI_RUN="456", GITHUB_RUN_ID="123", GITHUB_RUN_ATTEMPT="1",
                           GITHUB_OUTPUT=str(output))
                ran = subprocess.run(["bash"], input=self.blocks[0], text=True, env=env,
                                     capture_output=True)
                if case in ("valid", "retry"):
                    self.assertEqual(ran.returncode, 0, ran.stderr)
                    result = dict(line.split("=",1) for line in output.read_text().splitlines())
                    self.assertEqual(result["head_sha"], SHA)
                    self.assertEqual(result["ci_run"], "456")
                    files = json.loads(result["diff"])
                    self.assertEqual(files, [{"filename":"scripts/release/upload_internal.sh",
                                              "status":"modified","patch":"@@ synthetic fixture"}])
                else:
                    self.assertNotEqual(ran.returncode, 0, case)
                    self.assertFalse(output.exists(), case)

    def test_result_validator(self):
        approved = {"verdict":"APPROVE","summary":"Synthetic review","findings":[]}
        changes = {"verdict":"CHANGES_REQUESTED","summary":"Synthetic finding","findings":["fix fixture"]}
        def final(value):
            return {"type":"result","subtype":"success","is_error":False,"structured_output":value}
        def tool(name, value):
            return {"type":"assistant","message":{"content":[{"type":"tool_use","name":name,"input":value}]}}
        cases = (
            ("approve", [final(approved)], None),
            ("changes", [final(changes)], None),
            ("structured_output", [tool("StructuredOutput", approved), final(approved)], None),
            ("structured_retry", [tool("StructuredOutput", {"verdict":"bad"}),
                                  tool("StructuredOutput", changes), final(changes)], None),
            ("legacy_text", [{"type":"result","subtype":"success","is_error":False,
                              "result":json.dumps(approved)}], "MISSING_STRUCTURED_RESULT"),
            ("bad_approval", [final(dict(approved, findings=["unexpected"]))], "VERDICT_FINDINGS_MISMATCH"),
            ("empty_changes", [final(dict(changes, findings=[]))], "VERDICT_FINDINGS_MISMATCH"),
            ("bad_schema", [final(dict(approved, unknown=True))], "INVALID_RESULT_KEYS"),
            ("bad_verdict", [final(dict(approved, verdict="OTHER"))], "INVALID_VERDICT"),
            ("summary_length", [final(dict(approved, summary="x"*1201))], "INVALID_SUMMARY_LENGTH"),
            ("finding_length", [final(dict(changes, findings=["x"*801]))], "INVALID_FINDING_LENGTH"),
            ("finding_count", [final(dict(changes, findings=["fixture"]*6))], "INVALID_FINDINGS_COUNT"),
            ("tool_use", [tool("Read", {"path":"SYNTHETIC_PRIVATE_SENTINEL"}), final(approved)],
             "OPERATIONAL_TOOL_USE"),
            ("mcp_use", [tool("mcp__example", {}), final(approved)], "OPERATIONAL_TOOL_USE"),
            ("bash_use", [tool("Bash", {}), final(approved)], "OPERATIONAL_TOOL_USE"),
            ("mismatch", [tool("StructuredOutput", changes), final(approved)], "STRUCTURED_RESULT_MISMATCH"),
            ("too_many_emissions", [tool("StructuredOutput", approved)]*4+[final(approved)],
             "TOO_MANY_STRUCTURED_EMISSIONS"),
            ("multiple_results", [final(approved), final(changes)], "RESULT_COUNT"),
            ("failed_sdk", [dict(final(approved), subtype="error_max_turns", is_error=True)],
             "SDK_RESULT_NOT_SUCCESS"),
        )
        for case, messages, error in cases:
            with self.subTest(case=case), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                execution = root / "claude-execution-output.json"
                execution.write_text(json.dumps(messages), encoding="utf-8")
                output = root / "output"
                env = dict(os.environ, EXECUTION_FILE=str(execution), CONCLUSION="success",
                           RUNNER_TEMP=str(root), GITHUB_OUTPUT=str(output))
                run = subprocess.run(["bash"], input=self.blocks[1], text=True, env=env, capture_output=True)
                valid = error is None
                self.assertEqual(run.returncode == 0, valid, run.stderr)
                self.assertEqual(output.exists(), valid)
                self.assertNotIn("SYNTHETIC_PRIVATE_SENTINEL", run.stdout+run.stderr)
                if valid:
                    self.assertEqual(json.loads(output.read_text().split("=",1)[1]), messages[-1]["structured_output"])
                else:
                    self.assertIn("Review validation blocked: "+error, run.stderr)

    def test_invalid_json_reports_only_safe_reason(self):
        for payload, reason in (
            ("SYNTHETIC_PRIVATE_SENTINEL", "INVALID_EXECUTION_JSON"),
            ('[{"type":"result","type":"other"}]', "DUPLICATE_JSON_KEY"),
        ):
            with self.subTest(reason=reason), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                execution = root / "claude-execution-output.json"
                execution.write_text(payload, encoding="utf-8")
                output = root / "output"
                env = dict(os.environ, EXECUTION_FILE=str(execution), CONCLUSION="success",
                           RUNNER_TEMP=str(root), GITHUB_OUTPUT=str(output))
                run = subprocess.run(["bash"], input=self.blocks[1], text=True, env=env, capture_output=True)
                self.assertNotEqual(run.returncode, 0)
                self.assertFalse(output.exists())
                self.assertIn(reason, run.stderr)
                self.assertNotIn("SYNTHETIC_PRIVATE_SENTINEL", run.stdout+run.stderr)


if __name__ == "__main__":
    unittest.main()
