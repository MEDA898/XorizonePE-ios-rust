from pathlib import Path,PurePosixPath
import hashlib,re,sys,stat,zipfile
p,out=map(Path,sys.argv[1:]);assert p.stat().st_size==388894 and hashlib.sha256(p.read_bytes()).hexdigest()=="a03541eda6269789fe6c3cca9b54f0893e8d6f42d1cb7977ef81129e05edf939" and not out.exists()
out.mkdir(mode=0o700)
with zipfile.ZipFile(p) as z:
 entries=z.infolist();assert len(entries)==66 and len({i.filename for i in entries})==66 and z.testzip() is None and sum(i.file_size for i in entries)<=8<<20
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
print('HPE_IOS_LOCK_SOURCE_BUNDLE_VERIFIED entries=66 sha256=a03541eda6269789fe6c3cca9b54f0893e8d6f42d1cb7977ef81129e05edf939')
