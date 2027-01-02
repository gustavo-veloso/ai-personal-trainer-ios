#!/usr/bin/env bash
# Source only in an approved, ephemeral macOS signing or export job.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    echo "Use the guarded signing or export entry point." >&2
    exit 1
fi
set -euo pipefail
umask 077
release_identity="${release_identity:-bootstrap}"
[[ "$release_identity" == bootstrap || "$release_identity" == functional ]] || exit 1
: "${RUNNER_TEMP:?}" "${APPLE_DISTRIBUTION_P12_BASE64:?}" "${APPLE_DISTRIBUTION_P12_PASSWORD:?}" "${APPLE_PROFILE_BASE64:?}"
: "${APPLE_BUNDLE_ID:?}" "${APPLE_TEAM_ID:?}" "${APPLE_PROFILE_NAME:?}" "${DEVELOPER_DIR:?}"
# Keep input secrets in this shell, not in subprocess environments.
export -n APPLE_DISTRIBUTION_P12_BASE64 APPLE_DISTRIBUTION_P12_PASSWORD APPLE_PROFILE_BASE64
work="$(mktemp -d "$RUNNER_TEMP/upplus-signing.XXXXXX")"
keychain="$work/signing.keychain-db"
installed_profile=""
cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    if [[ -n "$installed_profile" ]]; then
        rm -f "$installed_profile"
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

stage() { printf '%s\n' "$1"; }
fail() { printf '%s\n' "$1" >&2; exit 1; }

stage 'Decode signing inputs.'
printf '%s' "$APPLE_DISTRIBUTION_P12_BASE64" | base64 -D > "$work/distribution.p12" 2>/dev/null \
    || fail 'Invalid certificate encoding.'
printf '%s' "$APPLE_PROFILE_BASE64" | base64 -D > "$work/profile.mobileprovision" 2>/dev/null \
    || fail 'Invalid profile encoding.'
unset APPLE_DISTRIBUTION_P12_BASE64 APPLE_PROFILE_BASE64

stage 'Import distribution identity into a temporary keychain.'
keychain_password="$(openssl rand -hex 32)"
{
    security create-keychain -p "$keychain_password" "$keychain" &&
    security set-keychain-settings -lut 3600 "$keychain" &&
    security unlock-keychain -p "$keychain_password" "$keychain" &&
    security import "$work/distribution.p12" -P "$APPLE_DISTRIBUTION_P12_PASSWORD" \
        -t cert -f pkcs12 -k "$keychain" -T /usr/bin/codesign &&
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s \
        -k "$keychain_password" "$keychain" &&
    security list-keychains -d user -s "$keychain"
} > "$work/keychain.log" 2>&1 || fail 'Temporary signing keychain setup failed.'
unset APPLE_DISTRIBUTION_P12_PASSWORD keychain_password
rm -f "$work/distribution.p12"
security find-identity -v -p codesigning "$keychain" > "$work/identities.txt" 2>/dev/null \
    || fail 'Could not inspect the temporary signing identity.'

stage 'Validate distribution profile and identity.'
security cms -D -i "$work/profile.mobileprovision" -o "$work/profile.plist" >/dev/null 2>&1 \
    || fail 'Could not decode the provisioning profile.'
uuid="$(python3 scripts/release/check_signing.py profile \
    --profile "$work/profile.plist" --identities "$work/identities.txt")"
profile_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profile_dir"
profile_path="$profile_dir/$uuid.mobileprovision"
[[ ! -e "$profile_path" && ! -L "$profile_path" ]] || fail 'A profile with the same identifier is already installed.'
# Mark the path before copying so that cleanup also removes a partial copy.
installed_profile="$profile_path"
cp "$work/profile.mobileprovision" "$installed_profile"

stage 'Build the signed device archive with manual signing.'
[[ -d "$DEVELOPER_DIR" ]] || fail 'The required Xcode installation is unavailable.'
archive="$work/AITrainer-signed.xcarchive"
xcodebuild -project AITrainer.xcodeproj -scheme AITrainer \
    -configuration Release -destination 'generic/platform=iOS' \
    -archivePath "$archive" -derivedDataPath "$work/derived" \
    CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES \
    CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$APPLE_TEAM_ID" \
    CODE_SIGN_IDENTITY='Apple Distribution' PROVISIONING_PROFILE_SPECIFIER="$APPLE_PROFILE_NAME" \
    archive > "$work/archive.log" 2>&1 \
    || fail 'Signed Xcode archive failed. No private build log is retained.'

stage 'Verify signature, embedded profile, entitlements, certificate and architecture.'
app="$archive/Products/Applications/AITrainer.app"
codesign --verify --deep --strict "$app" > "$work/verify.log" 2>&1 \
    || fail 'Code signature verification failed.'
cmp -s "$work/profile.mobileprovision" "$app/embedded.mobileprovision" \
    || fail 'Embedded provisioning profile does not match the supplied profile.'
codesign -d --entitlements :- "$app" > "$work/entitlements.plist" 2>/dev/null \
    || fail 'Could not read the signed entitlements.'
(
    cd "$work"
    codesign -d --extract-certificates "$app" >/dev/null 2>&1
) || fail 'Could not extract the app signing certificate.'
python3 scripts/release/check_signing.py archive \
    --archive "$archive" --profile "$work/profile.plist" \
    --identities "$work/identities.txt" --entitlements "$work/entitlements.plist" \
    --certificate "$work/codesign0" --release "$release_identity"
xcrun lipo "$app/AITrainer" -verify_arch arm64 >/dev/null 2>&1 \
    || fail 'The device executable does not contain arm64.'
stage 'Signed device archive verified.'
