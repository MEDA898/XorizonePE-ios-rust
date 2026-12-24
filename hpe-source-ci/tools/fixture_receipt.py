#!/usr/bin/env python3
"""Trusted-source receipts ONLY for our three locally generated lab fixtures.
Never use a published/external mod as a local fixture. No binary shipping.
Inputs are exact source/lock/SDK/standard-member pins; the official build's
package, inner wasm and build identity are checked together. Fresh full
package hashes are compiled into the feature-gated lab, never read from a
runtime variable or used as a replacement for the published JEI registry pin.
"""
import hashlib,io,json,pathlib,re,struct,subprocess,sys,tomllib,zipfile

SDK="7ec3f5b46c2cd06bff377e8080bffef3e7edff19"
TOOLCHAIN="1.99.1 58cf8f9c35b355199727627d07ae34a4e2846d67"
STD="3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc"
CARGO="ffac557ba81cb80eb03047212861066f43a8daee7e1211adf67fac739a4b2338"
TEMPLATE="3f8c78984f8258369bbf94238496997c228cfc66210dbcce40dd167b7037082b"
LOCK="c2692efbccbc60bb7abfbf22d2dcf5433c82af3ca5dd1029980b323bc7057497"
FLAGS="-Crelocation-model=pic -Zshare-generics=n -Zdefault-visibility=hidden --cfg=horizon_shared_artifacts_v3"
FIXTURES={
 "large":("recipe-world-fixture-large-baseline.rs","fb0e5ca0887586ee9a33a16365d3e4e3684b70d132b7311d25fc001f4680161e","fixture.hmod","e6f2fc717cf933e617e41ca4e4f20afa0be7621490227e15c5ceba2d15ecca30","WORLD_LARGE_SHA"),
 "small":("recipe-world-fixture-small.rs","d8cacc60b11bfc2e41902551c5f166ec5be6dbb9f97eb812002fc6099ad57bb3","small-fixture.hmod","daf90d68cdeb68aec03c43eb3a19e147167260bd6e509b86e2e7b732925c4813","WORLD_SMALL_SHA"),
 "screen":("screen-fixture.rs","46adf8610267eb7092c16ac19b37208859ecb6c09ce89e8201b9aa75034eafea","screen-fixture.hmod","e24f54db1d1cc909af523df9db39c92770a37e70a9792b74f218589e5e7c0a3c","SCREEN_SHA"),
}
CAP=32*1024*1024
HEADER=b"\x00asm\x01\x00\x00\x00"

class Refusal(ValueError):
    def __init__(self,code):super().__init__(code);self.code=code
def require(ok,code):
    if not ok:raise Refusal(code)
def digest(b,algorithm="sha256"):return hashlib.new(algorithm,b).hexdigest()
def file_digest(path,algorithm="sha256",limit=CAP):
    require(path.is_file() and not path.is_symlink() and path.stat().st_size<=limit,"INPUT_FILE")
    with path.open("rb") as f:return hashlib.file_digest(f,algorithm).hexdigest()
def read_regular(path,limit=CAP):
    require(path.is_file() and not path.is_symlink() and path.stat().st_size<=limit,"INPUT_FILE")
    with path.open("rb") as f:b=f.read(limit+1)
    require(len(b)<=limit,"INPUT_LIMIT");return b
def check_file(path,sha,code,limit=CAP):
    require(file_digest(path,limit=limit)==sha,code)
def unique(pairs):
    out={}
    for k,v in pairs:
        require(k not in out,"DUPLICATE_BUILD_FIELD");out[k]=v
    return out
def leb(b,at,end):
    n=0
    for i in range(5):
        require(at<end,"WASM_LEB_TRUNCATED")
        val=b[at];at+=1
        require(i!=4 or val<16,"WASM_LEB_OVERFLOW")
        n|=(val&127)<<(7*i)
        if val<128:return n,at
    raise Refusal("WASM_LEB_INVALID")
def sections(b,start=8):
    if start==8:require(b.startswith(HEADER),"WASM_MAGIC")
    pos=start
    while pos<len(b):
        section_start=pos;typ=b[pos];pos+=1
        size,pos=leb(b,pos,len(b));end=pos+size
        require(end<=len(b),"WASM_SECTION_BOUND")
        yield typ,pos,end,section_start
        pos=end
    require(pos==len(b),"WASM_TRAILING")
def custom_name(b,pos,end):
    n,pos=leb(b,pos,end)
    require(pos+n<=end,"WASM_CUSTOM_BOUND")
    return b[pos:pos+n],pos+n

def check_build_section(module,compiled,rlib_sha):
    require(module.startswith(compiled) and len(module)>len(compiled),"WASM_ARTIFACT_MISMATCH")
    # The official group builder reads its just-built .wasm artifact then
    # appends precisely one custom section horizon.build. Verify this exact
    # relation rather than trusting package metadata alone.
    for typ,at,end,_ in sections(compiled):
        if typ==0:
            name,_=custom_name(compiled,at,end)
            require(name!=b"horizon.build","WASM_PRIOR_BUILD_SECTION")
    suffix=list(sections(module,len(compiled)))
    require(len(suffix)==1 and suffix[0][0]==0,"WASM_BUILD_SECTION_COUNT")
    _,at,end,_=suffix[0]
    name,pos=custom_name(module,at,end)
    require(name==b"horizon.build" and 0<end-pos<=64<<10,"WASM_BUILD_SECTION_NAME")
    try:data=json.loads(module[pos:end],object_pairs_hook=unique)
    except (ValueError,UnicodeError):raise Refusal("WASM_BUILD_JSON") from None
    expected={"compiler":TOOLCHAIN,"target":"wasm32-unknown-unknown","flags":FLAGS,"rlib":rlib_sha,"dependency_rlibs":{},"profile":"horizon-wasm","member_visibility":"protected","codegen_units":1,"panic":"abort"}
    require(data==expected,"WASM_BUILD_IDENTITY")

# Exact source-bearing Rust-to-WASM package, per the pinned SDK manifest.rs
# Package::has_source (841-847), directory_files (1198-1277), and
# manifest/wasm.rs::built_with. The official build has no converter marker.
# Do NOT strip source or permit arbitrary extra members.
SOURCE_ENTRIES={"Cargo.toml":(CARGO,128<<10),"Cargo.lock":(LOCK,1<<20)}
FIXTURE_ENTRIES={"horizon-mod.toml","mod.wasm","Cargo.toml","Cargo.lock","src/lib.rs"}
def package_contents(body,template,mode,*,diagnose=False):
    require(mode in FIXTURES,"RECEIPT_MODE")
    require(0<len(body)<=CAP,"PACKAGE_BOUND")
    try:
        with zipfile.ZipFile(io.BytesIO(body)) as z:
            infos=z.infolist()
            # Report only fixed entry classifications/counts, never names of
            # unexpected members or any bytes. Exact membership still required.
            if diagnose:
                names=[x.filename for x in infos]
                counts=[names.count(n) for n in ("horizon-mod.toml","mod.wasm","Cargo.toml","Cargo.lock","src/lib.rs")]
                print(f"FIXTURE_ENTRY_SUMMARY count={len(infos)} manifest={counts[0]} wasm={counts[1]} cargo={counts[2]} lock={counts[3]} source={counts[4]} other={len(infos)-sum(counts)}",flush=True)
            require(len(infos)==len(FIXTURE_ENTRIES) and {x.filename for x in infos}==FIXTURE_ENTRIES,"FIXTURE_ENTRY_SET")
            for x in infos:
                require(not x.is_dir() and not x.flag_bits&1 and ((x.external_attr>>16)&0o170000) in (0,0o100000) and 0<x.file_size<=CAP,"FIXTURE_ENTRY_BOUND")
            require(sum(x.file_size for x in infos)<=CAP,"FIXTURE_TOTAL_BOUND")
            for name,(expected,limit) in {**SOURCE_ENTRIES,"src/lib.rs":(FIXTURES[mode][1],128<<10)}.items():
                member=z.getinfo(name)
                require(member.file_size<=limit,"FIXTURE_SOURCE_BOUND")
                require(digest(z.read(member))==expected,"FIXTURE_PACKAGED_SOURCE_SHA")
            mf=z.getinfo("horizon-mod.toml")
            require(mf.file_size<=64<<10,"FIXTURE_MANIFEST_BOUND")
            manifest=z.read(mf);module=z.read("mod.wasm")
    except Refusal:raise
    except (zipfile.BadZipFile,ValueError,KeyError,OSError):raise Refusal("FIXTURE_ZIP_STRUCTURE") from None
    require(module.startswith(HEADER),"WASM_MAGIC")
    try:actual=tomllib.loads(manifest.decode());base=tomllib.loads(template.decode())
    except (ValueError,UnicodeError):raise Refusal("FIXTURE_MANIFEST_PARSE") from None
    wasm=actual.pop("wasm",None);base.pop("wasm",None)
    require(actual==base and actual.get("id")=="hpe_registry_probe" and actual.get("version")=="0.1.0" and actual.get("api")=="0.2" and actual.get("side")=="client" and actual.get("capabilities")==["registries"],"FIXTURE_MANIFEST_FIELDS")
    require(isinstance(wasm,dict) and set(wasm)=={"sha512","toolchain"} and wasm["toolchain"]==TOOLCHAIN and wasm["sha512"]==digest(module,"sha512"),"FIXTURE_MANIFEST_WASM")
    return manifest,module

def verify_source(root,mode):
    source,source_sha,_,_,_=FIXTURES[mode]
    check_file(root/"world-lab"/source,source_sha,"PREPARED_SOURCE",128<<10)
    check_file(root/"guest-template"/"Cargo.toml",CARGO,"CARGO_TEMPLATE",128<<10)
    check_file(root/"guest-template"/"horizon-mod.toml",TEMPLATE,"MANIFEST_TEMPLATE",64<<10)
    for lock in ("Cargo.lock","group-Cargo.lock"):
        check_file(root/"guest-template"/"guest-lock"/lock,LOCK,"TEMPLATE_LOCK",1<<20)
    check_file(root/"upstream"/"horizon-wasm-std.wasm",STD,"SDK_STD")
    return root/"world-lab"/source

def receipt_location(root,mode,which):
    require(mode in FIXTURES and which in ("first","final"),"RECEIPT_MODE")
    return root/"world-lab"/"verified-fixture-receipts"/f"{mode}-{which}.json"
def read_receipt(path):
    try:return json.loads(read_regular(path,16<<10),object_pairs_hook=unique)
    except (ValueError,UnicodeError,OSError):raise Refusal("RECEIPT_INVALID") from None

def verify_build(root,mode,which):
    source=verify_source(root,mode)
    _,source_sha,_,historical,_=FIXTURES[mode]
    fixture=root/"upstream"/"sdk"/"tests"/"hpe-registry-probe"
    # Exact official repo commit; only previously verified SDK host laboratory
    # patches were applied, not the cargo-horizon-mod builder.
    head=subprocess.check_output(["git","-C",str(root/"upstream"/"sdk"),"rev-parse","HEAD"],text=True).strip()
    require(head==SDK,"SDK_HEAD")
    check_file(fixture/"src"/"lib.rs",source_sha,"COPIED_SOURCE",128<<10)
    check_file(fixture/"Cargo.toml",CARGO,"COPIED_CARGO",128<<10)
    check_file(fixture/"Cargo.lock",LOCK,"GUEST_LOCK",1<<20)
    check_file(fixture/"target"/"horizon-mod"/"group"/"Cargo.lock",LOCK,"GROUP_LOCK",1<<20)
    stage=fixture/"target"/"horizon-mod"
    body=read_regular(stage/"hpe_registry_probe.hmod")
    template=read_regular(root/"guest-template"/"horizon-mod.toml",64<<10)
    manifest,module=package_contents(body,template,mode,diagnose=True)
    require(manifest==read_regular(fixture/"horizon-mod.toml",64<<10),"GENERATED_MANIFEST")
    require(module==read_regular(fixture/"mod.wasm"),"GENERATED_WASM")
    artifacts=stage/"wasm32-unknown-unknown"/"horizon-wasm"
    compiled=read_regular(artifacts/"hpe_registry_probe.wasm")
    rlib_sha=file_digest(artifacts/"libhpe_registry_probe.rlib","sha512",128<<20)
    check_build_section(module,compiled,rlib_sha)
    tool_sha=file_digest(root/"target"/"debug"/"cargo-horizon-mod",limit=256<<20)
    out={"mode":mode,"source_sha256":source_sha,"package_sha256":digest(body),"manifest_sha256":digest(manifest),"wasm_sha512":digest(module,"sha512"),"compiled_sha256":digest(compiled),"rlib_sha512":rlib_sha,"sdk":SDK,"toolchain":TOOLCHAIN,"std_sha256":STD,"cargo_sha256":CARGO,"template_sha256":TEMPLATE,"lock_sha256":LOCK,"tool_binary_sha256":tool_sha}
    path=receipt_location(root,mode,which);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open("x") as f:json.dump(out,f,sort_keys=True)
    print(f"FIXTURE_VERIFIED mode={mode} pass={which} source={source_sha} package={out['package_sha256']} manifest={out['manifest_sha256']} wasm={out['wasm_sha512']} historical_match={str(out['package_sha256']==historical).lower()}",flush=True)

def validate_receipt(r,mode):
    _,source,_,_,_=FIXTURES[mode]
    fields={"mode","source_sha256","package_sha256","manifest_sha256","wasm_sha512","compiled_sha256","rlib_sha512","sdk","toolchain","std_sha256","cargo_sha256","template_sha256","lock_sha256","tool_binary_sha256"}
    require(isinstance(r,dict) and set(r)==fields,"RECEIPT_FIELDS")
    require(isinstance(r,dict) and r.get("mode")==mode and r.get("source_sha256")==source and r.get("sdk")==SDK and r.get("toolchain")==TOOLCHAIN and r.get("std_sha256")==STD and r.get("cargo_sha256")==CARGO and r.get("template_sha256")==TEMPLATE and r.get("lock_sha256")==LOCK,"RECEIPT_IDENTITY")
    for field in ("package_sha256","manifest_sha256","compiled_sha256","tool_binary_sha256"):
        require(isinstance(r.get(field),str) and re.fullmatch(r"[a-f0-9]{64}",r[field]) is not None,"RECEIPT_HEX")
    for field in ("wasm_sha512","rlib_sha512"):
        require(isinstance(r.get(field),str) and re.fullmatch(r"[a-f0-9]{128}",r[field]) is not None,"RECEIPT_HEX")

def verify_against_receipt(body,template,r,mode):
    validate_receipt(r,mode)
    mf,wasm=package_contents(body,template,mode)
    require((digest(body),digest(mf),digest(wasm,"sha512"))==(r["package_sha256"],r["manifest_sha256"],r["wasm_sha512"]),"RECEIPT_PACKAGE")
def compare_receipts(a,b,mode):
    validate_receipt(a,mode);validate_receipt(b,mode)
    # A fresh cold compile followed by a warm official re-pack of unchanged
    # verified source/tool inputs. Both package members/build identity must
    # agree byte-for-byte; only the outer ZIP bytes may legitimately differ.
    require({k:v for k,v in a.items() if k!="package_sha256"}=={k:v for k,v in b.items() if k!="package_sha256"},"REPEAT_BUILD_MEMBERS")
    return a["package_sha256"]==b["package_sha256"]
def seal(root,mode):
    verify_source(root,mode)
    first,final=[read_receipt(receipt_location(root,mode,which)) for which in ("first","final")]
    same=compare_receipts(first,final,mode)
    body=read_regular(root/"upstream"/"sdk"/"tests"/"hpe-registry-probe"/"target"/"horizon-mod"/"hpe_registry_probe.hmod")
    template=read_regular(root/"guest-template"/"horizon-mod.toml",64<<10)
    verify_against_receipt(body,template,final,mode)
    dest=root/"world-lab"/FIXTURES[mode][2]
    with dest.open("xb") as f:f.write(body)
    print(f"FIXTURE_REPEAT mode={mode} members_match=true package_match={str(same).lower()} package={final['package_sha256']}",flush=True)
def generate(root):
    template=read_regular(root/"guest-template"/"horizon-mod.toml",64<<10)
    rust=[];checks=[]
    for mode,(_,_,filename,_,constant) in FIXTURES.items():
        verify_source(root,mode)
        first,final=[read_receipt(receipt_location(root,mode,which)) for which in ("first","final")]
        compare_receipts(first,final,mode)
        verify_against_receipt(read_regular(root/"world-lab"/filename),template,final,mode)
        sha=final["package_sha256"]
        rust.append(f'pub const {constant}: &str = "{sha}";\n')
        checks.append(f"{sha}  {filename}\n")
    # Only verified locally generated package digests are permitted; compile
    # time constant in recipe-lab's optional world-wire feature; no production
    # env var, trust store, third-party pin rewrite, or default-value fallback.
    with (root/"recipe-lab"/"src"/"local_fixture_pins.generated.rs").open("x") as f:f.writelines(rust)
    with (root/"world-lab"/"verified-local-fixtures.sha256").open("x") as f:f.writelines(checks)
    print("LOCAL_FIXTURE_COMPILE_PINS_VERIFIED count=3",flush=True)
def main():
    command=sys.argv[1] if len(sys.argv)>1 else ""
    mode=sys.argv[3] if len(sys.argv)>3 else "none"
    label=mode if mode in FIXTURES else "none"
    phase=command if command in ("input","build","seal","generate") else "unknown"
    try:
        root=pathlib.Path(sys.argv[2]).resolve()
        require(command=="generate" or mode in FIXTURES,"COMMAND_INPUT")
        if command=="input":verify_source(root,mode)
        elif command=="build":
            require(sys.argv[4] in ("first","final"),"COMMAND_INPUT");verify_build(root,mode,sys.argv[4])
        elif command=="seal":seal(root,mode)
        elif command=="generate":generate(root)
        else:raise Refusal("COMMAND_INPUT")
        return 0
    except Refusal as e:
        print(f"FIXTURE_FAILED mode={label} phase={phase} code={e.code}",flush=True);return 1
    except (OSError,ValueError,TypeError,KeyError,IndexError,subprocess.SubprocessError):
        print(f"FIXTURE_FAILED mode={label} phase={phase} code=IO_OR_STRUCTURE",flush=True);return 1
if __name__=="__main__":raise SystemExit(main())

