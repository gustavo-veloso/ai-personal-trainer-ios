"""Verify the minimum unsigned Phase 0 iPhone archive. No signing or network."""
import argparse
import plistlib
from pathlib import Path


def verify_archive(root: Path, release="bootstrap") -> None:
    version, build = {"bootstrap": ("0.0.1", "1"), "functional": ("0.1.0", "2")}[release]
    relative = "Applications/AITrainer.app"
    with (root / "Info.plist").open("rb") as stream:
        archive = plistlib.load(stream)
    if archive.get("ApplicationProperties", {}).get("ApplicationPath") != relative:
        raise ValueError("Expected an iOS application archive")
    app = root / "Products" / relative
    with (app / "Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    expected = {
        "CFBundleIdentifier": "com.gustavoveloso.aipersonaltrainer",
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
        if info.get(name) != value:
            raise ValueError(f"Unexpected archive metadata: {name}")
    primary_icon = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
    if primary_icon.get("CFBundleIconName") != "AppIcon" or not (app / "Assets.car").is_file():
        raise ValueError("Expected compiled AppIcon asset")
    if not (app / "AITrainer").is_file():
        raise ValueError("Missing app executable")
    if (app / "embedded.mobileprovision").exists() or (app / "_CodeSignature").exists():
        raise ValueError("Preflight archive must not contain signing material")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--release", choices=["bootstrap", "functional"], default="bootstrap")
    args = parser.parse_args()
    try:
        verify_archive(args.archive, args.release)
    except (OSError, ValueError, TypeError, AttributeError, plistlib.InvalidFileException) as exc:
        parser.exit(1, f"Archive validation failed: {exc}\n")
    print("Archive metadata verified: registered bundle ID, expected release identity, iOS 17.0, iPhoneOS.")


if __name__ == "__main__":
    main()
