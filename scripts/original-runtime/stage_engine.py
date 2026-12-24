#!/usr/bin/env python3
"""Production host source and Cargo staging. No initial manifest/lock in draft.
Use only after all 19 existing host layers + exact legacy engine integration.
Missing verified adapter source, reviewed lock or unexpected change stops.
"""
from pathlib import Path
import argparse,hashlib,json,os,shutil,subprocess,tomllib
HERE=Path(__file__).resolve().parent;PINS=json.loads((HERE/'pins.json').read_text())
REQUIRED={'crates/horizon-client/src/lib.rs','crates/horizon-client/src/ios_ffi.rs','crates/horizon-client/src/pe_registry_install.rs','crates/horizon-client/src/pe_original_runtime/mod.rs','crates/horizon-client/src/game/pe_original_ui.rs','crates/horizon-client/src/game/pe_original_lifecycle.rs'}
DEPS={
 'sdk_api':('horizon-mod-api',''), 'sdk_core':('horizon-core',''),
 'sdk_package':('horizon-mod-package',', default-features = false, features = ["index"]'),
 'sdk_wasm':('horizon-mod-wasm',', default-features = false, features = ["mobile-wasmi"]'),
 'sdk_runtime':('horizon-mod-runtime',''),
}
def require(c,m):
 if not c:raise SystemExit('STOP production original runtime: '+m)
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def git(root,*args):return subprocess.check_output(['git','-C',str(root),*args],text=True).strip()
def add_deps(text):
 before=tomllib.loads(text);deps=before['dependencies'];features=before['features'];require('pe-orbital-preview' in features,'existing Orbital feature missing')
 require('pe_registry_tempfile' in deps and deps['pe_registry_tempfile'].get('package')=='tempfile' and 'tempfile' not in deps,'reuse existing tempfile alias')
 require(all(k in deps for k in ('serde','serde_json','sha2','zip','pe_registry_sign')),'existing verified catalogue deps missing')
 require(not set(DEPS)&set(deps) and 'libc' not in deps and 'pe-original-code-runtime' not in features,'duplicate production aliases/features')
 require(text.count('[dependencies]\n')==1 and text.count('[features]\n')==1,'manifest anchor drift')
 aliases=''.join(f'{alias} = {{ package = "{pkg}", path = "../../../hpe-sdk/crates/{pkg}", optional = true{extra} }}\n' for alias,(pkg,extra) in DEPS.items())
 aliases+='libc = { version = "0.2", optional = true }\n'
 feature='pe-original-code-runtime = ['+', '.join('"dep:'+k+'"' for k in list(DEPS)+['libc'])+']\n'
 result=text.replace('[dependencies]\n','[dependencies]\n'+aliases,1).replace('[features]\n','[features]\n'+feature,1)
 out=tomllib.loads(result);require(out['dependencies']['sdk_wasm']['features']==['mobile-wasmi'] and out['dependencies']['sdk_wasm']['default-features'] is False,'mobile feature invalid');return result

# Production keeps the independent official git verifier (distinct source id).
# Only the three actually colliding old path-package identities are separated;
# source-validation's fourth rename was for its extracted verifier path crate.
OLD_PATH_COLLISIONS=('horizon-core','horizon-mod-api-gen','horizon-shader-api')
SIGNED_VERIFIER='pe_registry_sign = { package = "horizon-release-sign", git = "https://github.com/horizon-rust/horizon.git", rev = "aa3b2806e9b0b857774d1360fae760c90649a315" }'
def stage_production_manifests(engine):
 cargo=engine/'crates/horizon-client/Cargo.toml'
 text=cargo.read_text();require(text.count(SIGNED_VERIFIER)==1,'official signed registry exact Git revision changed')
 # The old source manifests themselves must have the successful native-check
 # preimages; no wider semver, random path rename or upstream workspace edit.
 old={n:engine/'crates'/n/'Cargo.toml' for n in OLD_PATH_COLLISIONS}
 expected=PINS['old_path_manifest_sha256'];require(set(expected)==set(old),'old path pin set drift')
 for n,p in old.items():require(p.is_file() and not p.is_symlink() and sha(p)==expected[n],'old manifest preimage drift '+n)
 result=add_deps(text)
 for n,p in old.items():
  old_text=p.read_text();require(old_text.count('version = "0.1.0"')==1,'old package identity drift '+n)
  changed=old_text.replace('version = "0.1.0"','version = "0.1.0-hpe-pinned.69462f"',1)
  require(tomllib.loads(changed)['package']['version']=='0.1.0-hpe-pinned.69462f','old package identity resolution')
  p.write_text(changed)
 cargo.write_text(result)
 require(cargo.read_text().count(SIGNED_VERIFIER)==1,'signed registry source replaced')
 print('HPE_PRODUCTION_CARGO_IDENTITIES_STAGED collisions=3 signed_git_revision=aa3b2806e9b0b857774d1360fae760c90649a315')

def source_manifest(engine):
 manifest_path=HERE/'production-source.json';patch=HERE/'production-engine.patch';require(manifest_path.is_file() and patch.is_file(),'reviewed actual host source/patch absent (PENDING)')
 m=json.loads(manifest_path.read_text());require(m['schema']==1 and m['engine_commit']==PINS['engine_commit'] and m['sdk_commit']==PINS['sdk_commit'],'source manifest pin mismatch')
 require(sha(patch)==m['patch_sha256'],'production adapter patch digest mismatch')
 files=m['files'];require(REQUIRED<=set(files),'production typed host/lifecycle/shared registry source absent')
 # Anchor exact paths; the verified patch may edit real engine source and tests
 # only. Cargo dependency edits belong to this staging script; no remote CI or
 # other files. Reject path traversal and surprising binary/deletion operations.
 for rel,h in files.items():
  p=Path(rel);require(not p.is_absolute() and '..' not in p.parts and rel.startswith('crates/') and p.suffix=='.rs' and len(h)==64,'invalid production host source path/hash')
 changed=set();out=git(engine,'apply','--numstat',str(patch))
 for line in out.splitlines():
  a,b,rel=line.split('\t',2);require(a.isdecimal() and b.isdecimal() and rel in files,'unexpected adapter patch file '+rel);changed.add(rel)
 require(changed<=set(files) and changed,'adapter patch missing')
 return m,patch,manifest_path

def stage(engine,mode):
 require(engine.name=='engine' and git(engine,'rev-parse','HEAD')==PINS['engine_commit'],'old engine pin mismatch')
 sdk=engine.parent/'hpe-sdk';require(sdk.is_dir() and git(sdk,'rev-parse','HEAD')==PINS['sdk_commit'],'SDK sibling/pin absent')
 from stage_sdk import verify_staged
 receipt=Path(os.environ.get('HPE_SDK_STAGE_RECEIPT',''))
 require(receipt.is_absolute() and receipt.is_file(),'exact SDK stage receipt absent')
 verify_staged(sdk,receipt)
 m,patch,manifest_path=source_manifest(engine)
 # Stop before touching the disposable engine if release evidence is absent.
 if mode=='release':
  from check_ready import verify_ready
  verify_ready('release')
  require(json.loads((HERE/'production-lock.json').read_text())['sdk_staged_sha256']==sha(receipt),'reviewed SDK staged source identity differs')
 subprocess.run(['git','-C',str(engine),'apply','--check',str(patch)],check=True)
 subprocess.run(['git','-C',str(engine),'apply',str(patch)],check=True)
 for rel,h in m['files'].items():require((engine/rel).is_file() and not (engine/rel).is_symlink() and sha(engine/rel)==h,'actual production source hash mismatch '+rel)
 lib=engine/'crates/horizon-client/src/lib.rs';require('pe-original-code-runtime' in lib.read_text() and 'mod pe_original_runtime' in lib.read_text(),'actual library original runtime feature root absent')
 stage_production_manifests(engine)
 if mode=='release':
  lock_meta=HERE/'production-lock.json';lock=HERE/'engine.Cargo.lock';require(lock_meta.is_file() and lock.is_file(),'reviewed exact production lock absent (PENDING)')
  l=json.loads(lock_meta.read_text());require(l['schema']==1 and l['source_manifest_sha256']==sha(manifest_path) and l['engine_lock_sha256']==sha(lock) and l['stage_pins_sha256']==sha(HERE/'pins.json'),'reviewed lock/source identity mismatch')
  if l.get('registry_delta_sha256') is not None:require((HERE/'registry-deltas.json').is_file() and sha(HERE/'registry-deltas.json')==l['registry_delta_sha256'],'reviewed dependency delta mismatch')
  else:require(not (HERE/'registry-deltas.json').exists(),'unreviewed dependency delta file')
  shutil.copyfile(lock,engine/'Cargo.lock');require(sha(engine/'Cargo.lock')==l['engine_lock_sha256'],'installed exact lock mismatch')
  print('HPE_PRODUCTION_HOST_SOURCE_AND_LOCK_STAGED')
 else:print('HPE_PRODUCTION_HOST_SOURCE_STAGED_CANDIDATE_ONLY; no release lock accepted')
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('engine',type=Path);p.add_argument('--mode',choices=['source-only','release'],required=True);a=p.parse_args();stage(a.engine.resolve(),a.mode)
