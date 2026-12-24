#!/usr/bin/env python3
"""Verify actual Rust compiler flags for the selective production-like AOT
screen/recipe host stack. No log commands or paths emitted. No guest JIT."""
import pathlib,re,sys

EXPECTED=[["pulley-interpreter","pulley_interpreter",3,"/pulley-interpreter-50.0.4/"],["wasmtime","wasmtime",3,"/wasmtime-50.0.4/"],["horizon-mod-wasm","horizon_mod_wasm",2,"/upstream/sdk/crates/horizon-mod-wasm/"],["horizon-mod-api","mod_api",2,"/upstream/sdk/crates/horizon-mod-api/"],["horizon-mod-vocab","mod_vocab",2,"/upstream/sdk/crates/horizon-mod-vocab/"],["horizon-mod-runtime","horizon_mod_runtime",2,"/upstream/sdk/crates/horizon-mod-runtime/"],["horizon-core@0.1.0","horizon_core",2,"/upstream/sdk/crates/horizon-core/"],["horizon-guest-stack","horizon_guest_stack",2,"/upstream/sdk/crates/horizon-guest-stack/"],["hpe-recipe-projection-lab","hpe_recipe_projection_lab",2,"/recipe-lab/"],["hpe-compat-host-probe","hpe_compat_host_probe",2,"/bridge-lab/"],["serde_json","serde_json",2,"/serde_json-1.0.157/"]]
def command(line):
    m=re.search(r"^\s*Running `.*\s--crate-name ([A-Za-z0-9_]+)(?:\s|$)",line)
    if not m:return None
    levels=re.findall(r"(?:^|\s)-C(?:\s+|)opt-level=([0-3sz])(?=\s|`|$)",line)
    return m[1],levels

def has_pulley_opt3(lines):
    found=False
    for line in lines:
        c=command(line)
        if c and c[0]=="pulley_interpreter":
            if c[1]!=["3"]:return False
            found=True
    return found

def verify_aot_profile(lines):
    seen=set()
    for line in lines:
        c=command(line)
        if not c:continue
        name,levels=c
        # The old and SDK horizon-core have the same crate name. Match the
        # exact known package source path; do not infer from Cargo.toml.
        for package,crate,level,origin in EXPECTED:
            if name==crate and origin in line:
                if levels!=[str(level)]:return False,seen
                seen.add(package)
    return seen=={x[0] for x in EXPECTED},seen

def main():
    with pathlib.Path(sys.argv[1]).open(errors="replace") as f:
        ok,seen=verify_aot_profile(f)
    if ok:
        print("PULLEY_AOT_PROFILE_VERIFIED opt_level=3",flush=True)
        for package,_,level,_ in EXPECTED:
            print(f"HPE_AOT_PROFILE_VERIFIED package={package} opt_level={level}",flush=True)
        print(f"HPE_AOT_PROFILE_COMPLETE packages={len(EXPECTED)}",flush=True)
    else:
        print(f"HPE_AOT_PROFILE_REFUSED matched={len(seen)}",flush=True)
    return 0 if ok else 1

if __name__=="__main__":raise SystemExit(main())
