#!/usr/bin/env bash
# Exact official registry/index and reviewed package only, no SDK, source clone,
# resource ZIP, Game build, IPA, artifacts or external server.
set -euo pipefail
umask 077
[[ "${GITHUB_REPOSITORY:-}" == MEDA898/XorizonePE-ios-rust &&
   "${GITHUB_REF:-}" == refs/heads/hpe-source-verification-02438 &&
   "${RUNNER_OS:-}" == Linux && -n "${RUNNER_TEMP:-}" ]] || { echo "Registry-only job scope refused"; exit 2; }
source="$(cd "$(dirname "$0")" && pwd)"
root="$(mktemp -d "$RUNNER_TEMP/hpe-registry-meta.XXXXXX")"
trap 'rm -rf -- "$root"' EXIT
export PYTHONOPTIMIZE=0 PYTHONDONTWRITEBYTECODE=1
unset GITHUB_TOKEN GH_TOKEN SSH_AUTH_SOCK AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
mkdir "$root/tools" "$root/world-lab" "$root/logs"
cp "$source"/tools/{exact_fetch,resource_pin,official_registry_fetch,fetch_jei,report}.py "$root/tools/"
code=0
python3 "$root/tools/fetch_jei.py" >"$root/logs/published-jei-pin.log" 2>&1 || code=$?
python3 "$root/tools/report.py" published-jei-pin "$root/logs/published-jei-pin.log" "$code"
echo "REGISTRY_ONLY: no Rust/SDK/Game build, resource ZIP, artifacts, JEI execution or IPA."
exit "$code"

