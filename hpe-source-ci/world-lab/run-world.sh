#!/usr/bin/env bash
# Actual local headless Game lab only. No fallback/dummy world or server.
set -euo pipefail
[[ $# == 4 ]] || { echo "usage: $0 small|measure|baseline /abs/world-probe /abs/non-audio-resources /abs/SDK-std.wasm"; exit 2; }
mode="$1"; exe="$(realpath "$2")"; resource="$(realpath "$3")"; sdkstd="$(realpath "$4")"; here="$(cd "$(dirname "$0")" && pwd)"
[[ -x "$exe" && -d "$resource" && -f "$resource/registries.json" && -f "$sdkstd" ]] || { echo 'Missing genuine test inputs'; exit 2; }
check(){ local got; got="$(sha256sum "$1" | cut -d' ' -f1)"; [[ "$got" == "$2" ]] || { echo "Hash mismatch $1: $got"; exit 2; }; }
check "$sdkstd" 3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc
check_local(){ (cd "$here" && sha256sum --quiet -c verified-local-fixtures.sha256) || { echo 'Local fixture receipt mismatch'; exit 2; }; }
unset HPE_ACTUAL_SCREEN_PROBE HPE_PROBE_SMALL HPE_PROBE_DIAGNOSTIC_LOAD_BUDGET HPE_PROBE_JEI_REGISTRY
case "$mode" in
 small) fixture="$here/small-fixture.hmod"; check_local; export HPE_PROBE_SMALL=1;;
 measure|baseline) fixture="$here/fixture.hmod"; check_local; if [[ "$mode" == measure ]]; then export HPE_PROBE_DIAGNOSTIC_LOAD_BUDGET=1; fi;;
 *) echo "Unknown mode $mode"; exit 2;;
esac
# Always write to a fresh, private laboratory world; not a player's existing save.
W="$(mktemp -d "$here/actual-world-${mode}.XXXXXX")"; mkdir -p "$W/game" "$W/home" "$W/player"
cc -O2 -Wall -Wextra -Werror -fPIC -shared "$here/loopback_only.c" -o "$W/loopback_only.so" -ldl
export HPE_ACTUAL_WORLD_PROBE=1 HPE_PROBE_HMOD="$fixture" HPE_PROBE_STD="$sdkstd" XDG_RUNTIME_DIR="$W" LD_PRELOAD="$W/loopback_only.so"
set +e
timeout --signal=TERM --kill-after=20s 240s "$exe" --headless --resources "$resource" --world HPERecipeProof --seed 0 --creative --render-distance 2 --game-dir "$W/game" --home "$W/home" --player-dir "$W/player" > "$W/actual-world-run.log" 2>&1
code=$?
set -e
tail -80 "$W/actual-world-run.log"
echo "Lab log: $W/actual-world-run.log (exit $code)"
if [[ "$code" == 0 ]] && grep -q '^HPE_REAL_OLD_GAME_WORLD_PROBE_PASS$' "$W/actual-world-run.log"; then echo 'Actual local world recipe guest proof completed'; exit 0; fi
# A historical 100 ms timeout is an expected negative result only for baseline;
# never transform failure into a claim of completed guest ABI or real UI.
if [[ "$mode" == baseline ]] && grep -q 'epoch deadline' "$W/actual-world-run.log"; then echo 'Baseline negative result: unchanged epoch budget stopped guest'; fi
if [[ "$code" == 0 ]]; then exit 1; else exit "$code"; fi
