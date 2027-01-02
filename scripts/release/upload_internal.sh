#!/usr/bin/env bash
# The sole upload entry point. Never submit for review or manage testers.
set -euo pipefail
umask 077
[[ "$#" == 0 && "${GITHUB_ACTIONS:-}" == true &&
    "${GITHUB_REPOSITORY:-}" == gustavo-veloso/ai-personal-trainer-ios &&
    "${GITHUB_REF:-}" == refs/heads/main &&
    "${GITHUB_EVENT_NAME:-}" == workflow_dispatch &&
    "${GITHUB_ACTOR:-}" == gustavo-veloso &&
    "${GITHUB_TRIGGERING_ACTOR:-}" == gustavo-veloso &&
    "${GITHUB_RUN_ATTEMPT:-}" == 1 &&
    ( "${CONFIRMATION:-}" == UPLOAD_INTERNAL_ONLY_BUILD_1 || "${CONFIRMATION:-}" == UPLOAD_FUNCTIONAL_INTERNAL_ONLY_BUILD_2 ) &&
    "${OWNER_ONLY_CONFIRMED:-}" == 'true' &&
    "${EXPECTED_SHA:-}" =~ ^[0-9a-f]{40}$ &&
    "${EXPECTED_SHA:-}" == "${GITHUB_SHA:-}" ]] ||
    { echo 'Owner-only upload authorization missing.' >&2; exit 1; }
release_identity=bootstrap
if [[ "$CONFIRMATION" == UPLOAD_FUNCTIONAL_INTERNAL_ONLY_BUILD_2 ]]; then
    release_identity=functional
fi
: "${ASC_API_PRIVATE_KEY:?}" "${ASC_API_KEY_ID:?}" "${ASC_API_ISSUER_ID:?}"
[[ "$ASC_API_KEY_ID" =~ ^[A-Z0-9]{10}$ &&
    "$ASC_API_ISSUER_ID" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] ||
    { echo 'Invalid upload key identifiers.' >&2; exit 1; }
# Do not pass the private key to build, signing or validation subprocesses.
export -n ASC_API_PRIVATE_KEY
source scripts/release/verified_export.sh

stage 'Prepare the one-time private upload key.'
keys="$work/upload-keys"
mkdir -m 700 "$keys"
key="$keys/AuthKey_${ASC_API_KEY_ID}.p8"
printf '%s\n' "$ASC_API_PRIVATE_KEY" > "$key"
unset ASC_API_PRIVATE_KEY
chmod 600 "$key"
openssl pkey -in "$key" -noout > "$work/upload-key-check.log" 2>&1 ||
    fail 'Invalid upload private key.'
# Apple altool accepts exported IPA files; the export uses the internal-only option.
# The key lives only in the same ephemeral work directory, covered by the cleanup trap.
xcrun altool --help > "$work/altool-help.log" 2>&1 ||
    fail 'Could not inspect the installed upload tool.'
for option in --validate-app --upload-app --apiKey --apiIssuer; do
    grep -Fq -- "$option" "$work/altool-help.log" || fail 'Required upload tool option unavailable.'
done
stage 'Validate the verified package with App Store Connect.'
API_PRIVATE_KEYS_DIR="$keys" xcrun altool --validate-app -f "$ipa" -t ios \
    --apiKey "$ASC_API_KEY_ID" --apiIssuer "$ASC_API_ISSUER_ID" > "$work/apple-validation.log" 2>&1 ||
    fail 'Apple validation failed. No upload attempted; inspect App Store Connect before another attempt.'
stage 'Send one internal-testing-only build to App Store Connect.'
API_PRIVATE_KEYS_DIR="$keys" xcrun altool --upload-app -f "$ipa" -t ios \
    --apiKey "$ASC_API_KEY_ID" --apiIssuer "$ASC_API_ISSUER_ID" > "$work/apple-upload.log" 2>&1 ||
    fail 'Apple upload did not report success. Check App Store Connect before any retry.'
stage 'Upload reported success; processing and internal-only status require owner verification.'
