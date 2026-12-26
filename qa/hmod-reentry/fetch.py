"""Fresh bounded official feed capture, never a historical registry pin.
JSON before native verification is an untrusted routing/admission hint only.
The exact game performs the real official signature, monotonic roles, index
hash, original version/size/revocation checks before any test Play or install.
"""
from pathlib import Path
import base64,datetime,hashlib,json,os,re,shutil,sys,tempfile,time,urllib.error,urllib.parse,urllib.request,zipfile
HOST='dl.playhorizon.dev';DIST=f'https://{HOST}/dist/';INDEX_BASE=f'https://{HOST}/mods/objects/'
GITHUB='https://github.com/horizon-rust/horizon-mods/releases/download/'
BASE=f'https://{HOST}/mods/{{tag}}/{{file}}'
ARCH={
 'jade_horizon':('0.1.4',3394322,'d6b2738f4410564941aff263f8f552b2fa22805f3bb45051a0bb5a5da84520ad','jade-0.1.4.hmod'),
 'jei_horizon':('0.4.9',3866586,'30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f','jei.hmod'),
 'gearbox_waila':('0.1.1',3210168,'53b5b8fe0e52a6f57b424a4178cd8560ecc28eed7decd149b75403c3730774ad','waila-0.1.1.hmod')}
HEX=r'[0-9a-f]{64}';MAX_AGE=86400
class PublicRefused(ValueError):pass
def require(ok,why):
 if not ok:raise PublicRefused(why)
def digest(b):return hashlib.sha256(b).hexdigest()
def pairs(values):
 out={}
 for k,v in values:require(k not in out,'duplicate JSON field');out[k]=v
 return out
def load(raw):return json.loads(raw,object_pairs_hook=pairs)
def parsed_time(value):
 require(isinstance(value,str),'missing publisher timestamp')
 t=datetime.datetime.fromisoformat(value.replace('Z','+00:00'));require(t.tzinfo is not None,'missing timezone')
 return t.timestamp()
def age_ok(body,now):
 ts=parsed_time(body.get('issued_at'));require(-60<=now-ts<=MAX_AGE,'publisher pointer age outside QA window')
 if body.get('expires_at') is not None:require(parsed_time(body['expires_at'])>now,'publisher pointer expired')
def envelope(raw,role):
 x=load(raw);require(isinstance(x.get('signatures'),list) and 1<=len(x['signatures'])<=16,'signature list bound')
 j=load(base64.b64decode(x['payload'],validate=True))
 require(j['role']==role and j['format']==2 and type(j['epoch']) is int and 1<=j['epoch']<=64 and type(j['seq']) is int and j['seq']>=0,'untrusted envelope shape')
 return j
def pins(body,now):
 age_ok(body,now);p=body['index'];h=p['sha256'];n=p['size']
 require(isinstance(h,str) and re.fullmatch(HEX,h) and type(n) is int and 0<n<=16*1024*1024,'untrusted index object bound')
 require(body['bases']==[BASE],'unreviewed registry source origin')
 return h,n
def eligible_current(index):
 require(index.get('schema')==1 and isinstance(index.get('projects'),list) and isinstance(index.get('revoked'),list),'index shape')
 for id,(v,n,h,_) in ARCH.items():
  p=[x for x in index['projects'] if isinstance(x,dict) and x.get('id')==id];require(len(p)==1,'approved project unavailable/ambiguous: '+id);p=p[0]
  require(p.get('kind')=='mod' and isinstance(p.get('versions'),list),'approved project type changed: '+id)
  rev=index['revoked'];require(not any(isinstance(x,dict) and (x.get('sha256')==h or (x.get('id')==id and x.get('sha256') is None)) for x in rev),'approved original revoked: '+id)
  # Normal game chooser uses first compatible version. A different compatible
  # release is not implicitly approved even if historical v remains in index.
  current=None
  for x in p['versions']:
   if not isinstance(x,dict):continue
   f=x.get('file',{});fh=f.get('sha256')
   if x.get('game')!='26.3' or x.get('api')!='0.2' or x.get('api_level') is not None or x.get('requires',[]) or not isinstance(f.get('size'),int) or not 0<f['size']<=32*1024*1024 or not str(f.get('name','')).endswith('.hmod') or any(isinstance(r,dict) and (r.get('sha256')==fh or (r.get('id')==id and r.get('sha256') is None)) for r in rev):continue
   current=x;break
  require(current is not None,'approved compatible original missing: '+id);f=current['file']
  name=f'{id}-{v}.hmod';require(current['version']==v and f.get('sha256')==h and f.get('size')==n and f.get('name')==name and f.get('url')==GITHUB+f'{id}-{v}/{name}','approved current original version/identity changed: '+id)
 return True
def safe(url,asset):
 p=urllib.parse.urlsplit(url)
 require(p.scheme=='https' and p.port in (None,443) and not p.username and not p.password and not p.fragment,'unapproved transport')
 if asset:require(p.hostname in {'github.com','objects.githubusercontent.com','release-assets.githubusercontent.com'},'unapproved exact package host')
 else:require(p.hostname==HOST and not p.query and (re.fullmatch(r'/dist/(registry\.json|releases\.json|roles-[0-9]+\.json)',p.path) or re.fullmatch(r'/mods/objects/'+HEX,p.path)),'unapproved bounded metadata path')
class Redirect(urllib.request.HTTPRedirectHandler):
 def redirect_request(self,r,fp,code,msg,headers,url):
  safe(url,True);return super().redirect_request(r,fp,code,msg,headers,url)
class NoRedirect(urllib.request.HTTPRedirectHandler):
 def redirect_request(self,*a):raise ValueError('metadata redirect refused')
def get(url,cap,asset=False,absent=False):
 safe(url,asset);op=urllib.request.build_opener(urllib.request.ProxyHandler({}),Redirect() if asset else NoRedirect())
 req=urllib.request.Request(url,headers={'Accept-Encoding':'identity','Cache-Control':'no-cache','Pragma':'no-cache','User-Agent':'Horizon-PE-verified-native-QA/2'})
 try:
  with op.open(req,timeout=60)as resp:
   require(resp.status==200 and resp.headers.get('Content-Encoding','identity')=='identity','unexpected transport')
   raw=resp.read(cap+1)
 except urllib.error.HTTPError as e:
  if absent and e.code==404:return None
  raise
 require(0<len(raw)<=cap,'payload bound');return raw
def cap_feed():
 # Check two exact reads around the immutable object; bounded retry only for
 # legitimate publisher rotation, never use a prior snapshot as a fallback.
 for attempt in range(2):
  roles={}
  for epoch in range(2,65):
   name=f'roles-{epoch}.json';raw=get(DIST+name,65536,absent=True)
   if raw is None:break
   roles[name]=raw
  else:raise ValueError('roles chain exceeds QA bound')
  reg=get(DIST+'registry.json',4*1024*1024);rel=get(DIST+'releases.json',4*1024*1024)
  body=envelope(reg,'registry');relbody=envelope(rel,'releases')
  require(body['epoch']==relbody['epoch']==len(roles)+1,'current role epoch mismatch')
  h,n=pins(body,time.time());index=get(INDEX_BASE+h,n)
  require(len(index)==n and digest(index)==h,'index object digest mismatch')
  eligible_current(load(index))
  after_reg=get(DIST+'registry.json',4*1024*1024);after_rel=get(DIST+'releases.json',4*1024*1024);tip=get(DIST+f'roles-{len(roles)+2}.json',65536,absent=True)
  if reg!=after_reg or rel!=after_rel or tip is not None:continue
  # This is NOT a cryptographic authorization; actual game native verifier must attest it.
  result={'epoch':body['epoch'],'seq':body['seq'],'index_sha256':h,'registry_sha256':digest(reg),'captured_unix':int(time.time()),'state':'UNTRUSTED_LIVE_CAPTURE'}
  return ({'registry.json':reg,'releases.json':rel,h:index}|roles,result)
 raise ValueError('publisher rotated twice during capture; stop without old metadata')
def write(root,n,b):
 require('/' not in n and '\\' not in n,'unsafe capture filename');p=root/n;p.write_bytes(b);p.chmod(0o400)
def asset_pack(out):
 out.mkdir(mode=0o700,exist_ok=False)
 for id,(v,n,h,name) in ARCH.items():
  raw=get(GITHUB+f'{id}-{v}/{id}-{v}.hmod',n,asset=True)
  require(len(raw)==n and digest(raw)==h,'immutable approved mod bytes changed: '+id);write(out,name,raw)
  with zipfile.ZipFile(out/name)as z:
   bad={'.mp3','.aac','.ogg','.oga','.opus','.mid','.midi','.m4a','.wav','.flac','.mp4','.webm','.mov'}
   require(not any(Path(x).suffix.lower() in bad for x in z.namelist()),'unexpected media in approved original')
  print('VERIFIED_IMMUTABLE_PACKAGE_PIN',id,v,n,h,flush=True)
 out.chmod(0o500)
def capture(out,prior=None,assets=None):
 raw,receipt=cap_feed()
 if prior:
  p=load((prior/'capture.json').read_bytes());now=(receipt['epoch'],receipt['seq']);old=(p['epoch'],p['seq'])
  require(now>=old and (now!=old or p['registry_sha256']==receipt['registry_sha256']),'live pointer rolled back or equivocated after preflight')
 out.mkdir(mode=0o700,exist_ok=False)
 for n,b in raw.items():write(out,n,b)
 if assets:
  for id,(_,n,h,name) in ARCH.items():
   b=(assets/name).read_bytes();require(len(b)==n and digest(b)==h,'prepared package pin changed');write(out,name,b)
 write(out,'capture.json',json.dumps(receipt,sort_keys=True).encode()+b'\n')
 out.chmod(0o500)
 print('LIVE_POINTER_CAPTURED_NOT_YET_SIGNATURE_VERIFIED',receipt['epoch'],receipt['seq'],receipt['index_sha256'],flush=True)
def main():
 op=sys.argv[1]
 if op=='early':
  root=Path(sys.argv[2]);root.mkdir(mode=0o700,exist_ok=False);capture(root/'preflight');asset_pack(root/'packages')
 elif op=='entry':
  root=Path(sys.argv[2]);capture(Path(sys.argv[3]),root/'preflight',root/'packages')
 else:raise ValueError('unsupported fresh capture operation')
if __name__=='__main__':
 try:main()
 except (OSError,ValueError,TypeError,KeyError,urllib.error.URLError,zipfile.BadZipFile) as e:
  # No upstream data or arbitrary URL is included in the exported receipt.
  print('PUBLIC_CURRENT_CATALOG_REFUSED',str(e) if isinstance(e,PublicRefused) else type(e).__name__,flush=True);raise SystemExit(4) from None
