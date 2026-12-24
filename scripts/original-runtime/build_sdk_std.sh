#!/usr/bin/env bash
# Future source-only standard member build. Never build/download a guest HMOD.
set -euo pipefail
[[ $# == 2 ]] || { echo 'usage: build_sdk_std.sh /pristine/hpe-sdk /absolute/output/horizon-wasm-std.wasm';exit 2; }
here=$(cd "$(dirname "$0")" && pwd);sdk=$(cd "$1" && pwd);out="$2"
[[ "$out" == /*/horizon-wasm-std.wasm && ! -e "$out" ]] || { echo 'STOP output must be fresh exact SDK member path';exit 2; }
python3 "$here/stage_sdk.py" --verify-pristine "$sdk"
export RUSTUP_TOOLCHAIN=1.99.1 CARGO_BUILD_JOBS=2 CARGO_INCREMENTAL=0
rustc -Vv | grep -Fx 'commit-hash: 58cf8f9c35b355199727627d07ae34a4e2846d67'
rustup component list --installed | grep -E '^rust-src($|-)'
rustup target list --installed | grep -Fx wasm32-unknown-unknown
W=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hpe-sdk-std.XXXXXX");mkdir "$W/source" "$W/lab"
# Exact pristine source, no alternate runtime source, no music/downloads.
git -C "$sdk" archive --format=tar 7ec3f5b46c2cd06bff377e8080bffef3e7edff19 | tar -xf - -C "$W/source"
(cd "$W/source" && CARGO_TARGET_DIR="$W/target" cargo build --locked -p cargo-horizon-mod)
(cd "$W/lab" && "$W/target/debug/cargo-horizon-mod" horizon-mod wasm-std "$W/horizon-wasm-std.wasm")
python3 - "$W/horizon-wasm-std.wasm" "$out" <<'PY'
import sys,hashlib,pathlib,shutil
src,out=map(pathlib.Path,sys.argv[1:]);data=src.read_bytes();assert len(data)==652958 and hashlib.sha256(data).hexdigest()=="3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc" and data[:8]==b"\0asm\1\0\0\0"
assert out.parent.is_dir() and not out.exists()
with out.open('xb') as f:f.write(data)
print('Official standard member pin verified (652958 bytes; no HMOD)')
PY
# Mandatory actual native generator ABI admission gate before preparing any
# iOS candidate. The std member above was built from unmodified upstream.
bash "$here/verify_sdk_wire_layout.sh" "$W/source" "$W/target"
# Only temporary reproducible own work; never delete active SDK, engine or lock.
rm -rf -- "$W"
