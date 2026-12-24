#!/usr/bin/env bash
# PRIVATE EPHEMERAL LAB ONLY. Not an IPA build, not a release workflow.
set -euo pipefail
umask 077
[[ "${GITHUB_REPOSITORY:-}" == MEDA898/XorizonePE-ios-rust &&
   "${GITHUB_REF:-}" == refs/heads/hpe-source-verification-02438 &&
   "${RUNNER_OS:-}" == Linux && -n "${RUNNER_TEMP:-}" ]] || { echo "Source-only job scope refused"; exit 2; }
bundle="$(cd "$(dirname "$0")" && pwd)"
root="$(mktemp -d "$RUNNER_TEMP/hpe-source-lab.XXXXXX")"
trap 'rm -rf -- "$root"' EXIT
export GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_LFS_SKIP_SMUDGE=1
unset GITHUB_TOKEN GH_TOKEN SSH_AUTH_SOCK CARGO_REGISTRIES_CRATES_IO_TOKEN AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
export PYTHONOPTIMIZE=0 CARGO_BUILD_JOBS=2 CARGO_PROFILE_DEV_DEBUG=0 CARGO_INCREMENTAL=0
export CARGO_HOME="$root/cargo-home" CARGO_TARGET_DIR="$root/target" RUSTUP_TOOLCHAIN=1.99.1
export CARGO_TERM_COLOR=never
# Capture details locally; only allowlisted status/evidence goes to public logs.
mkdir "$root/logs" "$root/home" "$CARGO_HOME"
cp -R "$bundle"/{bridge-lab,recipe-lab,world-lab,guest-template,host-patches,tools,host-layer-order.txt} "$root/"
logrun(){ local name="$1" code=0; shift; ( "$@" ) >"$root/logs/$name.log" 2>&1 || code=$?; python3 "$root/tools/report.py" "$name" "$root/logs/$name.log" "$code"; return "$code"; }
stage(){ logrun "$@" || { echo "STOP: stage $1 failed; no IPA or release"; exit 1; }; }
disk(){ local bytes; bytes="$(df -B1 --output=avail "$root" | tail -1 | tr -d ' ')"; [[ "$bytes" =~ ^[0-9]+$ && "$bytes" -ge "$1" ]] || { echo "STOP: insufficient temporary runner disk"; exit 1; }; }
disk 10737418240
# Official Ubuntu packages only, no arbitrary environment setup scripts.
stage renderer-dependencies sudo -n apt-get update -qq
stage renderer-install sudo -n apt-get install -y --no-install-recommends xvfb xauth x11-utils libgl1-mesa-dri libegl1 libgles2 mesa-utils libx11-dev libxkbcommon-dev libwayland-dev pkg-config
stage rust-toolchain rustup toolchain install 1.99.1 --profile minimal --component rust-src --target wasm32-unknown-unknown
if [[ "$(rustc -Vv | sed -n 's/^commit-hash: //p')" != 58cf8f9c35b355199727627d07ae34a4e2846d67 ]]; then echo "STOP: exact compiler pin absent"; exit 1; fi
# Exact filtered clone to avoid music/audio and opaque packaged payloads.
# If server ignores blob filtering, fail before checkout.
clone_source(){ local owner="$1" rev="$2" dest="$3"
  mkdir -p "$dest" || return; git -C "$dest" init -q || return
  git -C "$dest" remote add origin "https://github.com/$owner.git" || return
  git -C "$dest" config remote.origin.promisor true || return
  git -C "$dest" config remote.origin.partialclonefilter blob:none || return
  git -C "$dest" config filter.lfs.smudge '' || return
  git -C "$dest" config filter.lfs.required false || return
  git -C "$dest" sparse-checkout init --no-cone || return
  git -C "$dest" -c protocol.file.allow=never fetch --depth=1 --filter=blob:none --no-tags origin "$rev" >"$root/logs/git-filter.log" 2>&1 || return
  if grep -qiE 'filtering not recognized|ignoring.*filter' "$root/logs/git-filter.log"; then return 3; fi
  python3 "$root/tools/sparse-source.py" "$dest" "$rev" || return
  git -C "$dest" -c protocol.file.allow=never checkout --detach "$rev" -q || return
  test "$(git -C "$dest" rev-parse HEAD)" = "$rev" || return
  # These must not have been materialized in a sparse worktree.
  if find "$dest" -path "$dest/.git" -prune -o -type f \( -iname '*.ogg' -o -iname '*.wav' -o -iname '*.mp3' -o -iname '*.flac' -o -iname '*.aac' -o -iname '*.m4a' -o -iname '*.midi' -o -iname '*.mid' -o -iname '*.opus' -o -iname '*.aiff' -o -iname '*.jar' -o -iname '*.zip' -o -iname '*.hmod' -o -iname '*.ipa' \) -print -quit | grep -q .; then return 4; fi
}
stage pinned-host clone_source MEDA898/XorizonePE-ios-rust f323d53dc855dab020ca5958169bba28a7afb246 "$root/host"
stage pinned-engine clone_source meehandaniel4/horizon-iOS 69462f01ee04c2d1040eb553fdbfc70217f71ff3 "$root/old/engine"
stage pinned-sdk clone_source horizon-rust/horizon 7ec3f5b46c2cd06bff377e8080bffef3e7edff19 "$root/upstream/sdk"
# This modifies only the isolated source tree, never the existing IPA branch.
integrate_source(){
  cp "$root/host-patches/"*.patch "$root/host/patches/" || return
  cd "$root/host" || return
  while read -r sha path; do printf '%s  %s\n' "$sha" "$path" | sha256sum --quiet -c - || return; git apply --check "$path" || return; git apply "$path" || return; done < "$root/host-layer-order.txt"
  export HORIZON_SIGNED_REGISTRY=1
  python3 scripts/integrate.py "$root/old/engine" || return
  python3 scripts/test-server-pack-modal.py "$root/old/engine" || return
  python3 scripts/test-soft-keyboard.py --integrated-engine "$root/old/engine" || return
  # Provenance patches are production release layers, not part of the former
  # ordinary headless lab baseline. Check them separately only.
  for patch in patches/horizon-11944-ios-provenance.patch patches/horizon-12043-ios-provenance.patch; do git -C "$root/old/engine" apply --check "$root/host/$patch" || return; done
}
stage host-and-engine-source-integration integrate_source
stage old-engine-lab-patches bash "$root/tools/apply-lab-patches.sh" "$root" "$root/old/engine"
sdk_patches(){ for patch in lib.rs.patch runtime.rs.patch; do git -C "$root/upstream/sdk" apply --check "$root/bridge-lab/patches/$patch" || return; git -C "$root/upstream/sdk" apply "$root/bridge-lab/patches/$patch" || return; done; }
stage sdk-lab-patches sdk_patches
stage exact-release-verifier python3 "$root/tools/fetch_release_sign.py"
# Require the exact reviewed published JEI before any costly SDK/Game build.
# No fallback author URL, replacement module, or silent skip.
stage published-jei-pin python3 "$root/tools/fetch_jei.py"
stage resource-directory python3 "$root/tools/inspect_remote_zip.py"
stage resource-selected-ranges python3 "$root/tools/fetch_non_audio.py"
# Use official no-JIT SDK build tool and standard member. No iOS target.
sdk_tool(){ cd "$root/upstream/sdk" || return; cargo build --locked -p cargo-horizon-mod; }
stage sdk-tool sdk_tool
sdk_std(){ cd "$root/upstream/sdk" || return; "$root/target/debug/cargo-horizon-mod" wasm-std "$root/upstream/horizon-wasm-std.wasm"; }
stage sdk-std sdk_std
check_sha(){ printf '%s  %s\n' "$1" "$2" | sha256sum --quiet -c -; }
check_sha 3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc "$root/upstream/horizon-wasm-std.wasm" || { echo "STOP: SDK standard member differs"; exit 1; }
# Official package reader/verifier confirms the pinned published package;
# actual SDK index::check_file also checks the live registry at screen entry.
stage published-jei-sdk-check "$root/target/debug/cargo-horizon-mod" check "$root/world-lab/jei.hmod" --kind mod --json
fixture_dir="$root/upstream/sdk/tests/hpe-registry-probe"
mkdir -p "$fixture_dir/src"
make_fixture(){
  local mode="$1" source
  case "$mode" in
    large) source=recipe-world-fixture-large-baseline.rs;;
    small) source=recipe-world-fixture-small.rs;;
    screen) source=screen-fixture.rs;;
    *) return 2;;
  esac
  python3 "$root/tools/fixture_receipt.py" input "$root" "$mode" || return
  local which
  for which in first final; do
    # Fresh package generation from the same exact own source/template/locks;
    # preserve the expensive compiler target cache for the independent warm
    # repack. Remove only outputs of this private fixture.
    cp "$root/world-lab/$source" "$fixture_dir/src/lib.rs" || return
    cp "$root/guest-template/"{Cargo.toml,horizon-mod.toml} "$fixture_dir/" || return
    cp "$root/guest-template/guest-lock/Cargo.lock" "$fixture_dir/Cargo.lock" || return
    rm -f -- "$fixture_dir/mod.wasm" "$fixture_dir/target/horizon-mod/hpe_registry_probe.hmod" || return
    cd "$fixture_dir" || return
    "$root/target/debug/cargo-horizon-mod" build --wasm || { echo "FIXTURE_FAILED mode=$mode phase=build code=OFFICIAL_BUILDER"; return 3; }
    cmp "$fixture_dir/target/horizon-mod/group/Cargo.lock" "$root/guest-template/guest-lock/group-Cargo.lock" || { echo "FIXTURE_FAILED mode=$mode phase=build code=GROUP_LOCK"; return 3; }
    "$root/target/debug/cargo-horizon-mod" check "$fixture_dir/target/horizon-mod/hpe_registry_probe.hmod" --kind mod --json || { echo "FIXTURE_FAILED mode=$mode phase=build code=OFFICIAL_PACKAGE_CHECK"; return 3; }
    python3 "$root/tools/fixture_receipt.py" build "$root" "$mode" "$which" || return
  done
  python3 "$root/tools/fixture_receipt.py" seal "$root" "$mode" || return
}
stage fixture-large make_fixture large
stage fixture-small make_fixture small
stage fixture-screen make_fixture screen
stage fixture-compile-pins python3 "$root/tools/fixture_receipt.py" generate "$root"
# This private lab has no caches/artifacts exported. Drop own build
# intermediates only to make room for the fresh Game; pinned inputs remain.
rm -rf -- "$fixture_dir/target" "$root/upstream/sdk/target" "$root/target"
mkdir -p "$root/target"
disk 5368709120
world_fetch(){ cd "$root/world-lab" || return; cargo fetch --locked; }
world_build(){ cd "$root/world-lab" || return; cargo build --locked --offline --verbose; }
stage world-locked-dependencies world_fetch
stage world-build world_build
stage pulley-profile python3 "$root/tools/check-pulley-profile.py" "$root/logs/world-build.log"
# Confirm actual no-JIT implementation selected. This is a source/provenance
# check in addition to the later runtime test, not a substitute for it.
grep -Fq 'config.target("pulley64")' "$root/upstream/sdk/crates/horizon-mod-wasm/src/runtime.rs"
grep -Fq '.cranelift_opt_level(wasmtime::OptLevel::Speed)' "$root/upstream/sdk/crates/horizon-mod-wasm/src/runtime.rs"
grep -Fq '0 => 100,' "$root/upstream/sdk/crates/horizon-mod-wasm/src/runtime.rs"
python3 -c 'import sys,tomllib; p=tomllib.load(open(sys.argv[1],"rb"))["package"]; assert {entry["version"] for entry in p if entry["name"]=="wasmtime"}=={"50.0.4"}' "$root/world-lab/Cargo.lock"
exe="$root/target/debug/hpe-world-probe"; res="$root/tools/private-resources"; std="$root/upstream/horizon-wasm-std.wasm"
test -x "$exe"
isolated(){ sudo -n unshare --net -- bash "$root/tools/isolate-game.sh" "$(id -u)" "$(id -g)" "$root/home" "$@"; }
# Run each in a fresh process, fresh local world with loopback-only kernel
# network namespace. The extended, finite upstream test-only load measurement
# is never used for ordinary/render hooks. No external servers.
small=1; measure=1; screen=1; baseline=1
logrun world-small isolated bash "$root/world-lab/run-world.sh" small "$exe" "$res" "$std" && small=0
logrun world-baseline-100ms isolated bash "$root/world-lab/run-world.sh" baseline "$exe" "$res" "$std" && baseline=0
logrun world-isolated-load-30000ms isolated bash "$root/world-lab/run-world.sh" measure "$exe" "$res" "$std" && measure=0
logrun screen-independent-fixture isolated bash "$root/world-lab/run-screen.sh" fixture "$exe" "$res" "$std" && screen=0
if [[ "$screen" == 0 ]]; then
  logrun published-jei-screen-diagnostic isolated bash "$root/world-lab/run-screen.sh" jei "$exe" "$res" "$std" "$root/world-lab/official-registry.json" || true
else
  echo "PUBLISHED_JEI_SCREEN_NOT_RUN stock_fixture_failed"
fi
printf 'Independent test exits (0=completed): small=%d baseline=%d isolated_measure=%d stock_screen=%d\n' "$small" "$baseline" "$measure" "$screen"
# We intentionally do NOT mark the job green for production JEI; the exact
# ABI lab has no complete production host adapter / actual JEI UI.
echo "JEI_NOT_READY: diagnostic source verification only; no IPA or release."
exit 1

