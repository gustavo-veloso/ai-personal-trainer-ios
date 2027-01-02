#!/usr/bin/env bash
# B04 signing validation only. Never export or upload.
set -euo pipefail
if [[ "$#" != 0 ]]; then
    echo "Signing validation does not accept arguments." >&2
    exit 1
fi
release_identity=bootstrap
source scripts/release/signed_archive.sh
stage 'No export, publication or retained artifact.'
