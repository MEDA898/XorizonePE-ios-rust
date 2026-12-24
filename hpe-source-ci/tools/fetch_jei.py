#!/usr/bin/env python3
"""Read the exact official Registry mirror of the reviewed JEI0.4.9 package.
No author-repo fallback, index pin substitution, revoked package or audio."""
from exact_fetch import verified_write
from official_registry_fetch import INDEX_URL,JEI_ASSET_URL,JEI_ASSET_SIZE,read_official_index,read_fixed_asset,RegistryReadError
import hashlib,io,json,pathlib,re,tomllib,urllib.error,zipfile
ROOT=pathlib.Path(__file__).resolve().parents[1]/"world-lab"
INDEX=INDEX_URL
JEI_URL=JEI_ASSET_URL
JEI_NAME="jei_horizon-0.4.9.hmod"
JEI_SIZE=JEI_ASSET_SIZE
JEI_SHA="30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f"
JEI_WASM="48897c03243faddc471dae464303cf03dbb5f0cb31c224b73ab8f2e776013f600b5d0eed2ea4553d8d65e3fbab8dd327567a0cd2a43449d288415166605de6bc"
AUDIO={".ogg",".mp3",".wav",".flac",".aac",".m4a",".mid",".midi",".opus",".aiff",".jar",".zip",".hmod",".mp4",".webm"}

class Refusal(ValueError):
    def __init__(self,code,phase):
        super().__init__(code);self.code=code;self.phase=phase
    def marker(self):return f"JEI_PREFLIGHT_FAILED code={self.code} phase={self.phase}"

def require(ok,code,phase):
    if not ok:raise Refusal(code,phase)

def unique(pairs):
    out={}
    for k,v in pairs:
        require(k not in out,"DUPLICATE_FIELD","registry")
        out[k]=v
    return out

def official_registry_pin(raw):
    try: reg=json.loads(raw,object_pairs_hook=unique)
    except Refusal:raise
    except (ValueError,UnicodeError):raise Refusal("REGISTRY_JSON","registry") from None
    require(isinstance(reg,dict) and reg.get("schema")==1 and isinstance(reg.get("revoked"),list) and isinstance(reg.get("projects"),list),"INDEX_SCHEMA","registry")
    matches=[p for p in reg["projects"] if isinstance(p,dict) and p.get("id")=="jei_horizon"]
    require(len(matches)==1,"PROJECT_MISSING_OR_DUPLICATE","registry")
    project=matches[0]
    require(project.get("kind")=="mod" and project.get("source")=="https://github.com/redere1234/jei-horizon" and isinstance(project.get("versions"),list),"PROJECT_PROVENANCE","registry")
    versions=[v for v in project["versions"] if isinstance(v,dict) and v.get("version")=="0.4.9"]
    require(len(versions)==1,"VERSION_MISSING_OR_DUPLICATE","registry")
    v=versions[0];f=v.get("file")
    require(isinstance(f,dict) and f.get("sha256")==JEI_SHA,"PUBLISHED_HASH_CHANGED","registry")
    require(v.get("api")=="0.2" and v.get("game")=="26.3","VERSION_API_GAME","registry")
    # Keep the previous conservative preflight revocation refusal; SDK will
    # ALSO parse the index and verify revocation, key, signature and manifest.
    for rev in reg["revoked"]:
        require(isinstance(rev,dict),"REVOCATION_LIST","registry")
        serial=json.dumps(rev)
        require(not(JEI_SHA in serial or "jei_horizon" in serial),"PUBLISHED_REVOKED","registry")
    require(f.get("url")==JEI_URL and f.get("name")==JEI_NAME,"PUBLISHED_URL","registry")
    # Structural key/signature pairing is mandatory here; actual signature
    # verification remains in the pinned SDK index::check_file during the
    # full lab. For this exact prior reviewed unsigned JEI release, both must
    # be absent; unexpected signature/key requires review, not a bypass.
    key=project.get("key");signature=f.get("signature")
    require((key is None)==(signature is None),"PUBLISHED_SIGNATURE_PAIR","registry")
    require(key is None and signature is None,"PUBLISHED_SIGNATURE_CHANGED","registry")
    require(type(f.get("size")) is int and f["size"]==JEI_SIZE,"PUBLISHED_SIZE","registry")
    return reg

def verify_published_package(body):
    require(len(body)==JEI_SIZE,"PACKAGE_SIZE","package")
    require(hashlib.sha256(body).hexdigest()==JEI_SHA,"PACKAGE_SHA","package")
    try:
        with zipfile.ZipFile(io.BytesIO(body)) as z:
            names=z.namelist()
            require(len(names)==110 and len(set(names))==110,"PACKAGE_LAYOUT","package")
            for item in z.infolist():
                n=item.filename;p=pathlib.PurePosixPath(n)
                require(bool(n) and chr(92) not in n and chr(0) not in n and not p.is_absolute() and not any(x in (".","..","") for x in n.rstrip("/").split("/")) and not item.flag_bits&1 and ((item.external_attr>>16)&0o170000)!=0o120000,"UNSAFE_PACKAGE_ENTRY","package")
                require(not any(x.lower() in ("sounds","music","resourcepacks") for x in p.parts) and p.suffix.lower() not in AUDIO,"AUDIO_OR_NESTED_ENTRY","package")
            mod=z.getinfo("mod.wasm");mf=z.getinfo("horizon-mod.toml")
            require(8<=mod.file_size<=32<<20 and 0<mf.file_size<=64<<10,"INNER_BOUNDS","package")
            raw=z.read(mod)
            require(raw[:8]==b"\x00asm\x01\x00\x00\x00" and hashlib.sha512(raw).hexdigest()==JEI_WASM,"INNER_WASM_SHA","package")
            manifest=tomllib.loads(z.read(mf).decode("utf-8"))
            require(manifest.get("id")=="jei_horizon" and manifest.get("version")=="0.4.9" and manifest.get("api")=="0.2" and isinstance(manifest.get("wasm"),dict) and manifest["wasm"].get("sha512")==JEI_WASM,"INNER_MANIFEST_IDENTITY","package")
    except Refusal:raise
    except (zipfile.BadZipFile,ValueError,KeyError,OSError,UnicodeError):raise Refusal("PACKAGE_STRUCTURE","package") from None

def main():
    try:
        try:raw=read_official_index()
        except RegistryReadError as e:raise Refusal(e.code,"registry_read") from None
        index=official_registry_pin(raw)
        print(f"REGISTRY_INDEX_SHAPE schema=1 projects={len(index['projects'])} revoked={len(index['revoked'])}",flush=True)
        print(f"JEI_REGISTRY_PIN_VERIFIED bytes={JEI_SIZE} sha256={JEI_SHA}",flush=True)
        try:body=read_fixed_asset()
        except RegistryReadError as e:raise Refusal(e.code,"package_read") from None
        verify_published_package(body)
        verified_write(ROOT/"jei.hmod",body,JEI_SHA)
        (ROOT/"official-registry.json").write_bytes(raw)
        print(f"JEI_PACKAGE_VERIFIED bytes={JEI_SIZE} sha256={JEI_SHA} wasm_sha512={JEI_WASM}",flush=True)
        print("EXACT_PUBLISHED_JEI_VERIFIED_FOR_DIAGNOSTIC",flush=True)
        return 0
    except Refusal as e:
        print(e.marker(),flush=True);return 1
    except (OSError,ValueError,TypeError,KeyError):
        print("JEI_PREFLIGHT_FAILED code=UNEXPECTED_STRUCTURE phase=complete",flush=True);return 1
if __name__=="__main__":
    raise SystemExit(main())

