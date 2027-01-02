#!/usr/bin/env bash
# Local IPA validation only. No upload command, credentials or retained package.
set -euo pipefail
if [[ "$#" != 0 ]]; then
    echo "Export validation does not accept arguments." >&2
    exit 1
fi
release_identity=bootstrap
# The functional release requires its own explicit, owner-only dispatch.
if [[ "${CONFIRMATION:-}" == EXPORT_FUNCTIONAL_BUILD_2_ONLY ]]; then
    [[ "${GITHUB_ACTIONS:-}" == true &&
       "${GITHUB_REPOSITORY:-}" == gustavo-veloso/ai-personal-trainer-ios &&
       "${GITHUB_REF:-}" == refs/heads/main &&
       "${GITHUB_EVENT_NAME:-}" == workflow_dispatch &&
       "${GITHUB_ACTOR:-}" == gustavo-veloso &&
       "${GITHUB_TRIGGERING_ACTOR:-}" == gustavo-veloso &&
       "${GITHUB_RUN_ATTEMPT:-}" == 1 &&
       "${EXPECTED_SHA:-}" =~ ^[0-9a-f]{40}$ &&
       "${EXPECTED_SHA:-}" == "${GITHUB_SHA:-}" ]] || exit 1
    release_identity=functional
fi
source scripts/release/verified_export.sh
stage 'No upload; the temporary package and signing inputs will be removed.'
