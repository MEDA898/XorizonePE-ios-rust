"""Add the reviewed Horizon Visuals internal-test layer after every B78 gate.
The prior full B78 verification is still exercised before the graph and again
on exact reversed Visuals source. No graph, SDK, data, or database migration.
"""
from pathlib import Path
import hashlib, json, re, subprocess, sys
import stage_build78 as old
import stage_build76 as atom
HERE=Path(__file__).resolve().parent
Q=HERE/'visuals79'
BASE='cba5b604db54136b6adfeb8fa72a93b4ccbfeee5'
MANIFEST_SHA='f94f39c4b44149c4e909e20f9bbbd4ace58dc711de2d5ba3087a5db34d07bb16'
sha=old.sha
need=old.need
enc=atom.old.enc
digest=atom.digest
HOST={'ios/App.swift','ios/HorizonVisuals.swift','ios/PanoramaWorkspace.swift','ios/LauncherChatService.swift','ios/VisualsTestAccess.swift','ios/VisualsTestAccessCore.swift'}

def bundle():
 p=Q/'source80.json';need(p.is_file() and not p.is_symlink() and sha(p)==MANIFEST_SHA,'B80 visual source identity')
 m=json.loads(p.read_bytes())
 need(m['schema']==1 and m['base_commit']==BASE and m['rebuild_parent_commit']=='8fccf8a2a0688053508cb1b26687c64405cf91bf' and m['internal_test_build']==80 and m['internal_test_access_required'] is True and m['encrypted_delivery'] is True and m['iphone_verified'] is False and m['badge_transport_connected'] is False,'B80 identity or unapproved transport')
 need(m['engine_commit']==atom.old.prior_stage.ENGINE_COMMIT and m['sdk_commit']==atom.old.prior_stage.SDK_COMMIT and m['engine_lock_sha256']==atom.old.prior_stage.LOCK,'B80 graph pins')
 need(set(m['trees'])=={'engine','host'},'B80 source scopes')
 for name,part in m['trees'].items():
  rows=part['files'];p=Q/part['patch'];need(part['patch']==name+'.patch' and p.is_file() and not p.is_symlink() and sha(p)==part['sha256'],'B80 patch bytes '+name)
  need((name=='engine' and len(rows)==38) or (name=='host' and set(rows)==HOST),'B80 source count/host scope')
  for n,row in rows.items():
   path=Path(n);need(not path.is_absolute() and '..' not in path.parts and path.as_posix()==n,'B80 unsafe path')
   need(name=='host' or (n.startswith(('crates/horizon-client/','crates/horizon-client-render/')) and path.suffix in {'.rs','.wgsl'}),'B80 source path')
   need(set(row)=={'before','after'} and row['before']!=row['after'] and (row['before'] is None or re.fullmatch('[a-f0-9]{64}',row['before'])) and re.fullmatch('[a-f0-9]{64}',row['after']),'B80 file hash')
 m78,_,_,_,_,r76=old.bundle();r78=old.receipt(m78,r76)
 need(m['prior_build78_receipt_sha256']==digest(enc(r78)),'B80 prior receipt')
 prior={'engine':r76['engine_files'],'host':r78['host_files'],'sdk':r76['sdk_files']}
 for name,part in m['trees'].items():
  for n,row in part['files'].items():
   if n in prior[name]:need(row['before']==prior[name][n],'B80 reviewed prior source '+n)
 return m,r78,prior

def current(root,n):
 p=atom.old.rootpath(root,n)
 return sha(p) if p.is_file() else None

def check(root,rows):
 for n,h in rows.items():need(current(root,n)==h,'B80 exact source mismatch '+n)

def apply(root,part,reverse=False):
 p=Q/part['patch'];rows=part['files'];need(sha(p)==part['sha256'],'B80 changed patch')
 before,after=('after','before') if reverse else ('before','after')
 check(root,{n:row[before] for n,row in rows.items()})
 stat=atom.old.git(root,'apply','--numstat',str(p)).splitlines();names=[]
 for line in stat:
  a,b,n=line.split('\t',2);need(a.isdecimal() and b.isdecimal() and n not in names,'B80 source stats');names.append(n)
 need(set(names)==set(rows),'B80 unexpected patch paths')
 opts=['--whitespace=error-all']+(['-R'] if reverse else [])
 for extra in (['--check'],[]):subprocess.run(['git','-C',str(root),'apply',*opts,*extra,str(p)],check=True)
 check(root,{n:row[after] for n,row in rows.items()})

def receipt(m,r78,prior):
 files={n:dict(rows) for n,rows in prior.items()}
 for name,part in m['trees'].items():files[name].update({n:row['after'] for n,row in part['files'].items()})
 return {'schema':1,'internal_test_build':80,'base_commit':BASE,'rebuild_parent_commit':m['rebuild_parent_commit'],'manifest_sha256':MANIFEST_SHA,'build78_receipt_sha256':digest(enc(r78)),'engine_lock_sha256':m['engine_lock_sha256'],'files':files,'badge_transport_connected':False,'iphone_verified':False}

def review_lock(m,r78,prior):
 lock=json.loads((HERE/'production-lock.json').read_bytes())
 need(lock['internal_test_build']==80 and lock["build79_parent_commit"]==m["rebuild_parent_commit"] and lock["build78_parent_commit"]==BASE and lock['build80_source_manifest_sha256']==MANIFEST_SHA and lock['build80_stage_receipt_sha256']==digest(enc(receipt(m,r78,prior))),'B80 lock identity')
 need(lock['build78_stage_receipt_sha256']==digest(enc(r78)) and lock['engine_lock_sha256']==m['engine_lock_sha256'],'B80 prior and graph lock identity')
 need(lock['encrypted_artifact_script_sha256']==sha(HERE/'encrypt_visuals_ipa.sh'),'B80 encryption script identity')
 return lock

def run(mode,engine,sr,rr,b75r,meta,b76r,b78r,ours):
 m,r78,prior=bundle();review_lock(m,r78,prior);expected=receipt(m,r78,prior);host=engine.parent;sdk=host/'hpe-sdk';trees={'engine':engine,'host':host,'sdk':sdk}
 need(engine.name=='engine' and sdk.name=='hpe-sdk' and atom.old.git(engine,'rev-parse','HEAD')==m['engine_commit'] and atom.old.git(sdk,'rev-parse','HEAD')==m['sdk_commit'],'B80 checkout pins')
 need(sha(engine/'Cargo.lock')==m['engine_lock_sha256'],'B80 graph lock')
 need(b78r.is_file() and not b78r.is_symlink() and b78r.read_bytes()==enc(r78),'B80 prior actual receipt')
 if mode=='apply':
  need(not ours.exists() and not ours.is_relative_to(host),'invalid fresh B80 receipt')
  for name,rows in prior.items():check(trees[name],rows)
  for name,part in m['trees'].items():check(trees[name],{n:row['before'] for n,row in part['files'].items()})
  for name,part in m['trees'].items():apply(trees[name],part)
  ours.write_bytes(enc(expected))
 need(ours.is_file() and not ours.is_symlink() and ours.read_bytes()==enc(expected),'B80 exact receipt')
 for name,rows in expected['files'].items():check(trees[name],rows)
 if mode=='verify':
  # The staged tree is a disposable CI checkout, and no build is concurrent at
  # this point. Only exact reviewed Visuals bytes may be reverted; the original
  # B78 verifier runs unchanged, including SDK replay, source/graph/Winit gates.
  for name,part in reversed(list(m['trees'].items())):apply(trees[name],part,True)
  try:
   old.run('verify',engine,sr,rr,b75r,meta,b76r,b78r)
  finally:
   for name,part in m['trees'].items():apply(trees[name],part)
  for name,rows in expected['files'].items():check(trees[name],rows)
 need(sha(engine/'Cargo.lock')==m['engine_lock_sha256'],'B80 lock unchanged')
 print('HPE_BUILD80_EXACT_VISUALS_STAGE_PASS engine=%d host=%d sdk_unchanged=true badge_transport_disconnected=true iphone_verified=false'%(len(m['trees']['engine']['files']),len(m['trees']['host']['files'])))

if __name__=='__main__':
 if sys.argv[1:]==['--bundle-only']:
  review_lock(*bundle());print('HPE_REVIEWED_VISUALS_B80_BUNDLE');sys.exit(0)
 need(len(sys.argv)==10 and sys.argv[1] in ('apply','verify'),'expected apply|verify engine sdk_receipt reentry_receipt b75_receipt target_metadata b76_receipt b78_receipt b80_receipt')
 raw=Path(sys.argv[-1]);need(raw.is_absolute() and not raw.is_symlink(),'invalid B80 receipt path')
 run(sys.argv[1],*[Path(x).resolve() for x in sys.argv[2:]])
