#!/usr/bin/env bash
# Actual stock-screen renderer laboratory. Authenticated Xorg loopback TCP,
# actual software EGL, verified screenshot marker; no external game listener.
set -euo pipefail
[[ $# == 4 || $# == 5 ]] || { echo "usage: $0 fixture|jei /abs/world-probe /abs/non-audio-resources /abs/SDK-std.wasm [/abs/official-registry.json]"; exit 2; }
mode="$1"; exe="$(realpath "$2")"; resource="$(realpath "$3")"; sdkstd="$(realpath "$4")"; here="$(cd "$(dirname "$0")" && pwd)"
[[ -x "$exe" && -d "$resource" && -f "$resource/registries.json" && -f "$sdkstd" ]] || { echo 'Missing genuine test inputs'; exit 2; }
check(){ local got; got="$(sha256sum "$1" | cut -d' ' -f1)"; [[ "$got" == "$2" ]] || { echo "Hash mismatch $1: $got"; exit 2; }; }
check "$sdkstd" 3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc
check_local(){ (cd "$here" && sha256sum --quiet -c verified-local-fixtures.sha256) || { echo 'Local fixture receipt mismatch'; exit 2; }; }
unset HPE_ACTUAL_WORLD_PROBE HPE_PROBE_SMALL HPE_PROBE_DIAGNOSTIC_LOAD_BUDGET HPE_PROBE_JEI_REGISTRY
case "$mode" in
 fixture) fixture="$here/screen-fixture.hmod"; check_local;;
 jei) [[ $# == 5 ]] || exit 2; fixture="$here/jei.hmod"; check "$fixture" 30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f; export HPE_PROBE_JEI_REGISTRY="$(realpath "$5")";;
 *) exit 2;;
esac
for c in xauth xdpyinfo cc openssl python3; do command -v "$c" >/dev/null || { echo "Need actual official renderer dependency $c"; exit 2; }; done
W="$(mktemp -d "$here/actual-screen-${mode}.XXXXXX")"; mkdir -p "$W/game" "$W/home" "$W/player"
cc -O2 -Wall -Wextra -Werror -fPIC -shared "$here/loopback_only.c" -o "$W/loopback_only.so" -ldl
cc -O2 -Wall -Wextra -Werror -fPIC -shared "$here/display_loopback.c" -o "$W/display_loopback.so" -ldl
cc -O2 -Wall -Wextra -Werror "$here/display-lab/egl_probe.c" -o "$W/egl_probe" -ldl
AUTH="$W/Xauthority"; touch "$AUTH"; chmod 600 "$AUTH"
# On a normal CI Linux host, use Xvfb Unix-only if actual socket permissions
# allow it. Prior Dot Linux sandbox denied AF_UNIX, so use the independently
# verified authenticated Xorg dummy TCP-only loopback path instead.
if command -v Xvfb >/dev/null && python3 -c 'import socket; s=socket.socket(socket.AF_UNIX); s.close()' 2>/dev/null; then
 display=":187"
 xauth -f "$AUTH" add "$display" . "$(openssl rand -hex 16)"
 Xvfb :187 -screen 0 800x600x24 -auth "$AUTH" -nolisten tcp -noreset >"$W/xorg-stderr.log" 2>&1 & P=$!
else
 command -v Xorg >/dev/null || { echo 'Need actual official Xorg dummy driver or Xvfb'; exit 2; }
 display="127.0.0.1:187"
 xauth -f "$AUTH" add "$display" . "$(openssl rand -hex 16)"
 LD_PRELOAD="$W/display_loopback.so" Xorg :187 -config "$here/display-lab/dummy.conf" -logfile "$W/Xorg.log" -auth "$AUTH" -nolisten unix -nolisten local -listen tcp -noreset -novtswitch -sharevts >"$W/xorg-stderr.log" 2>&1 & P=$!
fi
trap 'kill "$P" 2>/dev/null || true; wait "$P" 2>/dev/null || true' EXIT
sleep 2
export DISPLAY="$display" XAUTHORITY="$AUTH" LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe LD_PRELOAD="$W/loopback_only.so"
xdpyinfo > "$W/xdpyinfo.log" 2>&1 || { cat "$W/xorg-stderr.log"; exit 3; }
"$W/egl_probe" > "$W/egl-x11.log" 2>&1 || { cat "$W/egl-x11.log"; exit 3; }; cat "$W/egl-x11.log"
printf 'graphicsApi:opengl\n' > "$W/player/horizon-graphics.txt"; printf 'graphicsApi:opengl\n' > "$W/game/horizon-graphics.txt"
export HPE_ACTUAL_SCREEN_PROBE=1 HPE_PROBE_SCREEN_HMOD="$fixture" HPE_PROBE_STD="$sdkstd" HPE_PROBE_SCREEN_PNG="$W/actual-inventory.png" XDG_RUNTIME_DIR="$W"
set +e
timeout --signal=TERM --kill-after=20s 300s "$exe" --offscreen --resources "$resource" --world HPEInventoryProof --seed 0 --width 800 --height 600 --render-distance 2 --game-dir "$W/game" --home "$W/home" --player-dir "$W/player" > "$W/actual-screen-run.log" 2>&1
code=$?
set -e
# Keep first occurrences of exact milestone/log categories even if later
# frames or shutdown crowded them out of the last hundred private lines.
# report.py independently allowlists all public output.
for marker in 'Actual old game stock inventory opened via normal E input' 'HPE_SCREEN_LIVE_SNAPSHOT' 'HPE_SCREEN_ASSET_SNAPSHOT' 'HPE_BOUND_ACCESS_GATE_VERIFIED' 'HPE_ITEM_INDEX_VERIFIED' 'HPE_SCREEN_FOREGROUND_OK' 'Actual native HUD batch gained' 'Actual native screen_closing dispatched' 'actual SDK screen stage stopped:' 'epoch deadline' 'Horizon PE host service unavailable:' 'HPE_SCREEN_CAPTURE_REQUESTED' 'HPE_SCREEN_POST_OK' 'HPE_SCREEN_CLOSE_REQUESTED' 'HPE_SCREEN_CLOSE_KEY_RETURN' 'HPE_SCREEN_CLOSING_OBSERVED' 'HPE_SCREEN_CLOSING_DISPATCHED' 'HPE_SCREEN_ABORT' 'HPE_REAL_OLD_GAME_SCREEN_PROBE_LIFECYCLE_PASS'; do
 grep -m 1 -F "$marker" "$W/actual-screen-run.log" || true
done
for phase in foreground post closing; do
 grep -m 1 -F "HPE_SDK_HOOK_STATS hook=$phase " "$W/actual-screen-run.log" || true
 grep -m 64 -F "HPE_SDK_HOOK_CALL hook=$phase " "$W/actual-screen-run.log" || true
done
tail -100 "$W/actual-screen-run.log"
capture=false; lifecycle=false
[[ -s "$W/actual-inventory.png" ]] && capture=true
grep -qx 'HPE_REAL_OLD_GAME_SCREEN_PROBE_LIFECYCLE_PASS' "$W/actual-screen-run.log" && lifecycle=true
printf 'HPE_SCREEN_PROCESS_RESULT mode=%s code=%d screenshot=%s lifecycle=%s\n' "$mode" "$code" "$capture" "$lifecycle"
if [[ "$mode" == jei ]]; then echo 'JEI mode is a fail-closed diagnostic only, never a successful JEI UI claim'; if [[ "$code" == 0 ]]; then exit 5; else exit "$code"; fi; fi
[[ "$code" == 0 ]] && grep -q '^HPE_REAL_OLD_GAME_SCREEN_PROBE_LIFECYCLE_PASS$' "$W/actual-screen-run.log" && [[ -s "$W/actual-inventory.png" ]] || { echo 'Actual lifecycle/screenshot not verified'; exit 4; }
# Pixel evidence from actual screenshot, not a synthetic visual. Exact color
# can vary by framebuffer conversion; require the distinctive markers of the
# local guest and validate stock inventory manually too. Do not mark JEI UI.
python3 "$here/check-marker-png.py" "$W/actual-inventory.png"
echo 'Actual local fixture rendered and closed. Distinct foreground and post markers verified in actual stock inventory screenshot; actual published JEI UI remains unverified.'
