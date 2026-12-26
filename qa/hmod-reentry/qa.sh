#!/usr/bin/env bash
# No secrets, no checkout credentials, no network in the game namespace; never a shipping or iOS build.
set -euo pipefail
umask 077
export PYTHONDONTWRITEBYTECODE=1 GIT_TERMINAL_PROMPT=0 RUSTUP_TOOLCHAIN=1.99.1 CARGO_INCREMENTAL=0 CARGO_BUILD_JOBS=2 CARGO_PROFILE_FAST_DEBUG=0 CARGO_PROFILE_FAST_OPT_LEVEL=1 CARGO_PROFILE_FAST_CODEGEN_UNITS=24
unset GITHUB_TOKEN GH_TOKEN SSH_AUTH_SOCK CARGO_REGISTRIES_CRATES_IO_TOKEN AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
q=$(cd "$(dirname "$0")" && pwd); report="$GITHUB_WORKSPACE/qa-report"; mkdir -p "$report"; printf 'Horizon native Build71 + experimental generation ownership; not an IPA\n' > "$report/result.txt"
base_sha=9f66cb3e93d2a8d08ea01cf8a92d08deaaca5b68
[[ "$GITHUB_REPOSITORY" = MEDA898/XorizonePE-ios-rust && "$GITHUB_REF" = refs/heads/horizon-pe-02437-build59-account-default && "$GITHUB_EVENT_NAME" = push ]]
[[ "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ && "$HPE_BEFORE" = "$base_sha" && "$GITHUB_SHA" != "$HPE_BEFORE" ]]
[[ "$(git -C "$GITHUB_WORKSPACE" rev-parse HEAD^)" = "$base_sha" ]]
[[ "$(git -C "$GITHUB_WORKSPACE" rev-list --parents -n1 HEAD)" = "$GITHUB_SHA $base_sha" ]]
python3 "$q/verify.py" "$GITHUB_WORKSPACE" "$base_sha"; echo "SOURCE_PARENT_AND_EXACT_DIAGNOSTIC_PATHS_VERIFIED $base_sha" >> "$report/result.txt"
mem=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo); disk=$(df -Pk "$RUNNER_TEMP"|awk 'END{print $4}')
[[ $mem -ge $((7*1024*1024)) && $disk -ge $((12*1024*1024)) ]] || { echo "INSUFFICIENT_RUNNER_RESOURCES" >> "$report/result.txt";exit 2; }
work=$(mktemp -d "$RUNNER_TEMP/horizon-test.XXXXXXXX"); base="$work/release"; export CARGO_TARGET_DIR="$work/target"
export CARGO_HOME="$work/cargo-home";mkdir "$CARGO_HOME"
end(){ r=$?;set +e;printf 'EXIT=%s ; on-device iPhone NOT verified\n' "$r">>"$report/result.txt";if [[ -f "$work/native.log" ]];then grep -E '^((B9_(REAL_WORLD|GENUINE_FIRST_POST|ACTUAL_APP_DROPPED|COMPLETE|LAUNCH)|B11_(CREATE_FRESH_WORLD|REAL_CATALOG_REMOVED)|B14_(VERIFIED_CATALOG|CATALOG_REFUSED)|HPE_PROOF_SIGNED_INSTALL_OK|HPE_PROOF_GAME_REFUSED|PUBLIC_FIXTURE_CHANGED|RESOURCE_FAILED)\b)' "$work/native.log"|head -180>>"$report/result.txt";fi;};trap end EXIT
# Guard is applied even to compilation. Portable under Ubuntu; kill only the child's process group.
guard(){ python3 "$q/guard.py" "$@"; }
# Cheap structural/pin review first; no cryptographic authority is claimed
# until the actual native verifier authenticates a fresh capture at entry.
python3 "$q/fetch.py" early "$work/catalog-preflight" || { echo 'PUBLIC_CURRENT_CATALOG_REFUSED_BEFORE_BUILD' >> "$report/result.txt";exit 4; }
# Metadata -> literal source allowlist -> partial checkout -> Git blob hashes.
python3 "$q/sources.py" checkout "$base" host "$work/host-files.json"
python3 "$q/sources.py" checkout "$base/engine" engine "$work/engine-files.json"
python3 "$q/sources.py" checkout "$base/orbital-engine" orbital "$work/orbital-files.json"
python3 "$q/sources.py" checkout "$base/hpe-sdk" sdk "$work/sdk-files.json"
python3 "$q/sources.py" checkout "$work/signer" signer "$work/signer-files.json"
python3 "$q/sources.py" vendor "$work/signer" "$work/signer-files.json" "$CARGO_HOME"
export HPE_QA_SOURCES="$q/sources.py" HPE_QA_SDK_MANIFEST="$work/sdk-files.json"
# Pure source stages from immutable release, never shell the complete iOS job or weaken the ancestry checks.
python3 "$q/assemble.py" host "$base"
sudo -n apt-get -qq update
sudo -n apt-get -qq install --no-install-recommends build-essential pkg-config libasound2-dev libudev-dev libxkbcommon-dev libx11-dev libxi-dev libxrandr-dev libwayland-dev mesa-utils libgl1-mesa-dri xvfb xauth xdotool iproute2 util-linux cmake clang libssl-dev >/dev/null
rustup toolchain install 1.99.1 --profile minimal --component rust-src --target wasm32-unknown-unknown
rustc -Vv|grep -Fx 'commit-hash: 58cf8f9c35b355199727627d07ae34a4e2846d67'
export HPE_SDK_STAGE_RECEIPT="$work/sdk-receipt.json";mkdir "$work/std"
(cd "$base"; python3 scripts/original-runtime/stage_sdk.py --bundle-only; python3 "$q/sources.py" std-script scripts/original-runtime/build_sdk_std.sh scripts/original-runtime/hpe-qa-std.sh; guard bash scripts/original-runtime/hpe-qa-std.sh "$base/hpe-sdk" "$work/std/horizon-wasm-std.wasm";python3 scripts/original-runtime/stage_sdk.py "$base/hpe-sdk" "$HPE_SDK_STAGE_RECEIPT")
[[ "$(sha256sum "$work/std/horizon-wasm-std.wasm"|cut -d' ' -f1)" = 3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc ]]
python3 "$q/assemble.py" native "$base" > "$work/assembly.log" || { echo 'NATIVE_SOURCE_ASSEMBLY_STOPPED' >> "$report/stages.txt"; tail -12 "$work/assembly.log"; exit 1; }
grep -Fx BUILD71_56_FILES_AND_ALL_NATIVE_SIMULATION_LAYERS_VERIFIED "$work/assembly.log" > "$report/stages.txt"
python3 "$q/apply-fresh.py" "$base/engine" | tee -a "$report/stages.txt"
# The only Git dependency in the reviewed lock is the now content-verified directory-source.
python3 - "$base/engine/Cargo.lock" <<'PY_LOCK'
import sys,tomllib
from pathlib import Path
git=[(p['name'],p['source']) for p in tomllib.loads(Path(sys.argv[1]).read_text())['package'] if p.get('source','').startswith('git+')]
assert git==[('horizon-release-sign','git+https://github.com/horizon-rust/horizon.git?rev=aa3b2806e9b0b857774d1360fae760c90649a315#aa3b2806e9b0b857774d1360fae760c90649a315')],git
PY_LOCK
# Git transfer is unnecessary for Cargo: fail closed if a fallback checkout is attempted.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.https.allow GIT_CONFIG_VALUE_0=never CARGO_NET_GIT_FETCH_WITH_CLI=true
guard cargo build --locked --manifest-path "$base/engine/Cargo.toml" --features pe-original-proof --bin horizon-client -p horizon-client --profile fast
bin="$CARGO_TARGET_DIR/fast/horizon-client";[[ -x "$bin" ]];cp "$work/std/horizon-wasm-std.wasm" "$CARGO_TARGET_DIR/fast/"
printf 'NATIVE_GAME_LINKED %s\n' "$(sha256sum "$bin" |cut -d' ' -f1)">>"$report/stages.txt"
# Never download full resource archive, even for retries. Each contiguous range is only eligible nonaudio members.
mkdir "$work/resources";cp "$q/non-audio/"*.py "$work/resources/";python3 "$work/resources/inspect_remote_zip.py";python3 "$work/resources/fetch_non_audio.py"
doc="$work/Documents";mkdir "$doc";mv "$work/resources/private-resources" "$doc/java-resources-26.3";printf 'graphicsApi:opengl\n' > "$doc/horizon-graphics.txt"
# Obtain fresh live signed envelopes immediately before Game, compare early
# observation monotonically and verify them with the actual production code.
python3 "$q/fetch.py" entry "$work/catalog-preflight" "$work/signed-captures" || { echo 'PUBLIC_CURRENT_CATALOG_REFUSED_BEFORE_PLAY' >> "$report/result.txt";exit 4; }
# The namespace admits loopback only, including local integrated-server connections. No guest or game process runs as root.
mkdir "$work/home" "$work/xdg";chmod 700 "$work/xdg"; printf 'SEALED\n' > "$work/closed";uid=$(id -u);gid=$(id -g)
sudo -n unshare --net -- sh -euc 'ip link set lo up; test "$(ip -o link show | wc -l)" -eq 1; test -z "$(ip route show default)"; exec setpriv --reuid "$1" --regid "$2" --clear-groups --no-new-privs env -i HOME="$3/home" PATH=/usr/bin:/bin LANG=C.UTF-8 LC_ALL=C.UTF-8 XDG_RUNTIME_DIR="$3/xdg" XDG_CACHE_HOME="$3/home/cache" XDG_DATA_HOME="$3/home/data" XDG_CONFIG_HOME="$3/home/config" HPE_SIGNED_REPLAY_ROOT="$3/signed-captures" HPE_PROOF_SEAL_FILE="$3/closed" HPE_JADE_VERSION=0.1.4 HPE_WAILA_VERSION=0.1.1 LIBGL_ALWAYS_SOFTWARE=1 WGPU_BACKEND=gl LP_NUM_THREADS=1 timeout --kill-after=8s 18m xvfb-run -a -s "-screen 0 1280x720x24 -nolisten tcp" sh -ec '\''cd "$1";exec "$2" --hpe-production-proof'\'' sh "$3/Documents" "$4"' sh "$uid" "$gid" "$work" "$bin" > "$work/native.log" 2>&1
python3 "$q/report.py" "$work/native.log" "$report/verification.json"
