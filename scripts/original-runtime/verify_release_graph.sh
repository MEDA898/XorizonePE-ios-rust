#!/usr/bin/env bash
set -euo pipefail
[[ $# == 2 ]] || { echo 'usage: verify_release_graph.sh engine absolute-metadata-json';exit 2; }
here=$(cd "$(dirname "$0")" && pwd);engine=$(cd "$1" && pwd);out="$2"
[[ -f "$here/production-lock.json" && -f "$here/engine.Cargo.lock" ]] || { echo 'STOP reviewed lock absent';exit 2; }
cmp "$here/engine.Cargo.lock" "$engine/Cargo.lock"
python3 "$here/stage_sdk.py" --verify-staged "$engine/../hpe-sdk" "${HPE_SDK_STAGE_RECEIPT:?}"
python3 - "$here/production-lock.json" "$HPE_SDK_STAGE_RECEIPT" <<'PY_PIN'
import sys,json,hashlib,pathlib
meta=json.load(open(sys.argv[1]));assert hashlib.sha256(pathlib.Path(sys.argv[2]).read_bytes()).hexdigest()==meta['sdk_staged_sha256']
PY_PIN
rustc -Vv | grep -Fx 'commit-hash: 58cf8f9c35b355199727627d07ae34a4e2846d67'
features='horizon-client/pe-orbital-preview,horizon-client/pe-original-code-runtime'
cargo metadata --manifest-path "$engine/Cargo.toml" --locked --format-version 1 --filter-platform aarch64-apple-ios --features "$features" > "$out"
python3 "$here/verify_selected_release_graph.py" "$out" "$engine"
cmp "$here/engine.Cargo.lock" "$engine/Cargo.lock"
