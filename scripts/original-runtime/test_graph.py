#!/usr/bin/env python3
"""Synthetic negative graph-policy tests (not actual production Cargo metadata)."""
import copy,json,tempfile,tomllib,unittest
from pathlib import Path
from check_graph import audit,GraphError,HERE
from stage_engine import add_deps
REG='registry+https://github.com/rust-lang/crates.io-index'
class Fixture:
 def __init__(self,tmp):
  self.root=Path(tmp);self.engine=self.root/'engine';self.sdk=self.root/'hpe-sdk';self.orbital=self.root/'orbital-engine';self.packages=[];self.nodes=[]
  self.add('client','horizon-client','0.1.0',self.engine/'crates/horizon-client/Cargo.toml',['pe-original-code-runtime','pe-orbital-preview'])
  for n in ('horizon-mod-api','horizon-core','horizon-mod-package','horizon-mod-wasm','horizon-mod-runtime'):
   self.add(n,n,'0.1.0',self.sdk/f'crates/{n}/Cargo.toml',['mobile-wasmi','hpe-scoped-original'] if n=='horizon-mod-wasm' else ['hpe-scoped-original'] if n=='horizon-mod-api' else []);self.edge('client',n)
  self.add('horizon-mod-vocab','horizon-mod-vocab','0.1.0',self.sdk/'crates/horizon-mod-vocab/Cargo.toml',['hpe-scoped-original']);self.edge('horizon-mod-api','horizon-mod-vocab')
  self.add('orbital','horizon-orbital-runtime','0.1.0',self.orbital/'crates/horizon-mods/Cargo.toml',['runtime']);self.edge('client','orbital')
  self.add('oldwasmtime','wasmtime','36.0.25',self.root/'registry/wasmtime36/Cargo.toml',['runtime','std','component-model','pulley'],REG);self.edge('orbital','oldwasmtime')
  for n in ('wasmi','wasmi_core','wasmi_ir','wasmi_collections'):
   self.add(n,n,'2.0.6',self.root/f'registry/{n}/Cargo.toml',['stable','std','validate','portable-dispatch','simd','extra-checks'] if n=='wasmi' else [],REG);self.edge('horizon-mod-wasm' if n=='wasmi' else 'wasmi',n)
  self.add('signed','horizon-release-sign','0.1.0',self.root/'git/horizon-release-sign/Cargo.toml',[], 'git+https://github.com/horizon-rust/horizon.git?rev=aa3b2806e9b0b857774d1360fae760c90649a315#aa3b2806e9b0b857774d1360fae760c90649a315');self.edge('client','signed');self.node('client')['deps'][-1]['name']='pe_registry_sign'
  self.add('dormant','wasmtime','50.0.4',self.root/'registry/wasmtime50/Cargo.toml',['cranelift'],REG)
  self.add('compiler','cranelift-codegen','0.1.0',self.root/'registry/cranelift/Cargo.toml',[],REG)
  self.add('lab','hpe-recipe-projection-lab','0.1.0',self.root/'recipe-lab/Cargo.toml',[])
  self.ref=HERE/'r6-reference.Cargo.lock';self.lock=self.root/'Cargo.lock'
  reference=tomllib.loads(self.ref.read_text());entries=[]
  for p in self.packages:
   if p['source']:
    old=next((x for x in reference['package'] if (x['name'],x['version'],x.get('source'))==(p['name'],p['version'],p['source'])),None)
    entries.append((p['name'],p['version'],p['source'],old['checksum'] if old else 'ab'*32))
  self.lock.write_text('version=4\n'+''.join('\n[[package]]\nname='+json.dumps(n)+'\nversion='+json.dumps(v)+'\nsource='+json.dumps(s)+'\nchecksum='+json.dumps(c)+'\n' for n,v,s,c in entries))
 def add(self,id,name,version,path,features,source=None):
  self.packages.append({'id':id,'name':name,'version':version,'manifest_path':str(path),'source':source});self.nodes.append({'id':id,'features':features,'deps':[]})
 def node(self,i):return next(n for n in self.nodes if n['id']==i)
 def pkg(self,i):return next(p for p in self.packages if p['id']==i)
 def edge(self,src,dst,kind=None):self.node(src)['deps'].append({'pkg':dst,'dep_kinds':[{'kind':kind,'target':None}]})
 def audit(self,delta=None):return audit({'packages':self.packages,'resolve':{'nodes':self.nodes}},self.engine,self.sdk,self.orbital,self.lock,self.ref,delta)
class GraphTests(unittest.TestCase):
 def setUp(self):self.tmp=tempfile.TemporaryDirectory();self.f=Fixture(self.tmp.name)
 def tearDown(self):self.tmp.cleanup()
 def test_valid_dormant_desktop_lock_entry_not_linked(self):self.assertEqual(self.f.audit()['wasmi'],'2.0.6')
 def test_build_only_dependency_not_target(self):self.f.edge('horizon-mod-wasm','dormant','build');self.assertEqual(self.f.audit()['orbital_pulley_wasmtime'],'36.0.25')
 def test_new_desktop_feature_refused(self):self.f.node('horizon-mod-wasm')['features'].append('desktop-wasmtime');self.assertRaises(GraphError,self.f.audit)
 def test_missing_scoped_feature_refused(self):
  for n in ('horizon-mod-api','horizon-mod-vocab','horizon-mod-wasm'):
   self.f.node(n)['features'].remove('hpe-scoped-original');self.assertRaises(GraphError,self.f.audit);self.f.node(n)['features'].append('hpe-scoped-original')
 def test_presenter_feature_refused(self):self.f.node('client')['features'].append('pe-original-proof');self.assertRaises(GraphError,self.f.audit)
 def test_guest_feature_refused(self):self.f.node('horizon-mod-api')['features'].append('wasm-guest');self.assertRaises(GraphError,self.f.audit)
 def test_test_feature_refused(self):self.f.node('horizon-mod-wasm')['features'].append('test-copy-probe');self.assertRaises(GraphError,self.f.audit)
 def test_unexpected_wasmtime_refused(self):self.f.edge('horizon-mod-wasm','dormant');self.assertRaises(GraphError,self.f.audit)
 def test_native_target_compiler_refused(self):self.f.edge('oldwasmtime','compiler');self.assertRaises(GraphError,self.f.audit)
 def test_old_orbital_compiler_feature_refused(self):self.f.node('oldwasmtime')['features'].append('cranelift');self.assertRaises(GraphError,self.f.audit)
 def test_wrong_wasmi_version_refused(self):self.f.pkg('wasmi')['version']='2.0.7';self.assertRaises(GraphError,self.f.audit)
 def test_wrong_wasmi_checksum_refused(self):s=self.f.lock.read_text();ref=tomllib.loads(self.f.ref.read_text());c=next(p['checksum'] for p in ref['package'] if p['name']=='wasmi' and p['version']=='2.0.6');self.f.lock.write_text(s.replace(c,'0'*64));self.assertRaises(GraphError,self.f.audit)
 def test_lab_refused(self):self.f.edge('client','lab');self.assertRaises(GraphError,self.f.audit)
 def test_wrong_signed_verifier_refused(self):self.f.pkg('signed')['source']='git+https://github.com/horizon-rust/horizon.git?rev=wrong#wrong';self.assertRaises(GraphError,self.f.audit)
 def test_wrong_sdk_path_refused(self):self.f.pkg('horizon-mod-wasm')['manifest_path']=str(self.f.root/'untrusted/Cargo.toml');self.assertRaises(GraphError,self.f.audit)
 def test_missing_production_feature_refused(self):self.f.node('client')['features'].remove('pe-original-code-runtime');self.assertRaises(GraphError,self.f.audit)
 def test_explicit_unused_delta_refused(self):p=self.f.root/'delta.json';p.write_text(json.dumps({'deltas':[{'name':'fake','version':'1','source':REG,'checksum':'a'*64,'reason':'not active'}]}));self.assertRaises(GraphError,self.f.audit,p)
class ManifestTests(unittest.TestCase):
 def test_actual_dependency_alias_shape(self):
  s='''[dependencies]\nserde="1"\nserde_json="1"\nzip="9"\nsha2="0.10"\npe_registry_sign="1"\npe_registry_tempfile={package="tempfile",version="3"}\n[features]\npe-orbital-preview=[]\n'''
  actual=tomllib.loads(add_deps(s));self.assertEqual(actual['dependencies']['sdk_wasm']['features'],['mobile-wasmi']);self.assertFalse(actual['dependencies']['sdk_wasm']['default-features']);self.assertIn('dep:libc',actual['features']['pe-original-code-runtime']);self.assertNotIn('tempfile',actual['dependencies']);self.assertIn('pe-orbital-preview',actual['features'])
  self.assertRaises(SystemExit,add_deps,add_deps(s))
if __name__=='__main__':unittest.main(verbosity=2)
