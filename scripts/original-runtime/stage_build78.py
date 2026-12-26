"""Reviewed additive legacy generated-cache recovery, preserving the Build76 graph."""
from pathlib import Path
import json,sys,tempfile,subprocess
import stage_build76 as prev
HERE=Path(__file__).resolve().parent
Q=HERE/'storage78'
BASE='99d279f50127da4836da35f3eb2452b34378b0dd'
MANIFEST_SHA='8c13c0af190086cacb17e8e8df6b8b40d7180a1d0328b57fa239d29e2aa3241e'
N='ios/hpe_storage_v1.c'
need=prev.need
sha=prev.sha
def bundle():
 p=Q/'legacy-cache-source.json';need(sha(p)==MANIFEST_SHA,'B78 manifest')
 m=json.loads(p.read_bytes());need(m['schema']==1 and m['base_commit']==BASE and m['internal_test_build']==78 and m['iphone_verified'] is False,'B78 identity')
 need(m['previous_build76_source_manifest_sha256']==prev.MANIFEST_SHA and set(m['files'])=={N},'B78 scope')
 need(sha(Q/'legacy-cache-recovery.patch')==m['patch_sha256'],'B78 patch')
 b=prev.bundle();old,p0=prev.old.bundle();oldr=prev.old.expected_receipt(old,p0);r76=prev.receipt(b,oldr)
 need(m['files'][N]['before']==r76['host_files'][N],'exact B76 preimage')
 return m,b,old,p0,oldr,r76
def receipt(m,r76):
 host=dict(r76['host_files']);host[N]=m['files'][N]['after']
 return {'schema':1,'internal_test_build':78,'base_commit':BASE,'manifest_sha256':MANIFEST_SHA,'build76_receipt_sha256':prev.digest(prev.old.enc(r76)),'host_files':host,'iphone_verified':False}
def apply(host,m,reverse=False):
 f=Q/'legacy-cache-recovery.patch';need(sha(f)==m['patch_sha256'],'B78 patch changed')
 row=m['files'][N];a,b=('after','before') if reverse else ('before','after')
 prev.check(host,{N:row[a]})
 n=prev.old.git(host,'apply','--numstat',str(f)).splitlines();need(len(n)==1 and n[0].split('\t')[-1]==N,'unreviewed paths')
 for flags in [['--check'],[]]:subprocess.run(['git','-C',str(host),'apply','--whitespace=nowarn',*(['-R'] if reverse else []),*flags,str(f)],check=True)
 prev.check(host,{N:row[b]})
def replay(m,b,r76,engine,sdk,host):
 # Reconstruct the exact pre-B78 host before independently replaying every B76 layer.
 with tempfile.TemporaryDirectory(prefix='hpe78-proof-') as name:
  h=Path(name);subprocess.run(['git','-C',str(h),'init','-q'],check=True)
  for n in r76['host_files']:
   p=prev.old.rootpath(h,n);p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(prev.old.rootpath(host,n).read_bytes())
  apply(h,m,True);prev.check(h,r76['host_files'])
  prev.replay(b,{'engine':engine,'sdk':sdk,'host':h})
  apply(h,m);prev.check(h,receipt(m,r76)['host_files'])
def run(mode,engine,sr,rr,b75r,meta,b76r,ours):
 m,b,old,p0,r75,r76=bundle();r78=receipt(m,r76);host=engine.parent;sdk=host/'hpe-sdk'
 lock=json.loads((HERE/'production-lock.json').read_bytes());need(lock['build77_parent_commit']==BASE and lock['build78_source_manifest_sha256']==MANIFEST_SHA and lock['build78_stage_receipt_sha256']==prev.digest(prev.old.enc(r78)),'B78 reviewed receipt')
 if mode=='apply':
  prev.run('verify',engine,sr,rr,b75r,meta,b76r)
  need(not ours.exists() and not ours.is_relative_to(host),'invalid fresh B78 receipt path')
  apply(host,m);ours.write_bytes(prev.old.enc(r78))
 need(ours.is_file() and not ours.is_symlink() and ours.read_bytes()==prev.old.enc(r78),'B78 receipt mismatch')
 need(b76r.read_bytes()==prev.old.enc(r76) and sha(b76r)==lock['build76_stage_receipt_sha256'],'prior exact B76 receipt')
 need(b75r.read_bytes()==prev.old.enc(r75) and sha(b75r)==lock['build75_stage_receipt_sha256'],'prior B75 receipt')
 need(rr.read_bytes()==prev.old.enc(prev.old.prior_stage.expected_receipt(p0)) and sha(rr)==old['prior_reentry_receipt_sha256'],'prior B74 receipt')
 prev.old.prior_stage.base(engine,sdk,p0,sr)
 prev.check(engine,r76['engine_files']);prev.check(sdk,r76['sdk_files']);prev.check(host,r78['host_files'])
 prev.old.prior_stage.feature(engine,sdk);need(sha(engine/'Cargo.lock')==prev.old.prior_stage.LOCK,'engine lock')
 prev.old.replay(sdk,old,p0,sr);prev.old.verify_winit(meta,old)
 replay(m,b,r76,engine,sdk,host)
 print('HPE_BUILD78_EXACT_RECOVERY_STAGE_PASS unchanged_engine_sdk_winit=true iphone_verified=false')
if __name__=='__main__':
 need(len(sys.argv)==9 and sys.argv[1] in ('apply','verify'),'expected apply|verify engine sdk_receipt reentry_receipt b75_receipt target_metadata b76_receipt b78_receipt')
 raw=Path(sys.argv[-1]);need(raw.is_absolute() and not raw.is_symlink(),'invalid B78 receipt path')
 run(sys.argv[1],*[Path(x).resolve() for x in sys.argv[2:]])
