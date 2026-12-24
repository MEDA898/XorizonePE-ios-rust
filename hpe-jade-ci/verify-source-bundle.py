#!/usr/bin/env python3
"""Verify exact source-only ZIP prior to any compilation; no guest/resource payloads."""
import hashlib,pathlib,sys,zipfile,stat,re
p=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);assert p.stat().st_size==387586 and hashlib.sha256(p.read_bytes()).hexdigest()=="f116555584413e77adc5e0b6f275b4994ec95406d63ccf152ac3ab1875f28cea","SOURCE_BUNDLE_PIN";assert not out.exists();out.mkdir()
with zipfile.ZipFile(p) as z:
 entries=z.infolist();assert len(entries)==99 and len({i.filename for i in entries})==99 and z.testzip() is None,"SOURCE_BUNDLE_ENTRIES";assert sum(i.file_size for i in entries)<=8<<20
 for i in entries:
  name=pathlib.PurePosixPath(i.filename);assert not name.is_absolute() and all(x not in ('','.','..') for x in name.parts) and i.file_size<=2<<20 and ((i.external_attr>>16)&0o170000)==stat.S_IFREG and not i.flag_bits&1;assert name.suffix in ('.rs','.patch','.toml','.lock','.txt','.md','.py','.sh','.c','.conf','.json','.yml') and not any(x.lower() in ('music','sounds','resourcepacks') for x in name.parts)
 manifest={}
 for line in z.read('SOURCE-SHA256SUMS.txt').decode().splitlines():
  h,n=line.split('  ',1);assert re.fullmatch('[0-9a-f]{64}',h) and n not in manifest;manifest[n]=h
 assert set(manifest)==set(z.namelist())-{'SOURCE-SHA256SUMS.txt'};assert all(hashlib.sha256(z.read(n)).hexdigest()==h for n,h in manifest.items())
 for i in entries:
  target=out.joinpath(*pathlib.PurePosixPath(i.filename).parts);target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(z.read(i))
print('HPE_SOURCE_ONLY_BUNDLE_VERIFIED entries=99 sha256=f116555584413e77adc5e0b6f275b4994ec95406d63ccf152ac3ab1875f28cea')
