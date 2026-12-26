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
WAILA_TRACKED={'crates/horizon-mod-package/src/manifest.rs'}
WAILA_MODIFIED=WAILA_TRACKED|{'crates/horizon-mod-wasm/src/lib.rs','crates/horizon-mod-wasm/src/mobile_runtime.rs'}
WAILA_ADDED={'crates/horizon-mod-wasm/src/waila_legacy/'+n for n in ('blocks.rs','contracts.rs','fingerprints.rs','mixed.rs','mod.rs','old.rs','profile.rs','tests.rs')}
TRACKED=BASE_TRACKED|NATIVE_VOCAB|{'crates/horizon-mod-wasm/src/prepared.rs'}|WAILA_TRACKED
NATIVE_ADDED={'crates/horizon-mod-vocab/src/hpe_native_slot_inspection.rs'}
ADDED={'crates/horizon-mod-wasm/src/'+m for m in MODULES}|NATIVE_ADDED|WAILA_ADDED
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
 p=HERE/'sdk-source';wanted={'sdk-tracked.patch','hpe-native-initial-sdk-merged-r7.patch','sdk-exact-preimages.txt','sdk-exact-merged.txt','initial-member-owner.patch','waila-mixed-native-sdk.patch','waila-mixed-native-sdk-files.json','jei-settings-native.patch','jei-settings-native-files.json'}|{'modules/'+m for m in MODULES};require(set(PINS['files'])==wanted,'unexpected bundle entries')
 actual={str(f.relative_to(p)) for f in p.rglob('*') if f.is_file()};require(actual==wanted,'unexpected source file')
 for name,digest in PINS['files'].items():
  f=p/name;require(not f.is_symlink() and f.is_file() and sha(f)==digest,'source digest mismatch '+name)
 require(sha(HERE/'r6-reference.Cargo.lock')==PINS['r6_lock_sha256'],'reference lock drift')
 waila_receipt(p)
 jei_settings_receipt(p)
 hashes(p/'sdk-exact-preimages.txt');hashes(p/'sdk-exact-merged.txt')
 return p
def waila_receipt(p):
 review=PINS['waila_legacy_review'];patch=p/'waila-mixed-native-sdk.patch';manifest=p/'waila-mixed-native-sdk-files.json'
 require(sha(patch)==review['patch_sha256'] and sha(manifest)==review['file_receipt_sha256'],'reviewed Waila overlay digest differs')
 rows=json.loads(manifest.read_text());require(set(rows)==WAILA_MODIFIED|WAILA_ADDED,'reviewed Waila overlay path set differs')
 for name,row in rows.items():
  require(set(row)=={'before','after'} and re.fullmatch('[a-f0-9]{64}',row['after']) is not None,'Waila source receipt invalid')
  require((name in WAILA_ADDED and row['before'] is None) or (name in WAILA_MODIFIED and isinstance(row['before'],str) and re.fullmatch('[a-f0-9]{64}',row['before']) is not None),'Waila source preimage invalid')
 return rows

def verify_apply_waila(root,p):
 rows=waila_receipt(p);patch=p/'waila-mixed-native-sdk.patch'
 actual=set()
 for line in git(root,'apply','--numstat',str(patch)).splitlines():
  a,b,name=line.split('\t',2);require(a.isdecimal() and b.isdecimal() and name in rows,'unexpected Waila patch path/binary');actual.add(name)
 require(actual==set(rows),'Waila patch path set drift')
 for n,row in rows.items():
  f=root/n
  if row['before'] is None:require(not f.exists() and not f.is_symlink(),'Waila new source overlaps '+n)
  else:require(f.is_file() and not f.is_symlink() and sha(f)==row['before'],'Waila exact native source preimage drift '+n)
 apply(root,patch)
 verify_hashes(root,{n:row['after'] for n,row in rows.items()})
 # Native-only exact changed-file set above excludes all codec/Cargo inputs.
 r=(root/'crates/horizon-mod-wasm/src/mobile_runtime.rs').read_text()
 require('if layout != *mod_api::wire::LAYOUT {' in r and 'built: layout,' in r and 'game: *mod_api::wire::LAYOUT,' in r,'current guest global transport equality lost')
 require('if closed_legacy && matches!(name,HPE_LEGACY_READ|HPE_LEGACY_WRITE)' in r and 'legacy mod attempted a retired system clipboard operation; stopped' in r and 'Profile::check(&name,&table,&imported)' in r,'reviewed legacy strict linked profile/trap absent')

def jei_settings_receipt(p):
 review=PINS['jei_settings_review'];patch=p/'jei-settings-native.patch';manifest=p/'jei-settings-native-files.json'
 require(sha(patch)==review['patch_sha256'] and sha(manifest)==review['file_receipt_sha256'],'reviewed JEI settings overlay digest differs')
 rows=json.loads(manifest.read_text());name='crates/horizon-mod-wasm/src/mobile_runtime.rs'
 require(set(rows)=={name} and set(rows[name])=={'before','after'} and all(isinstance(d,str) and re.fullmatch('[a-f0-9]{64}',d) for d in rows[name].values()),'JEI settings native path/receipt differs')
 require(rows[name]['before']==waila_receipt(p)[name]['after'],'JEI settings overlay is not based on exact mixed Waila image')
 return rows

def verify_apply_jei_settings(root,p):
 rows=jei_settings_receipt(p);name=next(iter(rows));f=root/name;row=rows[name];patch=p/'jei-settings-native.patch'
 stats=git(root,'apply','--numstat',str(patch)).splitlines()
 require(len(stats)==1,'JEI settings overlay path count differs')
 a,b,rel=stats[0].split('\t');require(a.isdecimal() and b.isdecimal() and rel==name,'unexpected JEI settings patch path/binary')
 require(f.is_file() and not f.is_symlink() and sha(f)==row['before'],'JEI settings native preimage differs')
 apply(root,patch)
 verify_hashes(root,{name:row['after']})
 # Reconfirm the prior strict transport/member/trap guards after this native
 # overlay; the Waila pre/post receipt itself remains immutable and verified.
 r=f.read_text();review=PINS['jei_settings_review']
 require('if layout != *mod_api::wire::LAYOUT {' in r and 'built: layout,' in r and 'game: *mod_api::wire::LAYOUT,' in r,'current guest global transport equality lost')
 require('if closed_legacy && matches!(name,HPE_LEGACY_READ|HPE_LEGACY_WRITE)' in r and 'legacy mod attempted a retired system clipboard operation; stopped' in r and 'Profile::check(&name,&table,&imported)' in r,'reviewed legacy strict linked profile/trap absent')
 require(review['exact_guest_member_sha256'] in r and PINS['sdk_std_sha256'] in r and 'guest.name=="libjei_horizon.so"' in r and 'stdlib.name=="libstd.so"' in r,'exact JEI member group guards absent')
 require('self.reviewed_jei_settings && exact_jei && !closed_legacy && matches!(key,"Host::setting"|"Host::set_setting")' in r and 'self.bind_member(key,closed_legacy,false)' in r,'reviewed JEI settings admission drift')
 require('p.reviewed_jei_group(members)' in r and 'policy.bind_member(key,closed_legacy,exact_jei)' in r,'exact actual linked member group absent')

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
 verify_apply_waila(root,p)
 verify_apply_jei_settings(root,p)
 return {n:sha(root/n) for n in sorted(TRACKED|ADDED)}
def expected_bytes(root,p):
 # Replay exact patches independently on the tracked source bytes from the
 # pinned git commit, never trust an editable staged receipt by itself. Only
 # Exact tracked-file set only; the remainder stays at the checked commit.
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
 print('SDK SOURCE STAGED exact R7 + Build65 + reviewed mixed Waila + exact native JEI settings hashes; native-only owner isolation; no guest/codec changes')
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
