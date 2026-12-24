"""Read selected non-audio entries by exact byte ranges from user's configured ZIP.
Never download the whole ZIP, sounds/music, .ogg, nested resourcepacks, or any
unclassified payload. CRC, local name/size and path checked on every entry."""
import pathlib,json,struct,zlib,concurrent.futures,hashlib,zipfile,io
from exact_fetch import exact_range
base=pathlib.Path(__file__).parent
d=json.loads((base/'directory.json').read_text()); rows=sorted(d['entries'],key=lambda x:x['offset'])
assert d["source"]=="https://github.com/MEDA898/voxel-resources-check/releases/download/resources/resources.zip"
assert d["size"]==415511444 and len(rows)==29520 and d["directory_offset"]==415511444-22-4014772
assert len({x["name"] for x in rows})==len(rows)
allowed={'.json','.nbt','.png','.mcmeta','.fsh','.vsh','.glsl','.txt','.cache'}
def eligible(x):
 p=x['name']
 if not p.startswith('resources/') or any(c.lower() in ('sounds','music','resourcepacks') for c in pathlib.PurePosixPath(p).parts):return False
 if p.startswith('resources/assets/minecraft/lang/') and not p.endswith(('/en_us.json','/ru_ru.json')):return False
 if p.endswith('/'):return True
 # Only documented font archives, no arbitrary nested archives.
 return pathlib.Path(p).suffix.lower() in allowed or p.startswith('resources/assets/minecraft/font/') and p.endswith(('/unifont.zip','/unifont_jp.zip','/unifont_pua.zip'))
jobs=[];curr=[]
for i,x in enumerate(rows):
 end=rows[i+1]['offset'] if i+1<len(rows) else d['directory_offset']
 assert x['offset']<end
 if eligible(x):
  if x['packed']+30>end-x['offset']:raise ValueError('bad local bound')
  curr.append((x,end))
 else:
  if curr:jobs.append(curr);curr=[]
if curr:jobs.append(curr)
total=sum(job[-1][1]-job[0][0]['offset'] for job in jobs)
assert total==24756850 and len(jobs)==16, 'known nonaudio ranges differ'
root=base/'private-resources';root.mkdir(exist_ok=False)
seen=set()
for x in rows:
 if not eligible(x):continue
 name=pathlib.PurePosixPath(x['name'])
 if any(c in ('..','.','') for c in x['name'].rstrip('/').split('/')) or name.is_absolute() or chr(92) in x['name'] or chr(0) in x['name']:raise ValueError('unsafe path')
 if not x['name'].endswith('/'):
  assert x['name'] not in seen;seen.add(x['name'])
assert len(seen)==23061
print('selected',len(seen),'exact ranges',len(jobs),'bytes',total,flush=True)
def get_range(start,end):
 return exact_range(d['source'],start,end,d['size'])
def fetch(job):
 start=job[0][0]['offset'];end=job[-1][1]
 b=get_range(start,end);count=raw=0
 for x,entry_end in job:
  assert eligible(x)
  if x['name'].endswith('/'):continue
  off=x['offset']-start
  magic,ver,flags,method,mtime,mdate,crc,packed,size,nlen,xlen=struct.unpack_from('<4s5H3L2H',b,off)
  assert magic==b'PK\x03\x04' and not flags&1 and method==x['method']
  n=b[off+30:off+30+nlen].decode('utf-8' if flags&2048 else 'cp437')
  assert n==x['name'],(n,x['name'])
  dataoff=off+30+nlen+xlen
  assert dataoff+x['packed']<=entry_end-start
  payload=b[dataoff:dataoff+x['packed']]
  assert len(payload)==x['packed'] and x['raw']<=64<<20
  if method==0:rawbytes=payload
  elif method==8:
   z=zlib.decompressobj(-15);rawbytes=z.decompress(payload,x['raw']+1)
   assert z.eof and not z.unused_data and not z.unconsumed_tail
  else:raise ValueError(f'unsupported method {method}')
  assert len(rawbytes)==x['raw'] and zlib.crc32(rawbytes)&0xffffffff==x['crc']
  if not flags&8: assert (crc,packed,size)==(x['crc'],x['packed'],x['raw'])
  if n.endswith('.zip'):
   # Only the three previously selected official font archives. Inspect
   # the nested DIRECTORY only; no nested resource extraction.
   with zipfile.ZipFile(io.BytesIO(rawbytes)) as font:
    for member in font.infolist():
     name=member.filename; parts=pathlib.PurePosixPath(name).parts
     assert not (chr(92) in name or name.startswith('/') or '..' in parts or member.flag_bits&1)
     assert member.is_dir() or pathlib.Path(name).suffix.lower() in ('.hex','.txt','.md','.json','.license') or pathlib.Path(name).name.lower() in ('license','readme','copying')

  path=root.joinpath(*pathlib.PurePosixPath(n).parts[1:]);path.parent.mkdir(parents=True,exist_ok=True)
  path.write_bytes(rawbytes);count+=1;raw+=len(rawbytes)
 return count,raw
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
 results=[]
 for result in pool.map(fetch,jobs):
  results.append(result);print('range verified',result,flush=True)
assert sum(x[0] for x in results)==23061 and sum(x[1] for x in results)==159129287
assert all(not p.suffix.lower() in ('.ogg','.mp3','.flac','.wav','.aac','.m4a') for p in root.rglob('*') if p.is_file())
manifest=json.loads((root/'horizon-resources.json').read_text())
assert manifest.get('schema')==7 and manifest.get('minecraft')=='26.3' and manifest.get('data_version')==5023
assert manifest.get('exporter_sha256')=='0091b8c47697502f9b8d26d4ea4a7316e069538ee71bceb12074ae10ba1ba104'
assert not (root/'horizon-prepare.json').exists() and not (root/'datafix-tables.json').exists()
assert set(json.loads((root/'block-behaviours.json').read_text()))=={'blocks','states','items','fluids','fire'}
digest=hashlib.sha256()
for p in sorted(x for x in root.rglob('*') if x.is_file()):
 digest.update(p.relative_to(root).as_posix().encode());digest.update(bytes([0]))
 with p.open('rb') as f: digest.update(hashlib.file_digest(f,'sha256').digest())
print("RESOURCE_NONAUDIO_MANIFEST_SHA256",digest.hexdigest())
print('PASS only selected non-audio resources',len(seen),'raw bytes',sum(x[1] for x in results),flush=True)
