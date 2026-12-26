#!/usr/bin/env bash
# No secrets, no checkout credentials, no network in the game namespace; never a shipping or iOS build.
set -euo pipefail
umask 077
export PYTHONDONTWRITEBYTECODE=1 GIT_TERMINAL_PROMPT=0 RUSTUP_TOOLCHAIN=1.99.1 CARGO_INCREMENTAL=0 CARGO_BUILD_JOBS=2 CARGO_PROFILE_FAST_DEBUG=0 CARGO_PROFILE_FAST_OPT_LEVEL=1 CARGO_PROFILE_FAST_CODEGEN_UNITS=24
unset GITHUB_TOKEN GH_TOKEN SSH_AUTH_SOCK CARGO_REGISTRIES_CRATES_IO_TOKEN AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
q=$(cd "$(dirname "$0")" && pwd); report="$GITHUB_WORKSPACE/qa-report"; mkdir -p "$report"; printf 'Horizon native Build71 + experimental generation ownership; not an IPA\n' > "$report/result.txt"
base_sha=49af54e1509336fb5d1b164261fa2b548943307c
[[ "$GITHUB_REPOSITORY" = MEDA898/XorizonePE-ios-rust && "$GITHUB_REF" = refs/heads/horizon-pe-02437-build59-account-default && "$GITHUB_EVENT_NAME" = push ]]
[[ "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ && "$HPE_BEFORE" = "$base_sha" && "$GITHUB_SHA" != "$HPE_BEFORE" ]]
[[ "$(git -C "$GITHUB_WORKSPACE" rev-parse HEAD^)" = "$base_sha" ]]
[[ "$(git -C "$GITHUB_WORKSPACE" rev-list --parents -n1 HEAD)" = "$GITHUB_SHA $base_sha" ]]
python3 "$q/verify.py" "$GITHUB_WORKSPACE" "$base_sha"; echo "SOURCE_PARENT_AND_EXACT_DIAGNOSTIC_PATHS_VERIFIED $base_sha" >> "$report/result.txt"
mem=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo); disk=$(df -Pk "$RUNNER_TEMP"|awk 'END{print $4}')
[[ $mem -ge $((7*1024*1024)) && $disk -ge $((12*1024*1024)) ]] || { echo "INSUFFICIENT_RUNNER_RESOURCES" >> "$report/result.txt";exit 2; }
work=$(mktemp -d "$RUNNER_TEMP/horizon-test.XXXXXXXX"); base="$work/release"; export CARGO_TARGET_DIR="$work/target"
export CARGO_HOME="$work/cargo-home";mkdir "$CARGO_HOME"
end(){ r=$?;set +e;printf 'EXIT=%s ; on-device iPhone NOT verified\n' "$r">>"$report/result.txt";if [[ -f "$work/native.log" ]];then grep -E '^((B9_(REAL_WORLD|GENUINE_FIRST_POST|ACTUAL_APP_DROPPED|COMPLETE|LAUNCH)|B11_(CREATE_FRESH_WORLD|REAL_CATALOG_REMOVED)|HPE_PROOF_SIGNED_INSTALL_OK|HPE_PROOF_GAME_REFUSED|PUBLIC_FIXTURE_CHANGED|RESOURCE_FAILED)\b)' "$work/native.log"|head -180>>"$report/result.txt";fi;};trap end EXIT
# Guard is applied even to compilation. Portable under Ubuntu; kill only the child's process group.
guard(){ python3 "$q/guard.py" "$@"; }
git_sources(){
 local url="$1" rev="$2" tree="$3" kind="$4"
 git init -q "$tree"; git -C "$tree" remote add origin "https://github.com/$url.git"
 git -C "$tree" config remote.origin.promisor true
 git -C "$tree" config remote.origin.partialclonefilter blob:none
 git -C "$tree" fetch -q --no-tags --filter=blob:none --depth=1 origin "$rev"
 [[ "$(git -C "$tree" rev-parse FETCH_HEAD)" = "$rev" ]]
 if [[ "$kind" = host ]];then
   # Only source files/directories used by the historic production source assembly.
   git -C "$tree" sparse-checkout init --no-cone
   printf '%s\n' '/scripts/**' '/patches/**' '/ios/**' '/tests/**' '/supabase/**' '/experiments/**' '/src/**' '/docs/**' '/.github/workflows/horizon-pe-rc40.yml' '!*.ogg' '!*.oga' '!*.mp3' '!*.wav' '!*.mid' '!*.midi' '!*.mp4' '!*.webm' '!*.ipa' '!*.hmod' '!*.zip' | git -C "$tree" sparse-checkout set --no-cone --stdin
 elif [[ "$kind" = orbital ]];then
   # Only source and generated shaders needed by legacy native assembler. No remote Orbital guest or release package.
   git -C "$tree" sparse-checkout init --no-cone
   printf '%s\n' '/Cargo.*' '/crates/**' '!*.ogg' '!*.oga' '!*.mp3' '!*.wav' '!*.mid' '!*.midi' '!*.mp4' '!*.webm' '!*.hmod' '!*.ipa' | git -C "$tree" sparse-checkout set --no-cone --stdin
 else
   git -C "$tree" ls-tree -rz --name-only FETCH_HEAD|python3 -c 'import sys,pathlib; rows=sys.stdin.buffer.read().decode().split("\0"); assert not any(pathlib.PurePosixPath(n).suffix.lower() in {".ogg",".oga",".mp3",".wav",".mid",".midi",".m4a",".opus",".flac",".aac",".aiff",".mp4",".webm",".mov"} for n in rows),"upstream media audit requires review"'
 fi
 git -C "$tree" checkout -q --detach FETCH_HEAD
}
git_sources MEDA898/XorizonePE-ios-rust "$base_sha" "$base" host
git_sources meehandaniel4/horizon-iOS 69462f01ee04c2d1040eb553fdbfc70217f71ff3 "$base/engine" engine
git_sources Stink-O/horizon 89b6c6720bf7cfa7eea402fa401ebb297a299f5e "$base/orbital-engine" orbital
git_sources horizon-rust/horizon 7ec3f5b46c2cd06bff377e8080bffef3e7edff19 "$base/hpe-sdk" sdk
# Pure source stages from immutable release, never shell the complete iOS job or weaken the ancestry checks.
python3 "$q/assemble.py" host "$base"
sudo -n apt-get -qq update
sudo -n apt-get -qq install --no-install-recommends build-essential pkg-config libasound2-dev libudev-dev libxkbcommon-dev libx11-dev libxi-dev libxrandr-dev libwayland-dev mesa-utils libgl1-mesa-dri xvfb xauth xdotool iproute2 util-linux cmake clang libssl-dev >/dev/null
rustup toolchain install 1.99.1 --profile minimal --component rust-src --target wasm32-unknown-unknown
rustc -Vv|grep -Fx 'commit-hash: 58cf8f9c35b355199727627d07ae34a4e2846d67'
export HPE_SDK_STAGE_RECEIPT="$work/sdk-receipt.json";mkdir "$work/std"
(cd "$base"; python3 scripts/original-runtime/stage_sdk.py --bundle-only; guard bash scripts/original-runtime/build_sdk_std.sh "$base/hpe-sdk" "$work/std/horizon-wasm-std.wasm";python3 scripts/original-runtime/stage_sdk.py "$base/hpe-sdk" "$HPE_SDK_STAGE_RECEIPT")
[[ "$(sha256sum "$work/std/horizon-wasm-std.wasm"|cut -d' ' -f1)" = 3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc ]]
python3 "$q/assemble.py" native "$base" > "$work/assembly.log" || { echo 'NATIVE_SOURCE_ASSEMBLY_STOPPED' >> "$report/stages.txt"; tail -12 "$work/assembly.log"; exit 1; }
grep -Fx BUILD71_56_FILES_AND_ALL_NATIVE_SIMULATION_LAYERS_VERIFIED "$work/assembly.log" > "$report/stages.txt"
guard cargo build --locked --manifest-path "$base/engine/Cargo.toml" --features pe-original-proof --bin horizon-client -p horizon-client --profile fast
bin="$CARGO_TARGET_DIR/fast/horizon-client";[[ -x "$bin" ]];cp "$work/std/horizon-wasm-std.wasm" "$CARGO_TARGET_DIR/fast/"
printf 'NATIVE_GAME_LINKED %s\n' "$(sha256sum "$bin" |cut -d' ' -f1)">>"$report/stages.txt"
# Never download full resource archive, even for retries. Each contiguous range is only eligible nonaudio members.
mkdir "$work/resources";cp "$q/non-audio/"*.py "$work/resources/";python3 "$work/resources/inspect_remote_zip.py";python3 "$work/resources/fetch_non_audio.py"
doc="$work/Documents";mkdir "$doc";mv "$work/resources/private-resources" "$doc/java-resources-26.3";printf 'graphicsApi:opengl\n' > "$doc/horizon-graphics.txt"
python3 "$q/fetch.py" "$work/signed-captures"
# The namespace admits loopback only, including local integrated-server connections. No guest or game process runs as root.
mkdir "$work/home" "$work/xdg";chmod 700 "$work/xdg"; printf 'SEALED\n' > "$work/closed";uid=$(id -u);gid=$(id -g)
sudo -n unshare --net -- sh -euc 'ip link set lo up; test "$(ip -o link show | wc -l)" -eq 1; test -z "$(ip route show default)"; exec setpriv --reuid "$1" --regid "$2" --clear-groups --no-new-privs env -i HOME="$3/home" PATH=/usr/bin:/bin LANG=C.UTF-8 LC_ALL=C.UTF-8 XDG_RUNTIME_DIR="$3/xdg" XDG_CACHE_HOME="$3/home/cache" XDG_DATA_HOME="$3/home/data" XDG_CONFIG_HOME="$3/home/config" HPE_SIGNED_REPLAY_ROOT="$3/signed-captures" HPE_PROOF_SEAL_FILE="$3/closed" HPE_JADE_VERSION=0.1.4 HPE_WAILA_VERSION=0.1.1 LIBGL_ALWAYS_SOFTWARE=1 WGPU_BACKEND=gl LP_NUM_THREADS=1 timeout --kill-after=8s 18m xvfb-run -a -s "-screen 0 1280x720x24 -nolisten tcp" sh -ec '\''cd "$1";exec "$2" --hpe-production-proof'\'' sh "$3/Documents" "$4"' sh "$uid" "$gid" "$work" "$bin" > "$work/native.log" 2>&1
python3 "$q/report.py" "$work/native.log" "$report/verification.json"
