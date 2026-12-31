"""Generate proposed manual App Store Connect export settings, not an upload."""
import argparse
import plistlib
import re
import sys


def make_options(bundle_id: str, team_id: str, profile_name: str, *, internal_only: bool = False) -> dict:
    if (not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", bundle_id)
            or bundle_id.lower().startswith("com.example.")):
        raise ValueError("Use an approved explicit, non-placeholder bundle ID")
    if not re.fullmatch(r"[A-Z0-9]{10}", team_id):
        raise ValueError("Expected a 10-character Apple Team ID")
    if not profile_name.strip() or any(ord(c) < 32 or ord(c) == 127 for c in profile_name):
        raise ValueError("Expected a valid provisioning profile name")
    result = {
        "method": "app-store-connect",
        "destination": "export",
        "signingStyle": "manual",
        "teamID": team_id,
        "signingCertificate": "Apple Distribution",
        "provisioningProfiles": {bundle_id: profile_name},
        "manageAppVersionAndBuildNumber": False,
    }
    if internal_only:
        result["testFlightInternalTestingOnly"] = True
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle-id", required=True)
    parser.add_argument("--team-id", required=True)
    parser.add_argument("--profile-name", required=True)
    parser.add_argument("--internal-only", action="store_true")
    args = parser.parse_args()
    try:
        result = make_options(args.bundle_id, args.team_id, args.profile_name, internal_only=args.internal_only)
    except ValueError as exc:
        parser.error(str(exc))
    # Write only configuration. No key, certificate, profile, network or upload.
    plistlib.dump(result, sys.stdout.buffer)


if __name__ == "__main__":
    main()
