#!/usr/bin/env python3
"""Actual native vocabulary-only layout proof under a separately reviewed lock.

The full standalone original SDK workspace's Cargo.lock is NOT the staged
production dependency graph. Never modify it, never relax --locked, never
resolve the full patched SDK as a standalone workspace. Scope proof uses the
exact actual staged vocabulary and only a strict dependency projection of
the separately reviewed production engine.Cargo.lock.
"""
from pathlib import Path
import tempfile,hashlib,json,tomllib,re,subprocess,sys,os,shutil
HERE=Path(__file__).resolve().parent
DIRECTORY=HERE/'scoped-abi'
ENG='7b309ee4f9cb8486b8f6fdc5dc481a1aea9d71126ed264f7dcca60d319d2b36c'
SDK='efc3e83c3d84d39caf18c1426f438490268915e3bbae548b99ec17807a8e1927'
PROOF='fbead2cd58582d2b92b9c4b9096eb58e4f7a9b2a219f759e915d4fd650431eeb'
M='69bd5d7e318d8a339c3e50aa3ccb119b2f58135c095088cf364dd11b9b3802f6'
SOURCE='6d60483d5a03bd7adc4a40cef26330c126908985e9e08623a7f304d2e206352b'
STAGED='63efad4435aff07b315f2b227d22a8f4edb8bab166ccfef8fa6571aadb449d7b'
LAYOUT='ffd44b2f4c3ef9db'
ROOT=('hpe-scoped-abi-proof','0.0.0',None)
def need(c,m):
 if not c:raise SystemExit('STOP scoped ABI-only proof: '+m)
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
def regular(f,digest):
 need(f.is_file() and not f.is_symlink() and f.stat().st_size>0 and sha(f)==digest,'file identity '+f.name);return f
def key(p):return (p['name'],p['version'],p.get('source'))
def packages(f):
 obj=tomllib.loads(f.read_text());p={key(x):x for x in obj['package']}
 need(obj['version']==4 and len(p)==len(obj['package']),'lock shape');return p
def dep(text,table):
 match=re.fullmatch(r'([^ ]+)(?: ([^ ()]+))?(?: \((.+)\))?',text);need(match is not None,'invalid package dependency '+text)
 n,v,s=match.groups();rows=[x for x in table if x[0]==n and(not v or x[1]==v) and(not s or x[2]==s)]
 need(len(rows)==1,'ambiguous package dependency '+text);return rows[0]
def projection(engine,proof):
 a=packages(engine);p=packages(proof)
 need(len(p)==75 and ROOT in p and set(p)-{ROOT}<=set(a),'unreviewed or missing projected package identity')
 need(set(p[ROOT])=={'name','version','dependencies'} and [dep(x,p) for x in p[ROOT]['dependencies']]==[('horizon-mod-vocab','0.1.0',None)],'unexpected proof root/dependency')
 for k,x in p.items():
  if k==ROOT:continue
  y=a[k]
  need(set(x)<=set(y) and all(x[n]==y[n] for n in x if n!='dependencies') and x.get('checksum')==y.get('checksum'),'reviewed package checksum/version drift '+k[0])
  need(set(dep(n,p) for n in x.get('dependencies',[]))<=set(dep(n,a) for n in y.get('dependencies',[])),'unreviewed package dependency edge '+k[0])
 walk=set();todo=[ROOT]
 while todo:
  k=todo.pop()
  if k in walk:continue
  walk.add(k);todo.extend(dep(x,p) for x in p[k].get('dependencies',[]))
 need(walk==set(p),'unreachable package in ABI projection')
 need(not any(any(x in k[0] for x in ('wasmi','wasmtime','cranelift')) for k in p),'interpreter/compiler included in ABI-only proof')
 return p
def verify_bundle():
 lock=json.loads((HERE/'production-lock.json').read_text())
 need(lock['internal_test_build']==76 and lock.get('build74_parent_commit')=='5a9ada870d8ee0e184d960a05620b01eddc97a62' and lock.get('scoped_abi_lock_sha256')==PROOF and lock.get('scoped_abi_manifest_sha256')==M and lock.get('scoped_abi_main_sha256')==SOURCE,'reviewed Build74 ABI-only lock identity')
 need(lock.get('engine_lock_sha256')==ENG and lock.get('reentry_source_manifest_sha256')==STAGED and lock.get('scoped_abi_original_sdk_lock_sha256')==SDK,'original engine/SDK identity changed')
 for f,d in ((DIRECTORY/'Cargo.lock',PROOF),(DIRECTORY/'Cargo.toml',M),(DIRECTORY/'src/main.rs',SOURCE),(HERE/'engine.Cargo.lock',ENG),(HERE/'reentry-source.json',STAGED)):
  regular(f,d)
 receipt=regular(DIRECTORY/'receipt.json',lock['scoped_abi_receipt_sha256'])
 z=json.loads(receipt.read_text())
 need(z['schema']==1 and z['sdk_commit']=='7ec3f5b46c2cd06bff377e8080bffef3e7edff19' and z['sdk_lock_sha256_unchanged']==SDK and z['engine_lock_sha256_unchanged']==ENG and z['scoped_abi_proof_lock_sha256']==PROOF and z['manifest_sha256']==M and z['main_sha256']==SOURCE and z['runtime_source_manifest_sha256']==STAGED,'reviewed local ABI source evidence differs')
 need(z['actual_exact_packages']==74 and z['new_package_root_only'] is True and z['metadata_cargo_locked_offline'] is True and z['apple_host_metadata_cargo_locked_offline'] is True and z['actual_cargo_run_locked_offline'] is True and z['layout']==LAYOUT,'signed-off native ABI-only actual proof absent')
 return projection(HERE/'engine.Cargo.lock',DIRECTORY/'Cargo.lock')
def verify_metadata(raw,sdk,locked):
 m=json.loads(raw);allp={x['id']:x for x in m['packages']};nodes=m['resolve']['nodes'];active=[allp[x['id']] for x in nodes]
 need(len(active)>1 and all(key(p) in locked for p in active),'actual Cargo selected an unreviewed package')
 v=[x for x in nodes if allp[x['id']]['name']=='horizon-mod-vocab']
 need(len(v)==1 and 'hpe-scoped-original' in v[0]['features'] and Path(allp[v[0]['id']]['manifest_path']).resolve()==(sdk/'crates/horizon-mod-vocab/Cargo.toml').resolve(),'actual scoped vocabulary source/feature absent')
 need(not any(any(n in p['name'] for n in ('wasmi','wasmtime','cranelift')) for p in active),'actual compiler/interpreter in tiny ABI graph')
 return len(active)
def run(engine):
 engine=engine.resolve();sdk=engine.parent/'hpe-sdk';need(engine.name=='engine' and sdk.is_dir() and not sdk.is_symlink(),'expected sibling production roots')
 checked=verify_bundle()
 for f,d in ((engine/'Cargo.lock',ENG),(sdk/'Cargo.lock',SDK)):regular(f,d)
 # The actual stage_reentry apply and independent 43-file replay happen just
 # before and after this proof in the authorized workflow.
 with tempfile.TemporaryDirectory(prefix='.hpe-scoped-abi-',dir=engine.parent) as temp:
  p=Path(temp);(p/'src').mkdir()
  for f in ('Cargo.lock','Cargo.toml','src/main.rs'):shutil.copyfile(DIRECTORY/f,p/f)
  hostline=subprocess.check_output(['rustc','-Vv'],text=True);hosts=re.findall(r'^host: (\S+)$',hostline,re.M)
  need(len(hosts)==1 and 'commit-hash: 58cf8f9c35b355199727627d07ae34a4e2846d67' in hostline,'reviewed Cargo/Rust host toolchain required')
  e=os.environ|{'CARGO_TARGET_DIR':str(p/'target'),'CARGO_INCREMENTAL':'0','CARGO_BUILD_JOBS':'2','CARGO_PROFILE_DEV_DEBUG':'0'}
  # The only Cargo commands are --locked. No full SDK workspace resolution,
  # no new git dependencies; any fetched crates have reviewed checksums.
  cmd=['cargo','metadata','--locked','--format-version','1','--filter-platform',hosts[0]]
  raw=subprocess.check_output(cmd,cwd=p,env=e,text=True,timeout=180)
  count=verify_metadata(raw,sdk,checked);regular(p/'Cargo.lock',PROOF)
  print('HPE_SCOPED_ABI_LOCKED_NATIVE_PROJECTION_VERIFIED packages=75 approved_existing=74 active='+str(count),flush=True)
  result=subprocess.check_output(['cargo','run','--locked','--quiet'],cwd=p,env=e,text=True,timeout=600)
  need(result.strip()=='HPE_ACTUAL_SCOPED_NATIVE_LAYOUT '+LAYOUT,'actual scoped native layout mismatch')
  print(result.strip(),flush=True)
  regular(p/'Cargo.lock',PROOF)
 for f,d in ((engine/'Cargo.lock',ENG),(sdk/'Cargo.lock',SDK)):regular(f,d)
 print('HPE_SCOPED_ABI_ONLY_PROOF_PASS original_sdk_lock_unchanged=true engine_lock_unchanged=true no_new_reviewed_packages=true',flush=True)
if __name__=='__main__':
 if sys.argv[1:]==['--bundle-only']:
  verify_bundle();print('HPE_REVIEWED_SCOPED_ABI_PROJECTION_READY packages=75 approved_existing=74')
 else:
  need(len(sys.argv)==2,'usage: verify_scoped_abi.py --bundle-only | engine')
  run(Path(sys.argv[1]))
