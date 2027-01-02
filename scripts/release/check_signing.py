"""Validate signing inputs and archive metadata without printing signing data."""
import argparse
from datetime import datetime, timezone
import hashlib
import os
from pathlib import Path
import plistlib
import re

from export_options import make_options

BUNDLE_ID = "com.gustavoveloso.aipersonaltrainer"
APP_PATH = "Applications/AITrainer.app"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_plist(path):
    with path.open("rb") as stream:
        return plistlib.load(stream)


def fingerprint(certificate):
    # SHA-1 is the identity selector used by the macOS security command.
    # It is not used to create or verify a cryptographic signature.
    return hashlib.sha1(certificate).hexdigest().upper()


def validate_configuration(bundle_id, team_id, profile_name):
    make_options(bundle_id, team_id, profile_name)
    require(bundle_id == BUNDLE_ID, "Bundle ID does not match the project")


def check_entitlements(entitlements, bundle_id, team_id):
    require(entitlements.get("application-identifier") == f"{team_id}.{bundle_id}",
            "Unexpected application identifier")
    require(entitlements.get("com.apple.developer.team-identifier") == team_id,
            "Unexpected team entitlement")
    require(entitlements.get("get-task-allow", False) is False,
            "Debug entitlement is not permitted")


def check_profile_allowlist(claims, allowed, team_id):
    """Reject claims not authorized by the profile (Apple TN3125)."""
    require(isinstance(claims, dict) and isinstance(allowed, dict),
            "Invalid entitlement dictionary")
    for name, claim in claims.items():
        require(name in allowed, "App claims an entitlement absent from the profile")
        permitted = allowed[name]
        if isinstance(claim, list):
            require(isinstance(permitted, list), "Entitlement type mismatch")
            for item in claim:
                exact = any(type(item) is type(value) and item == value
                            for value in permitted)
                # An explicit App ID may still have a team wildcard for keychain groups.
                wildcard = (name == "keychain-access-groups"
                            and isinstance(item, str) and "*" not in item
                            and item.startswith(team_id + ".")
                            and len(item) > len(team_id) + 1
                            and team_id + ".*" in permitted)
                require(exact or wildcard, "App claims an unauthorized entitlement value")
        else:
            require(type(claim) is type(permitted) and claim == permitted,
                    "App claims an unauthorized entitlement value")


def check_profile(profile, identities, bundle_id, team_id, profile_name, now=None):
    validate_configuration(bundle_id, team_id, profile_name)
    require(profile.get("Name") == profile_name, "Unexpected profile name")
    require(profile.get("TeamIdentifier") == [team_id], "Unexpected profile team")
    require(profile.get("ApplicationIdentifierPrefix") == [team_id],
            "Unexpected application identifier prefix")
    require("ProvisionedDevices" not in profile and not profile.get("ProvisionsAllDevices"),
            "Expected an App Store distribution profile")
    entitlements = profile.get("Entitlements", {})
    check_entitlements(entitlements, bundle_id, team_id)
    require(entitlements.get("get-task-allow") is False, "Expected a distribution profile")
    expires = profile.get("ExpirationDate")
    require(isinstance(expires, datetime), "Missing profile expiration")
    if expires.tzinfo is None:
        expires = expires.replace(tzinfo=timezone.utc)
    require(expires > (now or datetime.now(timezone.utc)), "Profile is expired")
    uuid = profile.get("UUID", "")
    require(isinstance(uuid, str) and re.fullmatch(
        r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", uuid),
        "Invalid profile UUID")
    certificates = profile.get("DeveloperCertificates", [])
    require(isinstance(certificates, list) and len(certificates) == 1
            and isinstance(certificates[0], bytes), "Expected one distribution certificate")
    matches = re.findall(r'(?m)^\s*\d+\)\s+([0-9A-Fa-f]{40})\s+"Apple Distribution:[^"\r\n]+"',
                         identities)
    require(len(matches) == 1 and matches[0].upper() == fingerprint(certificates[0]),
            "Valid imported distribution identity does not match the profile")
    return uuid


def check_archive(root, entitlements, certificate, profile, bundle_id, team_id, release="bootstrap"):
    archive = read_plist(root / "Info.plist")
    require(archive.get("ApplicationProperties", {}).get("ApplicationPath") == APP_PATH,
            "Expected an iOS application archive")
    check_app(root / "Products" / APP_PATH, entitlements, certificate, profile, bundle_id, team_id, release)


def check_app(app, entitlements, certificate, profile, bundle_id, team_id, release="bootstrap"):
    version, build = {"bootstrap": ("0.0.1", "1"), "functional": ("0.1.0", "2")}[release]
    info = read_plist(app / "Info.plist")
    expected = {
        "CFBundleIdentifier": bundle_id,
        "CFBundleShortVersionString": version,
        "CFBundleDisplayName": "Upplus.ai",
        "CFBundleVersion": build,
        "MinimumOSVersion": "17.0",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "UIDeviceFamily": [1],
        "CFBundleExecutable": "AITrainer",
        "CFBundlePackageType": "APPL",
    }
    for name, value in expected.items():
        require(info.get(name) == value, "Unexpected archive metadata: " + name)
    primary_icon = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
    require(primary_icon.get("CFBundleIconName") == "AppIcon" and (app / "Assets.car").is_file(),
            "Expected compiled AppIcon asset")
    require((app / "AITrainer").is_file(), "Missing app executable")
    require((app / "_CodeSignature").is_dir(), "Missing code signature")
    require((app / "embedded.mobileprovision").is_file(), "Missing embedded profile")
    check_entitlements(entitlements, bundle_id, team_id)
    check_profile_allowlist(entitlements, profile.get("Entitlements"), team_id)
    require(certificate == profile["DeveloperCertificates"][0],
            "App signing certificate does not match profile")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["profile", "archive", "app"])
    parser.add_argument("--profile", required=True, type=Path)
    parser.add_argument("--identities", type=Path)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--app", type=Path)
    parser.add_argument("--entitlements", type=Path)
    parser.add_argument("--certificate", type=Path)
    parser.add_argument("--release", choices=["bootstrap", "functional"], default="bootstrap")
    args = parser.parse_args()
    try:
        bundle_id = os.environ["APPLE_BUNDLE_ID"]
        team_id = os.environ["APPLE_TEAM_ID"]
        profile_name = os.environ["APPLE_PROFILE_NAME"]
        profile = read_plist(args.profile)
        uuid = check_profile(profile, args.identities.read_text(),
                             bundle_id, team_id, profile_name)
        if args.mode == "profile":
            print(uuid)
        elif args.mode == "archive":
            check_archive(args.archive, read_plist(args.entitlements),
                          args.certificate.read_bytes(), profile, bundle_id, team_id, args.release)
            print("Signed archive metadata, entitlements and certificate verified.")
        else:
            check_app(args.app, read_plist(args.entitlements),
                      args.certificate.read_bytes(), profile, bundle_id, team_id, args.release)
            print("Exported app metadata, entitlements and certificate verified.")
    except (OSError, KeyError, ValueError, TypeError, AttributeError, plistlib.InvalidFileException):
        # Do not expose input values, filenames, certificate subjects or exception data.
        parser.exit(1, "Signing validation failed. Check the protected signing configuration.\n")


if __name__ == "__main__":
    main()
