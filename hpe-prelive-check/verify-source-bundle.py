#!/usr/bin/env python3
"""Verify exact public source-only bundle before running one native check."""
import hashlib,pathlib,sys,zipfile,stat,re
p=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2])
assert p.stat().st_size==534510 and hashlib.sha256(p.read_bytes()).hexdigest()=="c77db940b515127307490f96bf2081e15b1a4db90e58d771c75a3be20986cb44","SOURCE_BUNDLE_PIN"
assert not out.exists();out.mkdir()
with zipfile.ZipFile(p) as z:
 entries=z.infolist();assert len(entries)==140 and len({i.filename for i in entries})==140 and z.testzip() is None,"SOURCE_BUNDLE_ENTRIES"
 assert sum(i.file_size for i in entries)<=8<<20
 for i in entries:
  name=pathlib.PurePosixPath(i.filename)
  assert not name.is_absolute() and all(x not in ('','.','..') for x in name.parts) and i.file_size<=2<<20 and ((i.external_attr>>16)&0o170000)==stat.S_IFREG and not i.flag_bits&1
  assert (name.suffix in ('.rs','.patch','.toml','.lock','.txt','.md','.py','.sh','.json','.inc','.sha256','.c') or name.name=="LICENSE") and not any(x.lower() in ('music','sounds','resourcepacks') for x in name.parts)
 manifest={}
 for line in z.read('SOURCE-SHA256SUMS.txt').decode("utf-8").splitlines():
  h,n=line.split("  ",1);assert re.fullmatch("[0-9a-f]{64}",h) and n not in manifest;manifest[n]=h
 assert set(manifest)==set(z.namelist())-{'SOURCE-SHA256SUMS.txt'}
 for i in entries:
  data=z.read(i);data.decode("utf-8")
  if i.filename!="SOURCE-SHA256SUMS.txt":assert hashlib.sha256(data).hexdigest()==manifest[i.filename]
  target=out.joinpath(*pathlib.PurePosixPath(i.filename).parts);target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data)
print("HPE_NATIVE_TYPECHECK_SOURCE_BUNDLE_VERIFIED entries=140 sha256=c77db940b515127307490f96bf2081e15b1a4db90e58d771c75a3be20986cb44")
