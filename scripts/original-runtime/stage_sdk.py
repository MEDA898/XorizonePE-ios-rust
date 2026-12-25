#!/usr/bin/env python3
"""Exact R7 SDK stage, tested native source hashes, native-only visibility gate.
No network, build, guest packages, std replacement or release approval.
"""
from pathlib import Path
import hashlib,json,subprocess,sys,tomllib,shutil,tempfile,re
HERE=Path(__file__).resolve().parent
PINS=json.loads((HERE/'pins.json').read_text())
MODULES={'mobile_budget.rs','mobile_compile_child.rs','mobile_link.rs','mobile_module_cache.rs','mobile_runtime.rs'}
BASE_TRACKED={'crates/horizon-mod-api-gen/src/host.rs','crates/horizon-mod-api-gen/src/wire/host.rs','crates/horizon-mod-wasm/Cargo.toml','crates/horizon-mod-wasm/src/lib.rs','crates/horizon-mod-wasm/src/runtime.rs'}
NATIVE_VOCAB={'crates/horizon-mod-vocab/src/lib.rs','crates/horizon-mod-vocab/src/wire/wire_slots.rs'}
TRACKED=BASE_TRACKED|NATIVE_VOCAB|{'crates/horizon-mod-wasm/src/prepared.rs'}
NATIVE_ADDED={'crates/horizon-mod-vocab/src/hpe_native_slot_inspection.rs'}
ADDED={'crates/horizon-mod-wasm/src/'+m for m in MODULES}|NATIVE_ADDED
MERGED_PRE=NATIVE_VOCAB|{'crates/horizon-mod-api-gen/src/wire/host.rs','crates/horizon-mod-wasm/src/lib.rs','crates/horizon-mod-wasm/src/mobile_budget.rs','crates/horizon-mod-wasm/src/mobile_runtime.rs','crates/horizon-mod-wasm/src/prepared.rs'}
MERGED_POST=MERGED_PRE|NATIVE_ADDED
AUDIO={'.ogg','.mp3','.wav','.mid','.midi','.m4a','.opus','.flac','.aac','.aiff'}
def require(c,m):
 if not c:raise SystemExit('STOP SDK: '+m)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def git(root,*a):return subprocess.check_output(['git','-C',str(root),*a],text=True).strip()
def literal(path,before,after):
 s=path.read_text();require(s.count(before)==1,'source drift '+path.name);path.write_text(s.replace(before,after,1))
def hashes(path):
 rows={}
 for line in path.read_text().splitlines():
  digest,rel=line.split('  ',1);require(re.fullmatch('[a-f0-9]{64}',digest) and rel not in rows,'invalid merged receipt');rows[rel]=digest
 expected=MERGED_PRE if path.name=='sdk-exact-preimages.txt' else MERGED_POST if path.name=='sdk-exact-merged.txt' else set()
 require(set(rows)==expected,'merged receipt path drift');return rows
def verify_hashes(root,receipt):
 for n,d in receipt.items():require((root/n).is_file() and not (root/n).is_symlink() and sha(root/n)==d,'exact R7 hash drift '+n)
def verify_source_bundle():
 p=HERE/'sdk-source';wanted={'sdk-tracked.patch','hpe-native-initial-sdk-merged-r7.patch','sdk-exact-preimages.txt','sdk-exact-merged.txt','initial-member-owner.patch'}|{'modules/'+m for m in MODULES};require(set(PINS['files'])==wanted,'unexpected bundle entries')
 actual={str(f.relative_to(p)) for f in p.rglob('*') if f.is_file()};require(actual==wanted,'unexpected source file')
 for name,digest in PINS['files'].items():
  f=p/name;require(not f.is_symlink() and f.is_file() and sha(f)==digest,'source digest mismatch '+name)
 require(sha(HERE/'r6-reference.Cargo.lock')==PINS['r6_lock_sha256'],'reference lock drift')
 hashes(p/'sdk-exact-preimages.txt');hashes(p/'sdk-exact-merged.txt')
 return p
def verify_checkout(root,pristine):
 require(root.name=='hpe-sdk','SDK must be sibling hpe-sdk')
 require(git(root,'rev-parse','HEAD')==PINS['sdk_commit'],'SDK commit mismatch')
 require((root/'tools/ci/rust-version').read_text().strip()==PINS['rust'],'official guest toolchain drift')
 info=tomllib.loads((root/'Cargo.toml').read_text());require(info['workspace']['package']['rust-version']=='1.95','pinned manifest MSRV changed')
 names=git(root,'ls-files','-z').split('\0');require(not any(Path(n).suffix.lower() in AUDIO for n in names if n),'unexpected tracked audio file')
 if pristine:require(not git(root,'status','--porcelain','--untracked-files=normal'),'SDK not a pristine checkout')
def apply(root,patch):
 for mode in ('--check',None):subprocess.run(['git','-C',str(root),'apply','--whitespace=error',*([mode] if mode else []),str(patch)],check=True)
def verify_native_vocab(before,after):
 """Exact native helpers do not change the official serialized codec inputs."""
 import difflib
 rel='crates/horizon-mod-vocab/src/lib.rs'
 old=(before/rel).read_text().splitlines();new=(after/rel).read_text().splitlines();ops=difflib.SequenceMatcher(a=old,b=new,autojunk=False).get_opcodes();adds=[]
 for tag,i,j,k,l in ops:
  if tag=='equal':continue
  require(tag=='insert','guest vocabulary deletion or replacement '+rel);adds.extend(new[k:l])
 cfgs=[x for x in adds if x.strip().replace(' ','')=='#[cfg(not(target_arch="wasm32"))]'];require(len(cfgs)==2,'native-only vocabulary cfg drift')
 funcs=[x.strip() for x in adds if x.strip().startswith('pub fn ')];require(len(funcs)==len(cfgs) and all(f.startswith('pub fn hpe_') for f in funcs),'unexpected guest vocabulary function')
 require(not any(x.strip().startswith(('pub struct','pub enum','pub trait','pub mod','pub use','#[repr','#[derive','macro_rules!')) for x in adds),'unexpected vocabulary ABI item')
 require(all(x not in (after/rel).read_text() for x in ('Wire for','wire(via = String)')),'noncodec vocabulary helper became codec input')
 rel='crates/horizon-mod-vocab/src/wire/wire_slots.rs'
 before_text=(before/rel).read_text();after_text=(after/rel).read_text()
 declaration='#[cfg(not(target_arch = "wasm32"))]\n#[path = "../hpe_native_slot_inspection.rs"]\nmod hpe_native_slot_inspection;\n\n'
 require(after_text.count(declaration)==1 and after_text.replace(declaration,'',1)==before_text,'wire codec source changed beyond out-of-line native module')
 helper=after/'crates/horizon-mod-vocab/src/hpe_native_slot_inspection.rs'
 ht=helper.read_text();require('self.slots.iter().any(|slot| slot.value.is_some())' in ht and 'Wire for' not in ht and 'wire(via = String)' not in ht,'native inspection overlaps codec inputs')
 require(sha(after/rel)==PINS['wire_layout_repair']['wire_slots_corrected_sha256'] and sha(helper)==PINS['wire_layout_repair']['native_inspection_sha256'],'wire repair exact file drift')
def apply_exact(root,p):
 apply(root,p/'sdk-tracked.patch')
 dst=root/'crates/horizon-mod-wasm/src'
 for name in sorted(MODULES):
  f=dst/name;require(not f.exists(),'source overlap '+name);shutil.copyfile(p/'modules'/name,f);require(sha(f)==PINS['files']['modules/'+name],'copied module mismatch')
 verify_hashes(root,hashes(p/'sdk-exact-preimages.txt'))
 with tempfile.TemporaryDirectory(prefix='hpe-vocab-before-') as td:
  before=Path(td)
  for n in NATIVE_VOCAB:(before/n).parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(root/n,before/n)
  apply(root,p/'hpe-native-initial-sdk-merged-r7.patch')
  verify_hashes(root,hashes(p/'sdk-exact-merged.txt'));verify_native_vocab(before,root)
 # Preserve prior production-only probe visibility gate AFTER successful exact
 # R7 pre/post receipts. No runtime, budget, state or host permission change.
 literal(dst/'lib.rs','pub use runtime::{HpeHostAccess,HpeResourceScopeKind,hpe_named_gate_probe};','pub use runtime::{HpeHostAccess,HpeResourceScopeKind};\n#[cfg(any(test,feature="test-copy-probe"))]\npub use runtime::hpe_named_gate_probe;')
 literal(dst/'mobile_runtime.rs','    pub fn complete_official_host_audit() -> Self {','    #[cfg(any(test,feature="test-copy-probe"))]\n    pub fn complete_official_host_audit() -> Self {')
 literal(dst/'mobile_runtime.rs','pub fn hpe_named_gate_probe() -> Result<(),String> {','#[cfg(any(test,feature="test-copy-probe"))]\npub fn hpe_named_gate_probe() -> Result<(),String> {')
 # Build65: exact native member/manifest identity correction AFTER the
 # unchanged R7 receipts and production-only visibility restrictions.
 repair=PINS['initial_member_owner_repair'];member=root/repair['path']
 require(repair['path']=='crates/horizon-mod-wasm/src/mobile_runtime.rs' and sha(member)==repair['pre_sha256'],'initial member owner repair preimage drift')
 require(sha(p/'initial-member-owner.patch')==repair['patch_sha256'],'initial member owner repair patch drift')
 apply(root,p/'initial-member-owner.patch')
 require(sha(member)==repair['post_sha256'],'initial member owner repair postimage drift')
 return {n:sha(root/n) for n in sorted(TRACKED|ADDED)}
def expected_bytes(root,p):
 # Replay exact patches independently on the tracked source bytes from the
 # pinned git commit, never trust an editable staged receipt by itself. Only
 # 8 tracked files copied, all other SDK source stays at the checked commit.
 with tempfile.TemporaryDirectory(prefix='hpe-sdk-exact-replay-') as td:
  copy=Path(td);subprocess.run(['git','-C',str(copy),'init','-q'],check=True)
  for n in TRACKED:
   f=copy/n;f.parent.mkdir(parents=True,exist_ok=True);f.write_bytes(subprocess.check_output(['git','-C',str(root),'show',PINS['sdk_commit']+':'+n]))
  return apply_exact(copy,p)
def verify_feature_pin(root):
 manifest=tomllib.loads((root/'crates/horizon-mod-wasm/Cargo.toml').read_text());require(manifest['features']['mobile-wasmi']==['dep:wasmi','dep:anyhow'],'mobile feature drift');require(manifest['dependencies']['wasmi']['version']=='=2.0.6' and manifest['dependencies']['wasmi']['default-features'] is False,'interpreter pin drift');require(manifest['dependencies']['wasmtime']['optional'] is True,'desktop dependency made unconditional')
def stage(root,receipt):
 p=verify_source_bundle();verify_checkout(root,True)
 require(receipt.is_absolute() and not receipt.exists() and not receipt.is_relative_to(root),'stage receipt must be fresh outside SDK')
 expected=apply_exact(root,p);verify_feature_pin(root)
 result={'schema':1,'sdk_commit':PINS['sdk_commit'],'pins_sha256':sha(HERE/'pins.json'),'files':expected}
 with receipt.open('x') as out:out.write(json.dumps(result,sort_keys=True,indent=2)+'\n')
 verify_staged(root,receipt)
 print('SDK SOURCE STAGED exact R7 pre/post hashes; native-only vocab additions; production diagnostic APIs gated; no guest changes')
def verify_staged(root,receipt):
 p=verify_source_bundle();verify_checkout(root,False);verify_feature_pin(root)
 result=json.loads(receipt.read_text());require(result['schema']==1 and result['sdk_commit']==PINS['sdk_commit'] and result['pins_sha256']==sha(HERE/'pins.json'),'staged source receipt mismatch')
 names=TRACKED|ADDED;require(set(result['files'])==names,'stage receipt file set drift')
 require(set(git(root,'diff','--name-only',PINS['sdk_commit']).splitlines())==TRACKED,'tracked SDK drift after staging')
 require(set(git(root,'ls-files','--others','--exclude-standard').splitlines())==ADDED,'untracked SDK drift after staging')
 expected=expected_bytes(root,p);require(result['files']==expected,'receipt does not match exact deterministic replay')
 for n,d in expected.items():require((root/n).is_file() and not (root/n).is_symlink() and sha(root/n)==d,'staged SDK bytes changed '+n)
 return result
if __name__=='__main__':
 if len(sys.argv)==2 and sys.argv[1]=='--bundle-only':verify_source_bundle();print('SDK source hashes verified')
 elif len(sys.argv)==3 and sys.argv[1]=='--verify-pristine':verify_source_bundle();verify_checkout(Path(sys.argv[2]).resolve(),True);print('Pinned pristine SDK verified')
 elif len(sys.argv)==4 and sys.argv[1]=='--verify-staged':verify_staged(Path(sys.argv[2]).resolve(),Path(sys.argv[3]).resolve());print('Staged exact R7 SDK source receipt verified')
 elif len(sys.argv)==3:stage(Path(sys.argv[1]).resolve(),Path(sys.argv[2]).resolve())
 else:raise SystemExit('usage: stage_sdk.py --bundle-only | --verify-pristine hpe-sdk | --verify-staged hpe-sdk receipt | hpe-sdk receipt')
