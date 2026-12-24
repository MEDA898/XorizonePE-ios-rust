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
    "jei_screen_refusal":"ACTUAL_SCREEN_POST_LIMIT",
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
