#!/usr/bin/env bash
set -euo pipefail
[[ $# == 2 ]] || { echo 'usage: verify_release_graph.sh engine absolute-metadata-json';exit 2; }
here=$(cd "$(dirname "$0")" && pwd);engine=$(cd "$1" && pwd);out="$2"
[[ -f "$here/production-lock.json" && -f "$here/engine.Cargo.lock" ]] || { echo 'STOP reviewed lock absent';exit 2; }
cmp "$here/engine.Cargo.lock" "$engine/Cargo.lock"
python3 "$here/stage_build80.py" verify "$engine" "${HPE_SDK_STAGE_RECEIPT:?}" "${HPE_REENTRY_STAGE_RECEIPT:?}" "${HPE_BUILD75_STAGE_RECEIPT:?}" "${HPE_BUILD75_WINIT_METADATA:?}" "${HPE_BUILD76_STAGE_RECEIPT:?}" "${HPE_BUILD78_STAGE_RECEIPT:?}" "${HPE_BUILD80_STAGE_RECEIPT:?}"
python3 - "$here/production-lock.json" "$HPE_SDK_STAGE_RECEIPT" "$HPE_REENTRY_STAGE_RECEIPT" "$here/reentry-source.json" "$HPE_BUILD75_STAGE_RECEIPT" "$here/build75-source.json" <<'PY_PIN'
import sys,json,hashlib,pathlib
meta=json.load(open(sys.argv[1]))
for arg,key in [(2,'sdk_staged_sha256'),(3,'reentry_stage_receipt_sha256'),(4,'reentry_source_manifest_sha256'),(5,'build75_stage_receipt_sha256'),(6,'build75_source_manifest_sha256')]:
 assert hashlib.sha256(pathlib.Path(sys.argv[arg]).read_bytes()).hexdigest()==meta[key],key
PY_PIN
rustc -Vv | grep -Fx 'commit-hash: 58cf8f9c35b355199727627d07ae34a4e2846d67'
features='horizon-client/pe-orbital-preview,horizon-client/pe-original-code-runtime'
cargo metadata --manifest-path "$engine/Cargo.toml" --locked --format-version 1 --filter-platform aarch64-apple-ios --features "$features" > "$out"
python3 "$here/verify_selected_release_graph.py" "$out" "$engine"
python3 "$here/stage_build75.py" verify-winit "$out"
cmp "$here/engine.Cargo.lock" "$engine/Cargo.lock"
