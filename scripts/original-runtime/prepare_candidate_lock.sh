#!/usr/bin/env bash
# Explicit source-only dependency resolution in a DISPOSABLE assembled old
# Game tree. This never approves/installs a release lock or compiles an IPA.
set -euo pipefail
[[ $# == 2 ]] || { echo 'usage: prepare_candidate_lock.sh /disposable/engine /fresh/candidate-dir';exit 2; }
here=$(cd "$(dirname "$0")" && pwd);engine=$(cd "$1" && pwd);out="$2"
[[ ! -e "$out" && "$out" == /* ]] || { echo 'STOP candidate dir must be new';exit 2; }
mkdir "$out";export RUSTUP_TOOLCHAIN=1.99.1 CARGO_BUILD_JOBS=2 CARGO_INCREMENTAL=0
rustc -Vv | grep -Fx 'commit-hash: 58cf8f9c35b355199727627d07ae34a4e2846d67'
python3 "$here/stage_sdk.py" --verify-staged "$engine/../hpe-sdk" "${HPE_SDK_STAGE_RECEIPT:?}"
[[ -f "$engine/Cargo.lock" ]];cp "$engine/Cargo.lock" "$out/engine.before.Cargo.lock"
# All actual host manifests must already be staged. Use existing seed lock,
# not blind generate-lockfile/update of the entire project. This is the ONLY
# unlocked metadata resolution, performed deliberately in candidate mode.
features='horizon-client/pe-orbital-preview,horizon-client/pe-original-code-runtime'
cargo metadata --manifest-path "$engine/Cargo.toml" --format-version 1 --filter-platform aarch64-apple-ios --features "$features" > "$out/resolution.json"
cp "$engine/Cargo.lock" "$out/engine.candidate.Cargo.lock"
cargo metadata --manifest-path "$engine/Cargo.toml" --locked --format-version 1 --filter-platform aarch64-apple-ios --features "$features" > "$out/locked-metadata.json"
args=();if [[ -f "$here/registry-deltas.json" ]];then args=(--delta "$here/registry-deltas.json");fi
python3 "$here/check_graph.py" "$out/locked-metadata.json" "$engine" "$engine/../hpe-sdk" "$engine/../orbital-engine" "$out/engine.candidate.Cargo.lock" "${args[@]}"
cmp "$engine/Cargo.lock" "$out/engine.candidate.Cargo.lock"
shasum -a 256 "$out/engine.candidate.Cargo.lock" "$here/production-source.json" "$here/pins.json" "$HPE_SDK_STAGE_RECEIPT"
echo 'CANDIDATE ONLY: inspect lock diff and actual graph; do not approve/publish automatically.'
