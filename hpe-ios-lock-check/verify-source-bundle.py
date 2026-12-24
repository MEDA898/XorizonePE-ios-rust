from pathlib import Path,PurePosixPath
import hashlib,re,sys,stat,zipfile
p,out=map(Path,sys.argv[1:]);assert p.stat().st_size==397932 and hashlib.sha256(p.read_bytes()).hexdigest()=="cc8242ed5bcad2a214a20d54415e6f8e6fcd986bf9a09092e6fc118270c09f2c" and not out.exists()
out.mkdir(mode=0o700)
with zipfile.ZipFile(p) as z:
 entries=z.infolist();assert len(entries)==69 and len({i.filename for i in entries})==69 and z.testzip() is None and sum(i.file_size for i in entries)<=8<<20
 manifest={}
 for line in z.read('SOURCE-SHA256SUMS.txt').decode('utf-8').splitlines():
  h,n=line.split('  ',1);assert re.fullmatch('[a-f0-9]{64}',h) and n not in manifest;manifest[n]=h
 assert set(manifest)==set(z.namelist())-{'SOURCE-SHA256SUMS.txt'}
 for i in entries:
  name=PurePosixPath(i.filename);assert not name.is_absolute() and all(x not in ('','.','..') for x in name.parts) and i.file_size<=2<<20 and ((i.external_attr>>16)&0o170000)==stat.S_IFREG and not i.flag_bits&1
  assert (name.suffix in ('.rs','.patch','.toml','.lock','.txt','.md','.py','.sh','.json','.inc','.sha256') or name.name in ('LICENSE','SHA256SUMS')) and not any(x.lower() in ('music','sounds','resourcepacks','__pycache__') for x in name.parts)
  data=z.read(i);data.decode('utf-8')
  if i.filename!='SOURCE-SHA256SUMS.txt':assert hashlib.sha256(data).hexdigest()==manifest[i.filename]
  target=out.joinpath(*name.parts);target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data)
print('HPE_IOS_LOCK_SOURCE_BUNDLE_VERIFIED entries=69 sha256=cc8242ed5bcad2a214a20d54415e6f8e6fcd986bf9a09092e6fc118270c09f2c')
