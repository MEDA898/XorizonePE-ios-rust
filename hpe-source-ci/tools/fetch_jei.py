#!/usr/bin/env python3
"""Fetch exact, previously reviewed published non-audio JEI package. Strictly diagnostic."""
from exact_fetch import read_bounded,verified_write
import json, io, zipfile, hashlib, pathlib, urllib.parse
root=pathlib.Path(__file__).resolve().parents[1]/"world-lab"
index_url="https://horizon-rust.github.io/horizon-mods/index.json"
expected="30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f"
wasm_sha="48897c03243faddc471dae464303cf03dbb5f0cb31c224b73ab8f2e776013f600b5d0eed2ea4553d8d65e3fbab8dd327567a0cd2a43449d288415166605de6bc"
raw=read_bounded(index_url,4<<20)
reg=json.loads(raw)
if reg.get("schema")!=1 or not isinstance(reg.get("revoked"),list): raise ValueError("registry schema/revocation unknown")
matches=[p for p in reg["projects"] if p.get("id")=="jei_horizon"]
if len(matches)!=1: raise ValueError("exact official project missing")
versions=[v for v in matches[0]["versions"] if v.get("version")=="0.4.9" and v.get("file",{}).get("sha256")==expected]
if len(versions)!=1: raise ValueError("published JEI pin changed or removed; do not silently repin")
# The SDK itself runs Index::parse / index::check_file before instantiating the
# guest. Here, also reject matching records in the official revocation list.
for rev in reg["revoked"]:
    serial=json.dumps(rev)
    if expected in serial or "jei_horizon" in serial: raise ValueError("JEI revocation requires review")
f=versions[0]["file"]; url=urllib.parse.urlsplit(f["url"])
if url.scheme!="https" or url.netloc!="github.com" or not url.path.lower().startswith("/redere1234/jei-horizon/releases/download/") or not url.path.endswith(".hmod") or url.query or url.fragment:
    raise ValueError("unexpected published JEI package URL; review required")
body=read_bounded(f["url"],32<<20)
if hashlib.sha256(body).hexdigest()!=expected: raise ValueError("published package digest mismatch")
with zipfile.ZipFile(io.BytesIO(body)) as z:
    names=z.namelist()
    if len(names)!=110 or len(set(names))!=110: raise ValueError("package entry layout changed")
    for item in z.infolist():
        n=item.filename;p=pathlib.PurePosixPath(n)
        if not n or "\\" in n or p.is_absolute() or any(x in ("..",".","") for x in n.rstrip("/").split("/")) or item.flag_bits&1 or ((item.external_attr>>16)&0o170000)==0o120000:
            raise ValueError("unsafe JEI entry")
        if any(x in ("sounds","music","resourcepacks") for x in p.parts) or p.suffix.lower() in {".ogg",".mp3",".wav",".flac",".aac",".m4a",".mid",".midi",".opus",".aiff",".jar",".zip",".hmod",".mp4",".webm"}:
            raise ValueError("nonreviewed nested or audio/video entry")
    mod=z.getinfo("mod.wasm")
    if mod.file_size>32<<20 or hashlib.sha512(z.read(mod)).hexdigest()!=wasm_sha: raise ValueError("WASM digest mismatch")
verified_write(root/"jei.hmod",body,expected)
(root/"official-registry.json").write_bytes(raw)
print("EXACT_PUBLISHED_JEI_VERIFIED_FOR_DIAGNOSTIC")

