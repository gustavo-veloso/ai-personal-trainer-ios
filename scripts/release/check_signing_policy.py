"""Check that the protected signing environment has the expected gate."""
import argparse
import json
from pathlib import Path

OWNER = "gustavo-veloso"


def validate_policy(environment, branches):
    if environment.get("name") != "testflight":
        raise ValueError("Unexpected environment")
    if environment.get("can_admins_bypass") is True:
        raise ValueError("Administrator bypass is enabled")
    rules = environment.get("protection_rules", [])
    reviewer_rules = [r for r in rules if r.get("type") == "required_reviewers"]
    if len(reviewer_rules) != 1:
        raise ValueError("Expected one required-reviewer rule")
    rule = reviewer_rules[0]
    reviewers = rule.get("reviewers", [])
    if (rule.get("prevent_self_review") is not False or len(reviewers) != 1
            or reviewers[0].get("type") != "User"
            or reviewers[0].get("reviewer", {}).get("login") != OWNER):
        raise ValueError("Unexpected reviewer configuration")
    policy = environment.get("deployment_branch_policy") or {}
    if policy.get("custom_branch_policies") is not True or policy.get("protected_branches") is not False:
        raise ValueError("Expected selected deployment branches")
    entries = branches.get("branch_policies", [])
    if (branches.get("total_count") != 1 or len(entries) != 1
            or entries[0].get("name") != "main" or entries[0].get("type", "branch") != "branch"):
        raise ValueError("Expected only the main deployment branch")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("environment", type=Path)
    parser.add_argument("branches", type=Path)
    args = parser.parse_args()
    try:
        validate_policy(json.loads(args.environment.read_text()), json.loads(args.branches.read_text()))
    except (OSError, ValueError, AttributeError, TypeError):
        parser.exit(1, "Environment policy check failed; signing is blocked.\n")
    print("Required reviewer and main-only deployment policy verified.")
    print("Confirm administrator bypass is disabled in the GitHub environment UI before approval.")


if __name__ == "__main__":
    main()
