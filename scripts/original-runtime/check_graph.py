#!/usr/bin/env python3
"""Fail-closed proof of the *active target normal dependency graph*.
Run on cargo metadata --locked --filter-platform aarch64-apple-ios with the
exact production features. A lockfile alone includes dormant or build-specific
packages; an optional Wasmtime50 entry is not proof of target linkage.
"""
from pathlib import Path
import argparse,hashlib,json,tomllib
HERE=Path(__file__).resolve().parent
PINS=json.loads((HERE/'pins.json').read_text())
NATIVE_COMPILERS={'wasmtime-cranelift','wasmtime-winch','cranelift-codegen','winch-codegen','winch'}
LAB={'hpe-world-probe','hpe-compat-host-probe','hpe-recipe-projection-lab'}
INTERPRETER_FEATURES={'stable','std','validate','portable-dispatch','simd','extra-checks'}
class GraphError(ValueError):pass
def require(c,m):
 if not c:raise GraphError(m)
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def lock_index(path):
 lock=tomllib.loads(Path(path).read_text());result={}
 for p in lock['package']:
  if p.get('source') is None:continue
  k=(p['name'],p['version'],p['source']);require(k not in result,'duplicate lock source identity '+str(k));result[k]=p.get('checksum')
 return result

def exact_pinned_naga(engine,p):
 import subprocess
 path=engine/'third_party/naga';manifest=path/'Cargo.toml'
 def git(*args):
  return subprocess.run(['git','-C',str(engine),*args],check=True,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=30).stdout
 try:
  if p['name']!='naga' or p['version']!='30.0.1' or Path(p['manifest_path']).resolve()!=manifest or manifest.is_symlink() or path.is_symlink():return False
  if git('rev-parse','HEAD').strip().decode()!=PINS['engine_commit']:return False
  if git('rev-parse','HEAD:third_party/naga').strip()!=b'6cff9e034a1e0e1de644231c8ed6b72af29ea473':return False
  if git('rev-parse','HEAD:third_party/naga/Cargo.toml').strip()!=b'23346620c4df69305b6572c1478942eb6bc870de':return False
  if sha(manifest)!='00f66d135eba8611772149f2d2eb2714c7df275d97eeded495db1793d7ebe1a4':return False
  if git('status','--porcelain=v1','--untracked-files=all','--ignored=matching','--','third_party/naga'):return False
  flags=git('ls-files','-v','-z','--','third_party/naga').split(b'\0')
  if len(flags)<=1 or any(not row.startswith(b'H ') for row in flags if row):return False
  git('diff','--quiet','HEAD','--','third_party/naga')
  pkg=tomllib.loads(manifest.read_text())['package']
  return pkg['name']=='naga' and pkg['version']=='30.0.1' and pkg['license']=='MIT OR Apache-2.0' and tomllib.loads((engine/'Cargo.toml').read_text())['patch']['crates-io']['naga']=={'path':'third_party/naga'}
 except (OSError,ValueError,TypeError,KeyError,subprocess.SubprocessError):return False

def audit(meta,engine,sdk,orbital,lock,reference,delta=None):
 engine,sdk,orbital=(Path(x).resolve() for x in (engine,sdk,orbital))
 packages={p['id']:p for p in meta['packages']};nodes={n['id']:n for n in meta['resolve']['nodes']}
 def locate(path):
  matched=[p for p in packages.values() if Path(p['manifest_path']).resolve()==path]
  require(len(matched)==1,'missing/duplicate actual package at '+str(path));return matched[0]['id']
 def feat(i):return set(nodes[i]['features'])
 def closure(root):
  seen=set();todo=[root]
  while todo:
   i=todo.pop()
   if i in seen:continue
   require(i in nodes and i in packages,'invalid graph node');seen.add(i)
   for dep in nodes[i]['deps']:
    require(isinstance(dep.get('dep_kinds'),list) and dep['dep_kinds'],'missing dependency-kind evidence')
    if any(k.get('kind') is None for k in dep['dep_kinds']):todo.append(dep['pkg'])
  return seen
 client=locate(engine/'crates/horizon-client/Cargo.toml')
 new_sdk={locate(sdk/f'crates/{name}/Cargo.toml') for name in ('horizon-mod-api','horizon-core','horizon-mod-package','horizon-mod-wasm','horizon-mod-runtime')}
 wasm=locate(sdk/'crates/horizon-mod-wasm/Cargo.toml');old_orbital=locate(orbital/'crates/horizon-mods/Cargo.toml')
 active=closure(client);require(new_sdk<=active,'actual iOS client does not link all selected SDK aliases');require(old_orbital in active and packages[old_orbital]['name']=='horizon-orbital-runtime','existing Orbital path lost')
 # Actual active catalogue dependency must use independent official signed
 # Git revision, never the older workspace path or source-test extracted crate.
 sign=[d['pkg'] for d in nodes[client]['deps'] if d.get('name')=='pe_registry_sign' and any(k.get('kind') is None for k in d['dep_kinds'])]
 require(len(sign)==1 and packages[sign[0]]['name']=='horizon-release-sign','active signed registry alias missing')
 signed='git+https://github.com/horizon-rust/horizon.git?rev='+PINS['signed_registry_commit']+'#'+PINS['signed_registry_commit']
 require(packages[sign[0]].get('source')==signed,'official signed registry exact Git source drift')

 require({'pe-original-code-runtime','pe-orbital-preview'}<=feat(client),'actual client production features missing')
 require(not ({'hpe-world-probe','pe-original-proof'}&feat(client)),'lab or diagnostic Game feature enabled')
 require(not any(packages[i]['name'] in LAB or any(x in packages[i]['manifest_path'] for x in ('/world-lab/','/recipe-lab/','/bridge-lab/')) for i in active),'lab package linked')
 require('mobile-wasmi' in feat(wasm) and not ({'default','desktop-wasmtime','test-copy-probe','runtime-fixture'}&feat(wasm)),'new SDK feature is not strict production mobile')
 scoped_api=locate(sdk/'crates/horizon-mod-api/Cargo.toml');scoped_vocab=locate(sdk/'crates/horizon-mod-vocab/Cargo.toml')
 require(scoped_api in active and scoped_vocab in active and all('hpe-scoped-original' in feat(i) for i in (wasm,scoped_api,scoped_vocab)),'active original scoped generation feature absent')
 require(not any('wasm-guest' in feat(i) for i in (scoped_api,scoped_vocab)),'native generation selected guest ABI feature')
 sdk_tree=set().union(*(closure(i) for i in new_sdk));require(sdk_tree<=active,'different SDK graph')
 require(not any(packages[i]['name'].startswith('wasmtime') or packages[i]['name'] in NATIVE_COMPILERS for i in sdk_tree),'native compiler/Wasmtime in new SDK subtree')
 interp=[i for i in sdk_tree if packages[i]['name']=='wasmi'];require(len(interp)==1 and packages[interp[0]]['version']=='2.0.6','wrong effective Wasmi version')
 require(INTERPRETER_FEATURES<=feat(interp[0]) and 'wat' not in feat(interp[0]),'interpreter feature drift')
 for name in ('wasmi_core','wasmi_ir','wasmi_collections'):
  v=[i for i in sdk_tree if packages[i]['name']==name];require(len(v)==1 and packages[v[0]]['version']=='2.0.6','wrong '+name+' version')
 legacy=[i for i in active if packages[i]['name']=='wasmtime'];require(len(legacy)==1 and packages[legacy[0]]['version']=='36.0.25','existing Orbital Wasmtime pin changed or another runtime active')
 require(legacy[0] in closure(old_orbital) and {'pulley','runtime','std','component-model'}<=feat(legacy[0]) and not ({'cranelift','winch','parallel-compilation'}&feat(legacy[0])),'old Orbital runtime not pinned Pulley')
 require(not any(packages[i]['name'] in NATIVE_COMPILERS for i in active),'native target compiler linked')
 # Preserve actual verified r6 new SDK registry identities, never accept an
 # uncontrolled Cargo resolution. A production-only dependency delta may be
 # explicitly reviewed and pinned separately; it never waives active graph checks.
 exact=lock_index(lock);known=lock_index(reference);approved={}
 if delta:
  for x in json.loads(Path(delta).read_text())['deltas']:
   k=(x['name'],x['version'],x['source']);require(k not in approved and isinstance(x.get('reason'),str) and x['reason'].strip(),'unreviewed duplicate/delta');approved[k]=x['checksum']
 used=set();diff=[]
 for i in sorted(sdk_tree):
  p=packages[i];src=p.get('source')
  if src is None:
   require(Path(p['manifest_path']).resolve().is_relative_to(sdk) or exact_pinned_naga(engine,p),'new SDK traverses unexpected local source: '+p['name']);continue
  k=(p['name'],p['version'],src);require(k in exact and exact[k],'active dependency missing checksum lock pin: '+str(k));value=exact[k]
  if known.get(k)==value:continue
  if approved.get(k)==value:used.add(k);continue
  diff.append({'name':k[0],'version':k[1],'source':k[2],'checksum':value,'reason':'REVIEW REQUIRED (not approved by r6 reference)'})
 require(not diff,'new SDK dependency delta requires review:\n'+json.dumps(diff,indent=2,sort_keys=True));require(used==set(approved),'unused approved delta; exact source graph changed')
 return {'client_active_normal_packages':len(active),'sdk_active_normal_packages':len(sdk_tree),'wasmi':'2.0.6','orbital_pulley_wasmtime':'36.0.25','target_native_compiler':False,'r6_registry_identity_deltas':len(used)}

def main():
 p=argparse.ArgumentParser();p.add_argument('metadata',type=Path);p.add_argument('engine',type=Path);p.add_argument('sdk',type=Path);p.add_argument('orbital',type=Path);p.add_argument('lock',type=Path);p.add_argument('--delta',type=Path);a=p.parse_args();ref=HERE/'r6-reference.Cargo.lock';require(sha(ref)==PINS['r6_lock_sha256'],'r6 reference lock digest mismatch')
 try:r=audit(json.loads(a.metadata.read_text()),a.engine,a.sdk,a.orbital,a.lock,ref,a.delta)
 except (GraphError,KeyError,ValueError) as e:raise SystemExit('STOP active iOS graph: '+str(e))
 print('HPE_IOS_ACTIVE_GRAPH_VERIFIED '+json.dumps(r,sort_keys=True))
if __name__=='__main__':main()
