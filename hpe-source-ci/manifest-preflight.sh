#!/usr/bin/env bash
# One-record metadata diagnostic: no source clone, Rust, game, SDK build, full
# nonaudio resource fetch, installed mod or IPA. Logs only fixed markers.
set -euo pipefail
umask 077
[[ "${GITHUB_REPOSITORY:-}" == MEDA898/XorizonePE-ios-rust &&
   "${GITHUB_REF:-}" == refs/heads/hpe-source-verification-02438 &&
   "${RUNNER_OS:-}" == Linux && -n "${RUNNER_TEMP:-}" ]] || { echo "Metadata-only job scope refused"; exit 2; }
source="$(cd "$(dirname "$0")" && pwd)"
root="$(mktemp -d "$RUNNER_TEMP/hpe-manifest-meta.XXXXXX")"
trap 'rm -rf -- "$root"' EXIT
export PYTHONOPTIMIZE=0 PYTHONDONTWRITEBYTECODE=1
unset GITHUB_TOKEN GH_TOKEN SSH_AUTH_SOCK AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
mkdir "$root/tools" "$root/logs"
cp "$source"/tools/{exact_fetch,resource_pin,inspect_remote_zip,fetch_non_audio,inspect_manifest_preflight,report}.py "$root/tools/"
stage(){ local name="$1" code=0;shift; "$@" >"$root/logs/$name.log" 2>&1 || code=$?; python3 "$root/tools/report.py" "$name" "$root/logs/$name.log" "$code"; return "$code"; }
stage resource-directory python3 "$root/tools/inspect_remote_zip.py" || { echo "Manifest metadata directory validation refused"; exit 1; }
code=0
stage resource-manifest python3 "$root/tools/inspect_manifest_preflight.py" || code=$?
echo "METADATA_ONLY: no 16-range payload, Game, SDK build, JEI or IPA."
exit "$code"

