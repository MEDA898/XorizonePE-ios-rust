#!/usr/bin/env python3
"""Redact public GitHub logs. Never emit raw source, paths, usernames, URLs, keys, or guest text."""
import re,sys,pathlib
from resource_pin import MANIFEST_SIZE, MANIFEST_SHA, EXPORTER_SHA
name,path,code=sys.argv[1:]
t=pathlib.Path(path).read_text(errors="replace") if pathlib.Path(path).exists() else ""
markers={
    "real_world_seen":"Actual old Game client player exists, Screen::Playing",
    "live_table_equal":"Actual old Game live table evidence matches 2042 rows and 1669 static ingredient/result records",
    "world_abi":"HPE_REAL_OLD_GAME_WORLD_PROBE_PASS",
    "screen_input":"Actual old game stock inventory opened via normal E input",
    "screen_lifecycle":"HPE_REAL_OLD_GAME_SCREEN_PROBE_LIFECYCLE_PASS",
    "screen_pixels":"Actual local fixture rendered and closed",
    "screen_draw":"Actual native HUD batch gained",
    "screen_close":"Actual native screen_closing dispatched",
    "normal_epoch_refusal":"epoch deadline",
    "jei_screen_refusal":"actual SDK screen stage stopped:",
}
print(name,"exit",int(code))
for label,marker in markers.items():
    if marker in t: print("  evidence",label)
for m in re.finditer(r"Actual recipe guest elapsed ([0-9.]+(?:ms|µs|ns|s)), copied to_guest=([0-9]+) from_guest=([0-9]+), budget=(100|30000) ms, isolated diagnostic=(true|false)",t):
    print("  recipe elapsed",m[1],"to_guest",m[2],"from_guest",m[3],"budget_ms",m[4],"diagnostic",m[5])
for s in sorted(set(re.findall(r"error\[(E[0-9]{4})\]",t)))[:20]:print("  rust_error",s)
for m in re.finditer(r"(?m)^\s*-->\s+([A-Za-z0-9_./-]+\.rs):([0-9]+):([0-9]+)\s*$",t):
    q=m[1].split("/")
    if name in ("world-build","sdk-tool") and "src" in q and ("crates" in q or q[-1] in ("main.rs","world_wire.rs","screen_wire.rs","hpe_screen_probe.rs","hpe_world_probe.rs")):
        i=len(q)-1-q[::-1].index("src")
        print("  rust_location", "/".join(q[max(0,i-1):]),int(m[2]),int(m[3]))
for key in sorted(set(re.findall(r"\b(?:Host|ClientHost|DrawContext|Registrar)::[a-z][a-z0-9_]{0,80}\b",t)))[:24]: 
    if name.startswith(("world","screen","published")):print("  observed_api",key)
for p in (r"^RESOURCE_CENTRAL_VERIFIED count=29520 bytes=4014772 sha256=[a-f0-9]{64}$",r"^PASS only selected non-audio resources 23061 raw bytes 159129287$",r"^RESOURCE_NONAUDIO_MANIFEST_SHA256 [a-f0-9]{64}$",r"^OFFICIAL_RELEASE_VERIFIER_PINNED$",r"^EXACT_PUBLISHED_JEI_VERIFIED_FOR_DIAGNOSTIC$"):
    for match in re.findall(p,t,re.M): print(" ",match)

# Print only deterministic resource markers, never raw exception text or paths.
if name in ("resource-directory","resource-selected-ranges","resource-manifest"):
    patterns=(
        r"^RESOURCE_PLAN_VERIFIED count=[0-9]{1,5} ranges=[0-9]{1,3} transferred=[0-9]{1,10} raw=[0-9]{1,10}$",
        r"^RESOURCE_RANGE_OK range=[0-9]{1,3} count=[0-9]{1,5} raw=[0-9]{1,10}$",
        rf"^RESOURCE_MANIFEST_PIN_VERIFIED bytes={MANIFEST_SIZE} sha256={MANIFEST_SHA} exporter={EXPORTER_SHA}$",
        r"^RESOURCE_FAILED code=[A-Z0-9_]{1,48} phase=(?:directory|plan|fetch|entry|write|metadata|complete) range=(?:-1|[0-9]{1,3}) entry=(?:-1|[0-9]{1,5}) category=(?:none|directory|font_archive|json|nbt|png|shader|metadata|text|cache|other)$",
    )
    for pattern in patterns:
        for match in re.findall(pattern,t,re.M): print(" ",match)

# Only the fixed public metadata field labels and canonical SHA256 are allowed.
if name=="resource-manifest":
    fields=r"(?:exporter_sha256|origin_exporter_sha256|exporterSha256|exporter_hash|heightmap_exporter_sha256)"
    expected=EXPORTER_SHA
    patterns=(
        r"^RESOURCE_MANIFEST_RANGE_VERIFIED ranges=1 transferred=[0-9]{1,5} raw=[0-9]{1,5}$",
        r"^RESOURCE_MANIFEST_VERIFIED bytes=[0-9]{1,5} sha256=[a-f0-9]{64} schema=7 minecraft=26\.3 data_version=5023$",
        rf"^RESOURCE_EXPORTER_FIELD field={fields} state=hex case=(?:lower|mixed_or_upper) expected={expected} observed=[a-f0-9]{{64}} exact_match=(?:true|false)$",
        rf"^RESOURCE_EXPORTER_FIELD field={fields} state=(?:missing|invalid_hex) expected={expected}$",
        rf"^RESOURCE_EXPORTER_FIELD field={fields} state=type_invalid type=(?:string|number|object|array|boolean|null|other) expected={expected}$",
        r"^RESOURCE_MANIFEST_ONLY_COMPLETE result=(?:match|mismatch|missing|invalid_hex|type_invalid)$",
    )
    for pattern in patterns:
        for match in re.findall(pattern,t,re.M): print(" ",match)

# New guarded published preflight and own-local fixture receipts:
# only fixed modes/phases, codes and bounded hex. Do not emit raw guest text.
if name=="published-jei-pin":
    patterns=(
        r"^JEI_PREFLIGHT_FAILED code=[A-Z0-9_]{1,48} phase=(?:registry_read|registry|package_read|package|complete)$",
        r"^REGISTRY_HTTP_METADATA status=(?:0|[1-5][0-9]{2}) encoding=(?:identity|gzip|br|deflate|other|multiple) length=(?:unknown|invalid|[0-9]{1,12}) limit=16777216$",
        r"^REGISTRY_INDEX_BODY wire=[0-9]{1,8} decoded=[0-9]{1,8} sha256=[a-f0-9]{64} previous_gate=(?:encoding_refused|size_limit|within_previous_cap)$",
        r"^REGISTRY_INDEX_SHAPE schema=1 projects=[0-9]{1,6} revoked=[0-9]{1,6}$",
        r"^JEI_ASSET_HTTP_METADATA status=(?:0|[1-5][0-9]{2}) encoding=(?:identity|gzip|br|deflate|other|multiple) length=(?:unknown|invalid|[0-9]{1,12}) final_host=(?:registry|github_asset|refused)$",
        r"^JEI_REGISTRY_PIN_VERIFIED bytes=3866586 sha256=30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f$",
        r"^JEI_PACKAGE_VERIFIED bytes=3866586 sha256=30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f wasm_sha512=48897c03243faddc471dae464303cf03dbb5f0cb31c224b73ab8f2e776013f600b5d0eed2ea4553d8d65e3fbab8dd327567a0cd2a43449d288415166605de6bc$",
    )
    for pattern in patterns:
        for match in re.findall(pattern,t,re.M): print(" ",match)
if name in ("fixture-large","fixture-small","fixture-screen","fixture-compile-pins"):
    patterns=(
        r"^FIXTURE_FAILED mode=(?:large|small|screen|none) phase=(?:input|build|seal|generate|unknown) code=[A-Z0-9_]{1,48}$",
        r"^FIXTURE_ENTRY_SUMMARY count=[0-9]{1,7} manifest=[0-9]{1,7} wasm=[0-9]{1,7} cargo=[0-9]{1,7} lock=[0-9]{1,7} source=[0-9]{1,7} other=[0-9]{1,7}$",
        r"^FIXTURE_VERIFIED mode=(?:large|small|screen) pass=(?:first|final) source=[a-f0-9]{64} package=[a-f0-9]{64} manifest=[a-f0-9]{64} wasm=[a-f0-9]{128} historical_match=(?:true|false)$",
        r"^FIXTURE_REPEAT mode=(?:large|small|screen) members_match=true package_match=(?:true|false) package=[a-f0-9]{64}$",
        r"^LOCAL_FIXTURE_COMPILE_PINS_VERIFIED count=3$",
    )
    for pattern in patterns:
        for match in re.findall(pattern,t,re.M): print(" ",match)
    for m in re.finditer(r"(?m)^\s*-->\s+(?:[A-Za-z0-9_./-]+/)?src/lib\.rs:([0-9]+):([0-9]+)\s*$",t):
        print("  fixture_rust_location src/lib.rs",int(m[1]),int(m[2]))

# Exact real screen lifecycle and screenshot milestones, with no raw pixels,
# paths, guest text or arbitrary errors in the public diagnostic.
if name in ("screen-independent-fixture","published-jei-screen-diagnostic"):
    patterns=(
        r"^HPE_SCREEN_CAPTURE_REQUESTED$",
        r"^HPE_SCREEN_(?:FOREGROUND|POST)_OK vertices=[0-9]{1,9}$",
        r"^HPE_SCREEN_LIVE_SNAPSHOT registries=[0-9]{1,7} enchantments=[0-9]{1,7} recipes=[0-9]{1,7} names=[0-9]{1,7}$",
        r"^HPE_SCREEN_ASSET_SNAPSHOT files=[0-9]{1,7} bytes=[0-9]{1,9}$",
        r"^HPE_BOUND_ACCESS_GATE_VERIFIED$",
        r"^HPE_ITEM_INDEX_VERIFIED keys=[0-9]{1,8} names=[0-9]{1,8} registries=[0-9]{1,7}$",
        r"^HPE_SDK_HOOK_STATS hook=(?:foreground|post|closing) result=(?:completed|stopped) elapsed_us=[0-9]{1,12} calls=[0-9]{1,9} unsupported=(?:none|[A-Z][A-Za-z0-9_]{0,80}::[a-z][A-Za-z0-9_]{0,80})$",
        r"^HPE_SDK_HOOK_CALL hook=(?:foreground|post|closing) service=[A-Z][A-Za-z0-9_]{0,80}::[a-z][A-Za-z0-9_]{0,80} count=[1-9][0-9]{0,8}$",
        r"^HPE_SCREEN_CLOSE_REQUESTED bytes=[1-9][0-9]{0,9}$",
        r"^HPE_SCREEN_CLOSE_KEY_RETURN playing=true$",
        r"^HPE_SCREEN_CLOSING_OBSERVED$",
        r"^HPE_SCREEN_CLOSING_DISPATCHED$",
        r"^HPE_SCREEN_ABORT code=(?:CLOSING_TIMEOUT|CAPTURE_TIMEOUT|RENDER_POST_TIMEOUT|CLOSE_KEY_ERROR|CLOSE_KEY_NO_TRANSITION|INITIALIZATION|DRAW_INVALID|FOREGROUND_NOT_OBSERVED|FOREGROUND_REFUSED|POST_REFUSED|CLOSING_VIEW_UNSUPPORTED|CLOSING_REFUSED)$",
        r"^HPE_SCREEN_PROCESS_RESULT mode=(?:fixture|jei) code=[0-9]{1,3} screenshot=(?:true|false) lifecycle=(?:true|false)$",
        r"^Actual screenshot markers: size=[0-9]{1,4}x[0-9]{1,4}, magenta=[0-9]{1,8}, green=[0-9]{1,8}, cyan=[0-9]{1,8}$",
    )
    for pattern in patterns:
        for match in sorted(set(re.findall(pattern,t,re.M))): print(" ",match)
if name=="pulley-profile":
    patterns=(
        r"^PULLEY_AOT_PROFILE_(?:VERIFIED opt_level=3|REFUSED)$",
        r"^HPE_AOT_PROFILE_VERIFIED package=(?:pulley-interpreter|wasmtime) opt_level=3$",
        r"^HPE_AOT_PROFILE_VERIFIED package=(?:horizon-mod-wasm|horizon-mod-api|horizon-mod-vocab|horizon-mod-runtime|horizon-core@0\.1\.0|horizon-guest-stack|hpe-recipe-projection-lab|hpe-compat-host-probe|serde_json) opt_level=2$",
        r"^HPE_AOT_PROFILE_COMPLETE packages=11$",
        r"^HPE_AOT_PROFILE_REFUSED matched=[0-9]{1,2}$",
    )
    for pattern in patterns:
        for match in re.findall(pattern,t,re.M):print(" ",match)

# Stable Cargo/Rust failure classes only; never raw stderr, commands or paths.
if int(code)!=0 and (name in ("sdk-tool","world-build","world-locked-dependencies","sdk-std") or name.startswith("fixture-")):
    buckets={
        "cargo_lock_update_required":("lock file needs to be updated","lock file needs to be generated"),
        "cargo_download_failed":("failed to download","failed to get"),
        "cargo_offline_missing_dependency":("offline mode","no matching package named"),
        "out_of_disk":("No space left on device",),
        "compiler_sigkill":("signal: 9, SIGKILL","signal: 9 (SIGKILL)"),
        "linker_failed":("linking with", "linker `cc` not found"),
        "rust_compile_failed":("could not compile",),
    }
    for label,needles in buckets.items():
        if any(needle.lower() in t.lower() for needle in needles):print("  build_failure_class",label)
