#!/usr/bin/env bash
# Local IPA validation only. No upload command, credentials or retained package.
set -euo pipefail
if [[ "$#" != 0 ]]; then
    echo "Export validation does not accept arguments." >&2
    exit 1
fi
source scripts/release/verified_export.sh
stage 'No upload; the temporary package and signing inputs will be removed.'
