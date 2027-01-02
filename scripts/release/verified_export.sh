#!/usr/bin/env bash
# Source from the guarded local validation or owner-authorized upload entry point.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    echo "Use a guarded release entry point." >&2
    exit 1
fi
source scripts/release/signed_archive.sh
stage 'Prepare manual export options for internal testing only.'
# Xcode must support the internal-only export option. Do not silently omit it.
xcodebuild -help > "$work/xcode-help.log" 2>&1 ||
    fail 'Could not inspect Xcode export options.'
grep -Fq testFlightInternalTestingOnly "$work/xcode-help.log" ||
    fail 'Required internal-only export option is unavailable.'
python3 scripts/release/export_options.py --bundle-id "$APPLE_BUNDLE_ID" \
    --team-id "$APPLE_TEAM_ID" --profile-name "$APPLE_PROFILE_NAME" --internal-only \
    > "$work/ExportOptions.plist"
# destination=export; do not allow provisioning updates or any upload.
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
    -exportOptionsPlist "$work/ExportOptions.plist" > "$work/export.log" 2>&1 \
    || fail 'Local IPA export failed. No private build log is retained.'

stage 'Validate the IPA container and its signed device app.'
ipa="$(python3 scripts/release/check_export.py "$work/export")" ||
    fail 'Local IPA container validation failed.'
mkdir "$work/extracted"
ditto -x -k "$ipa" "$work/extracted" > "$work/extract.log" 2>&1 ||
    fail 'Could not unpack the local IPA.'
app="$work/extracted/Payload/AITrainer.app"
codesign --verify --deep --strict "$app" > "$work/export-verify.log" 2>&1 ||
    fail 'Exported app signature verification failed.'
cmp -s "$work/profile.mobileprovision" "$app/embedded.mobileprovision" ||
    fail 'Exported profile does not match the supplied profile.'
codesign -d --entitlements :- "$app" > "$work/export-entitlements.plist" 2>/dev/null ||
    fail 'Could not read exported app entitlements.'
mkdir "$work/export-certs"
(
    cd "$work/export-certs"
    codesign -d --extract-certificates "$app" >/dev/null 2>&1
) || fail 'Could not extract the exported signing certificate.'
python3 scripts/release/check_signing.py app --app "$app" \
    --profile "$work/profile.plist" --identities "$work/identities.txt" \
    --entitlements "$work/export-entitlements.plist" --certificate "$work/export-certs/codesign0" --release "$release_identity"
xcrun lipo "$app/AITrainer" -verify_arch arm64 >/dev/null 2>&1 ||
    fail 'Exported executable does not contain arm64.'
stage 'Local internal-only IPA verified.'
