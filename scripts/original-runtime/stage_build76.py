"""Release-style internal Build 76: additive, strictly pinned atomic source stages."""
from pathlib import Path
import hashlib,json,subprocess,sys,tempfile
import stage_build75 as old
HERE=Path(__file__).resolve().parent
Q=HERE/'storage76'
BASE='963121f84360cc6fc3889a280df7a4af48d13251'
MANIFEST_SHA='93618b965fe93a019e3da938a327609229e88827a88fa6486a12753cfc77fda8'
E='engine';S='sdk';H='host'
def need(ok,msg):
 if not ok:raise SystemExit('STOP Build76: '+str(msg))
def sha(p):return old.sha(p)
def digest(b):return hashlib.sha256(b).hexdigest()
def bundle():
 p=Q/'atomic-source.json';need(sha(p)==MANIFEST_SHA,'atomic manifest');m=json.loads(p.read_bytes())
 need(m['base']==BASE and m['internal_test_build']==76 and m['iphone_verified'] is False,'base/build')
 for n,h in m['component_manifests'].items():need(sha(Q/n)==h,n)
 early,cold,storage=[json.loads((Q/n).read_bytes()) for n in ('early-exit-source.json','cold-watchdog-source.json','PINNED-DELTA.json')]
 need(cold['requires_early_exit_source_sha256']==sha(Q/'early-exit-source.json'),'early/cold ordering')
 need(early['base_release']==cold['base_release']==storage['base']==BASE,'individual base')
 seq=m['phases'];need([(x['tree'],x['patch']) for x in seq]==[(E,'early-exit-engine.patch'),(S,'early-exit-sdk.patch'),(E,'cold-watchdog-engine.patch'),(H,'storage-host.patch'),(E,'storage-engine.patch')],'phase order')
 for ph in seq:
  need(sha(Q/ph['patch'])==ph['sha256'],ph['patch']);old.prior_stage.allowed_rows(ph['files'])
 for ph,comp,tr in [(seq[0],early,E),(seq[1],early,S),(seq[2],cold,E)]:
  need(ph['files']==comp[tr+'_changes'] and ph['sha256']==comp[tr+'_patch_sha256'],'component metadata')
 for ph in seq[3:]:
  tr=ph['tree'];orig={k.split('/',1)[1]:v for k,v in storage['files'].items() if k.startswith(tr+'/')}
  need(orig.keys()==ph['files'].keys(),'storage scope')
  for n,row in orig.items():
   if n not in {k for a in seq[:3] if a['tree']==tr for k in a['files']}:need(row==ph['files'][n],'storage-only row '+n)
 return m
def receipt(m,prev):
 d={E:dict(prev['engine_files']),S:dict(prev['sdk_files']),H:{}}
 for ph in m['phases']:
  a=d[ph['tree']]
  for n,r in ph['files'].items():
   if n in a:need(a[n]==r['before'],'prior ancestry '+n)
   a[n]=r['after']
 return {'schema':1,'internal_test_build':76,'base_commit':BASE,'manifest_sha256':MANIFEST_SHA,'build75_receipt_sha256':digest(old.enc(prev)),'engine_files':d[E],'sdk_files':d[S],'host_files':d[H],'engine_lock_sha256':prev['engine_lock_sha256'],'original_guest_layout':prev['original_guest_layout'],'official_std_sha256':prev['official_std_sha256'],'winit':prev['winit'],'iphone_verified':False}
def check(tree,rows):
 for n,h in rows.items():
  p=old.rootpath(tree,n)
  if h is None:need(not p.exists() and not p.is_symlink(),'unexpected existing '+n)
  else:need(p.is_file() and sha(p)==h,'exact source mismatch '+n)
def apply(tree,ph,reverse=False):
 f=Q/ph['patch'];need(sha(f)==ph['sha256'],f.name)
 rows=ph['files'];names=[]
 for line in old.git(tree,'apply','--numstat',str(f)).splitlines():
  a,b,n=line.split('\t',2);need(a.isdigit() and b.isdigit() and n not in names,'unexpected numstat');names.append(n)
 need(set(names)==set(rows),'unreviewed paths')
 a,b=('after','before') if reverse else ('before','after')
 check(tree,{n:r[a] for n,r in rows.items()})
 for cmd in [['--check'],[]]:
  subprocess.run(['git','-C',str(tree),'apply','--whitespace=nowarn',*(['-R'] if reverse else []),*cmd,str(f)],check=True)
 check(tree,{n:r[b] for n,r in rows.items()})
def replay(m,trees):
 # Redo all five, including prior phases on shared files, using exact reverse + forward
 # round trip. B75 separately reconstructs all official/prior SDK bytes from its pinned Git.
 with tempfile.TemporaryDirectory(prefix='hpe76-proof-') as name:
  base=Path(name);tmp={}
  for tr in (E,S,H):
   t=base/tr;t.mkdir();tmp[tr]=t;subprocess.run(['git','-C',str(t),'init','-q'],check=True)
   for n in {n for a in m['phases'] if a['tree']==tr for n in a['files']}:
    f=old.rootpath(t,n);f.parent.mkdir(parents=True,exist_ok=True);f.write_bytes(old.rootpath(trees[tr],n).read_bytes())
  for ph in reversed(m['phases']):apply(tmp[ph['tree']],ph,True)
  for ph in m['phases']:apply(tmp[ph['tree']],ph)
def run(mode,engine,sr,rr,b75r,meta,ours):
 m=bundle();b,p0=old.bundle();prev=old.expected_receipt(b,p0);new=receipt(m,prev)
 host=engine.parent;sdk=host/'hpe-sdk';trees={E:engine,S:sdk,H:host};lock=json.loads((HERE/'production-lock.json').read_bytes())
 need(lock['build76_source_manifest_sha256']==MANIFEST_SHA and lock['build76_stage_receipt_sha256']==digest(old.enc(new)) and lock['build75_parent_commit']==BASE,'lock/expected receipt')
 if mode=='apply':
  old.verify(engine,sr,rr,b75r,meta,b,p0)
  need(not ours.exists() and not ours.is_relative_to(host),'invalid fresh receipt path')
  for ph in m['phases']:apply(trees[ph['tree']],ph)
  ours.write_bytes(old.enc(new))
 need(ours.is_file() and not ours.is_symlink() and ours.read_bytes()==old.enc(new),'final receipt')
 old.prior_stage.base(engine,sdk,p0,sr)
 need(rr.read_bytes()==old.enc(old.prior_stage.expected_receipt(p0)) and sha(rr)==b['prior_reentry_receipt_sha256'],'prior exact B74 receipt')
 need(b75r.read_bytes()==old.enc(prev) and sha(b75r)==lock['build75_stage_receipt_sha256'],'prior exact B75 receipt')
 for tr,key in ((H,'host_files'),(E,'engine_files'),(S,'sdk_files')):check(trees[tr],new[key])
 old.prior_stage.feature(engine,sdk);need(sha(engine/'Cargo.lock')==old.prior_stage.LOCK,'engine lock')
 old.replay(sdk,b,p0,sr);old.verify_winit(meta,b)
 replay(m,trees)
 print('HPE_BUILD76_EXACT_ATOMIC_SOURCES_PASS engine=%d sdk=%d host=%d iphone_verified=false'%(len(new['engine_files']),len(new['sdk_files']),len(new['host_files'])))
if __name__=='__main__':
 need(len(sys.argv)==8 and sys.argv[1] in ('apply','verify'),'expected apply|verify engine sdk_receipt reentry_receipt b75_receipt target_metadata b76_receipt')
 raw=Path(sys.argv[-1]);need(raw.is_absolute() and not raw.is_symlink(),'invalid receipt path')
 run(sys.argv[1],*[Path(x).resolve() for x in sys.argv[2:]])
