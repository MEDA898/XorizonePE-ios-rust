#!/usr/bin/env bash
# Actual native SDK generator/runtime layout proof on pristine pinned source,
# the exact known build60 native getter, and the corrected native-only module.
# Never modify guest bytes or replace/bypass the loader's actual comparison.
set -euo pipefail
[[ $# == 2 ]] || { echo 'STOP wire layout proof arguments';exit 2; }
here=$(cd "$(dirname "$0")" && pwd);src=$(cd "$1" && pwd);target="$2"
[[ "$target" == /* && "$src" != "$here" ]] || { echo 'STOP private source/target';exit 2; }
export RUSTUP_TOOLCHAIN=1.99.1 CARGO_TARGET_DIR="$target" CARGO_BUILD_JOBS=2 CARGO_INCREMENTAL=0 PYTHONDONTWRITEBYTECODE=1
rustc -Vv | grep -Fx 'commit-hash: 58cf8f9c35b355199727627d07ae34a4e2846d67'
python3 "$here/stage_sdk.py" --bundle-only
proof=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hpe-wire-layout-proof.XXXXXX")
wire="$src/crates/horizon-mod-vocab/src/wire/wire_slots.rs"
lib="$src/crates/horizon-mod-vocab/src/lib.rs"
helper="$src/crates/horizon-mod-vocab/src/hpe_native_slot_inspection.rs"
probe="$src/crates/horizon-mod-vocab/src/bin/hpe_transport_layout_probe.rs"
test ! -e "$probe";mkdir -p "$(dirname "$probe")";test ! -e "$helper"
python3 - "$wire" "$lib" "$here/pins.json" <<'PY'
import sys,pathlib,hashlib,json
w,l,p=map(pathlib.Path,sys.argv[1:]);j=json.loads(p.read_text())['wire_layout_repair']
assert hashlib.sha256(w.read_bytes()).hexdigest()==j['wire_slots_pristine_sha256']
assert hashlib.sha256(l.read_bytes()).hexdigest()=='638e10d999a3876cf599d6a647648c3558cf2efe99f564f196d45741b01d95d6'
PY
cp "$wire" "$proof/wire-pristine.rs"
cat > "$probe" <<'RS'
fn main() {
    println!("HPE_WIRE_LAYOUT_ACTUAL {:016x}", *mod_vocab::wire::LAYOUT);
}
RS
run_probe(){
 local phase="$1"
 (cd "$src" && cargo run --locked --quiet -p horizon-mod-vocab --bin hpe_transport_layout_probe) > "$proof/$phase.txt"
 python3 - "$proof/$phase.txt" "$phase" <<'PY'
import re,sys,pathlib
p=pathlib.Path(sys.argv[1]);s=p.read_text();m=re.fullmatch(r'HPE_WIRE_LAYOUT_ACTUAL ([a-f0-9]{16})\n',s)
assert m,'native layout output invalid';print('HPE_WIRE_LAYOUT_NATIVE phase='+sys.argv[2]+' actual='+m[1],flush=True)
PY
}
run_probe pristine
# Reproduce the exact previous native-only method in the codec directory.
# The same lib.rs native helpers are present in both broken and fixed variants.
patch="$here/sdk-source/hpe-native-initial-sdk-merged-r7.patch"
git -C "$src" apply --check --include='crates/horizon-mod-vocab/src/lib.rs' "$patch"
git -C "$src" apply --include='crates/horizon-mod-vocab/src/lib.rs' "$patch"
python3 - "$wire" "$here/pins.json" <<'PY'
import hashlib,json,pathlib,sys
p,j=pathlib.Path(sys.argv[1]),json.load(open(sys.argv[2]))['wire_layout_repair'];t=p.read_text()
a='impl<T> Slots<T> {\n'
b=a+'''    /// Native pre-live ownership fence; no live owner-thread resource may
    /// cross from the preparation worker to the game dispatcher.
    #[cfg(not(target_arch="wasm32"))]
    #[doc(hidden)]
    pub fn hpe_has_live_values(&self)->bool { self.slots.iter().any(|slot|slot.value.is_some()) }

'''
assert t.count(a)==1;v=t.replace(a,b,1)
assert hashlib.sha256(v.encode()).hexdigest()==j['wire_slots_build60_sha256'];p.write_text(v)
PY
run_probe build60_broken
cp "$proof/wire-pristine.rs" "$wire"
git -C "$src" apply --check --include='crates/horizon-mod-vocab/src/wire/wire_slots.rs' --include='crates/horizon-mod-vocab/src/hpe_native_slot_inspection.rs' "$patch"
git -C "$src" apply --include='crates/horizon-mod-vocab/src/wire/wire_slots.rs' --include='crates/horizon-mod-vocab/src/hpe_native_slot_inspection.rs' "$patch"
python3 - "$wire" "$helper" "$lib" "$here/pins.json" <<'PY'
import pathlib,hashlib,json,sys
w,h,l,p=map(pathlib.Path,sys.argv[1:]);j=json.loads(p.read_text())['wire_layout_repair']
assert hashlib.sha256(w.read_bytes()).hexdigest()==j['wire_slots_corrected_sha256']
assert hashlib.sha256(h.read_bytes()).hexdigest()==j['native_inspection_sha256']
assert hashlib.sha256(l.read_bytes()).hexdigest()=='a242c461c1aa23d2b87eba07d56ff0c14b637abc7dcc26b0439e4342b1bcda0e'
PY
cat > "$probe" <<'RS'
fn main() {
    let mut slots=mod_vocab::wire::Slots::<u32>::default();
    assert!(!slots.hpe_has_live_values());
    let long=slots.insert_long(1); let framed=slots.insert(2);
    assert!(slots.hpe_has_live_values()); slots.end_frame();
    assert!(slots.hpe_has_live_values()); assert!(slots.get(framed).is_err());
    assert_eq!(slots.remove(long),Ok(1)); assert!(!slots.hpe_has_live_values());
    let next=slots.insert(3);assert!(slots.hpe_has_live_values());slots.end_frame();
    assert!(!slots.hpe_has_live_values()); assert!(slots.get(next).is_err());
    println!("HPE_WIRE_LAYOUT_ACTUAL {:016x}", *mod_vocab::wire::LAYOUT);
}
RS
run_probe corrected
python3 - "$proof" "$here/pins.json" "$here/sdk-source/modules/mobile_runtime.rs" <<'PY'
import pathlib,re,sys,json
d,p,r=map(pathlib.Path,sys.argv[1:]);expected=json.loads(p.read_text())['wire_layout_repair']['expected_pristine_and_original_guest']
def get(name):
 m=re.fullmatch(r'HPE_WIRE_LAYOUT_ACTUAL ([a-f0-9]{16})\n',(d/(name+'.txt')).read_text());assert m;return m[1]
a,b,c=[get(n) for n in ('pristine','build60_broken','corrected')]
assert a==expected and c==a and b!=a, (a,b,c,expected)
# Read-only explicit check the production runtime still uses actual guest
# layout equality. Its exact source hash is independently enforced at stage.
code=r.read_text()
assert 'if layout != *mod_api::wire::LAYOUT {' in code and 'built: layout,' in code and 'game: *mod_api::wire::LAYOUT,' in code
print(f'HPE_ACTUAL_SDK_WIRE_LAYOUT_RESTORED pristine={a} build60_refused={b} corrected={c} exact_original_guest_layout={expected} native_slot_fence=pass strict_layout_comparison=preserved')
PY
rm -rf -- "$proof"
