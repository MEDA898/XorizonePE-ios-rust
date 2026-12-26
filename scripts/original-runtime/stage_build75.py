#!/usr/bin/env python3
"""Verified additive native iOS IME and foreground budget overlay (internal build only)."""
from pathlib import Path
import hashlib,json,os,subprocess,sys,tarfile,tempfile,tomllib
import stage_reentry as prior_stage
import stage_sdk
HERE=Path(__file__).resolve().parent
BASE='5a9ada870d8ee0e184d960a05620b01eddc97a62'
MANIFEST_SHA='c22ac1e82445520c228c768b0682da2e5ede2d428483c88f96c47284beebe599'
W='src/platform_impl/ios/view.rs'
def enc(a):return (json.dumps(a,sort_keys=True,indent=2)+'\n').encode()
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def fail(ok,why):
 if not ok:raise SystemExit('STOP Build75 native IME/foreground: '+why)
def git(tree,*args):return subprocess.check_output(['git','-C',str(tree),*args],text=True).strip()
def rootpath(tree,n):
 p=Path(n);f=tree/p
 fail(not p.is_absolute() and '..' not in p.parts and not f.is_symlink() and f.resolve().is_relative_to(tree.resolve()),'unsafe source path '+str(n))
 return f
def check(tree,rows):
 for n,h in rows.items():
  p=rootpath(tree,n);fail(p.is_file() and sha(p)==h,'exact source mismatch '+n)
def bundle():
 p=HERE/'build75-source.json'
 fail(sha(p)==MANIFEST_SHA,'exact candidate manifest mismatch')
 m=json.loads(p.read_bytes())
 fail(m['schema']==1 and m['base_commit']==BASE and m['internal_test_build']==75 and m['iphone_verified'] is False,'candidate identity drift')
 p0=prior_stage.bundle()
 fail(m['prior_reentry_source_sha256']==prior_stage.REENTRY_MANIFEST_SHA and m['engine_lock_sha256']==prior_stage.LOCK,'prior verified source or lock changed')
 fail(m['prior_reentry_receipt_sha256']==hashlib.sha256(enc(prior_stage.expected_receipt(p0))).hexdigest(),'prior verified receipt changed')
 rows=m['sdk_changes'];fail(set(rows)=={'crates/horizon-mod-wasm/src/mobile_budget.rs','crates/horizon-mod-wasm/src/mobile_runtime.rs'},'unexpected native SDK changes')
 prior_stage.allowed_rows(rows)
 fail(all(r['before']==p0['combined_sdk_files'][n] for n,r in rows.items()),'prior SDK input drift')
 w=m['winit'];fail(w['name']=='winit' and w['version']=='0.30.13' and w['source']=='registry+https://github.com/rust-lang/crates.io-index' and w['path']==W and w['checksum']=='a6755fa58a9f8350bd1e472d4c3fcc25f824ec358933bba33306d0b63df5978d','locked upstream Winit changed')
 lock=tomllib.loads((HERE/'engine.Cargo.lock').read_text())
 sel=[x for x in lock['package'] if x['name']==w['name'] and x['version']==w['version'] and x.get('source')==w['source']]
 fail(len(sel)==1 and sel[0]['checksum']==w['checksum'],'Winit lock pin absent or changed')
 for fname,digest in [('build75-ime-sdk.patch',m['sdk_patch_sha256']),('build75-winit-ios.patch',w['patch_sha256'])]:
  f=HERE/fname;fail(f.is_file() and not f.is_symlink() and sha(f)==digest,'patch bytes drift '+fname)
 return m,p0
def expected_receipt(m,p0):
 sdk=dict(p0['combined_sdk_files']);sdk.update({n:r['after'] for n,r in m['sdk_changes'].items()})
 return {'schema':1,'build75_source_sha256':MANIFEST_SHA,'build74_commit':BASE,'prior_reentry_receipt_sha256':m['prior_reentry_receipt_sha256'],'engine_files':p0['combined_engine_files'],'sdk_files':sdk,'winit':m['winit'],'engine_lock_sha256':prior_stage.LOCK,'original_guest_layout':p0['original_guest_layout'],'official_std_sha256':p0['official_std_sha256'],'iphone_verified':False}
def apply_patch(tree,patch,rows):
 check(tree,{n:r['before'] for n,r in rows.items()})
 stats=git(tree,'apply','--numstat',str(patch)).splitlines();got={}
 for line in stats:
  a,b,n=line.split('\t',2);fail(a.isdecimal() and b.isdecimal() and n not in got,'non-source or duplicate patch member');got[n]=(a,b)
 fail(set(got)==set(rows),'reviewed patch path set drift')
 for opts in (['--check'],[]): subprocess.run(['git','-C',str(tree),'apply','--whitespace=nowarn',*opts,str(patch)],check=True)
 check(tree,{n:r['after'] for n,r in rows.items()})
def winit_source(meta,m,post):
 w=m['winit'];data=json.loads(Path(meta).read_bytes());sel=[p for p in data['packages'] if p.get('name')==w['name'] and p.get('version')==w['version'] and p.get('source')==w['source']]
 fail(len(sel)==1,'locked selected Winit identity absent/ambiguous')
 p=sel[0];fail(any(n.get('id')==p['id'] for n in data['resolve']['nodes']),'Winit is not in actual resolved target graph')
 crate=Path(p['manifest_path']).parent;cargo=Path(os.environ.get('CARGO_HOME',str(Path.home()/'.cargo'))).resolve()
 registry=cargo/'registry';fail(crate.name=='winit-0.30.13' and crate.resolve().parent.parent==(registry/'src').resolve(),'unexpected Winit registry source path')
 archive=registry/'cache'/crate.parent.name/(crate.name+'.crate')
 fail(archive.is_file() and not archive.is_symlink() and sha(archive)==w['checksum'],'upstream Winit archive checksum mismatch')
 with tarfile.open(archive,'r:gz') as t:
  f=t.extractfile(crate.name+'/'+W);fail(f is not None and hashlib.sha256(f.read()).hexdigest()==w['before'],'archive source does not match expected pinned code')
 check(crate,{W:w['after'] if post else w['before']})
 return crate
def verify_winit(meta,m):
 winit_source(meta,m,True)
def replay(sdk,m,p0,sdk_receipt):
 # Independently replay the same upstream tracked files and both native layers.
 # Check all 43 real touched files, not only the two newly changed files.
 p=stage_sdk.verify_source_bundle();prev=json.loads(sdk_receipt.read_bytes())
 fail(set(prev['files'])==stage_sdk.TRACKED|stage_sdk.ADDED,'prior official SDK receipt scope changed')
 rows=p0['sdk_changes'];extra={n for n,r in rows.items() if r['before'] is not None and n not in stage_sdk.ADDED}
 tracked=stage_sdk.TRACKED|extra;added=stage_sdk.ADDED|{n for n,r in rows.items() if r['before'] is None}
 fail(set(m['sdk_changes']).issubset(tracked|added),'new SDK paths outside exact reviewed prior stage')
 fail(set(git(sdk,'diff','--name-only',prior_stage.SDK_COMMIT).splitlines())==tracked,'unexpected actual SDK tracked changes')
 fail(set(git(sdk,'ls-files','--others','--exclude-standard').splitlines())==added,'unexpected actual SDK added sources')
 with tempfile.TemporaryDirectory(prefix='hpe-build75-sdk-replay-') as name:
  tmp=Path(name);subprocess.run(['git','-C',str(tmp),'init','-q'],check=True)
  for n in sorted(tracked):
   f=prior_stage.rootpath(tmp,n);f.parent.mkdir(parents=True,exist_ok=True)
   f.write_bytes(subprocess.check_output(['git','-C',str(sdk),'show',prior_stage.SDK_COMMIT+':'+n]))
  fail(stage_sdk.apply_exact(tmp,p)==prev['files'],'independent original SDK source replay differs')
  prior_stage.apply_patch(tmp,'sdk',rows);prior_stage.check_files(tmp,p0['combined_sdk_files'])
  apply_patch(tmp,HERE/'build75-ime-sdk.patch',m['sdk_changes'])
  prior_stage.check_files(tmp,expected_receipt(m,p0)['sdk_files'])
def verify(engine,sdk_receipt,reentry_receipt,receipt,meta,m,p0):
 sdk=engine.parent/'hpe-sdk';prior_stage.base(engine,sdk,p0,sdk_receipt)
 fail(reentry_receipt.is_file() and sha(reentry_receipt)==m['prior_reentry_receipt_sha256'] and json.loads(reentry_receipt.read_bytes())==prior_stage.expected_receipt(p0),'old 65/43 stage receipt drift')
 e=expected_receipt(m,p0)
 fail(receipt.is_file() and not receipt.is_symlink() and json.loads(receipt.read_bytes())==e,'new stage receipt drift')
 prior_stage.check_files(engine,e['engine_files']);prior_stage.check_files(sdk,e['sdk_files']);prior_stage.feature(engine,sdk)
 fail(sha(engine/'Cargo.lock')==prior_stage.LOCK,'reviewed production lock changed')
 replay(sdk,m,p0,sdk_receipt);verify_winit(meta,m)
 print('HPE_BUILD75_NATIVE_STAGE_VERIFIED unchanged_engine=65 reviewed_sdk=43 changed_sdk=2 winit_ios=1 finite_100ms=true iphone_verified=false')
def negative(fn):
 try:fn()
 except (SystemExit,subprocess.CalledProcessError):return
 raise AssertionError('tamper was not rejected')
def fixture_test(sdk,crate,m):
 # Scratch copies only. Never alter the actual staged sources in tests.
 with tempfile.TemporaryDirectory(prefix='hpe-build75-negative-') as name:
  work=Path(name)
  for label,tree,patch,rows in [('sdk',sdk,HERE/'build75-ime-sdk.patch',m['sdk_changes']),('winit',crate,HERE/'build75-winit-ios.patch',{W:{'before':m['winit']['before'],'after':m['winit']['after']}})]:
   dst=work/label;dst.mkdir();subprocess.run(['git','-C',str(dst),'init','-q'],check=True)
   for n in rows:
    file=dst/n;file.parent.mkdir(parents=True,exist_ok=True);file.write_bytes((tree/n).read_bytes())
   n=next(iter(rows));original=(dst/n).read_bytes();(dst/n).write_bytes(original+b'\n// tamper\n')
   negative(lambda:apply_patch(dst,patch,rows));(dst/n).write_bytes(original)
   apply_patch(dst,patch,rows)
   negative(lambda:apply_patch(dst,patch,rows)) # repeated unauthorized apply
   (dst/n).write_bytes((dst/n).read_bytes()+b'\n// tamper\n')
   negative(lambda:check(dst,{k:r['after'] for k,r in rows.items()}))
 print('HPE_BUILD75_TAMPER_CONTROLS_PASS')
def stage(engine,sdk_receipt,reentry_receipt,receipt,meta,m,p0):
 sdk=engine.parent/'hpe-sdk';prior_stage.verify(engine,sdk,p0,sdk_receipt,reentry_receipt)
 fail(receipt.is_absolute() and not receipt.exists() and not receipt.is_relative_to(engine) and not receipt.is_relative_to(sdk),'fresh separate receipt required')
 crate=winit_source(meta,m,False);fixture_test(sdk,crate,m)
 apply_patch(sdk,HERE/'build75-ime-sdk.patch',m['sdk_changes'])
 apply_patch(crate,HERE/'build75-winit-ios.patch',{W:{'before':m['winit']['before'],'after':m['winit']['after']}})
 receipt.write_bytes(enc(expected_receipt(m,p0)))
 verify(engine,sdk_receipt,reentry_receipt,receipt,meta,m,p0)
if __name__=='__main__':
 m,p0=bundle()
 if len(sys.argv)==3 and sys.argv[1]=='verify-winit':
  verify_winit(Path(sys.argv[2]),m);print('HPE_ACTUAL_RESOLVED_WINIT_SOURCE_VERIFIED')
 else:
  fail(len(sys.argv)==7 and sys.argv[1] in ('apply','verify'),'expected apply|verify engine sdk_receipt reentry_receipt build75_receipt target_metadata')
  args=[Path(x).resolve() for x in sys.argv[2:]]
  (stage if sys.argv[1]=='apply' else verify)(*args,m,p0)
