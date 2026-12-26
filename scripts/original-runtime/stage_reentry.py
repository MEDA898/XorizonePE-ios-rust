#!/usr/bin/env python3
"""Stage and independently verify the reviewed production owner generation overlay.
Run after existing exact Build72 stage_sdk/stage_engine + viewport/JEI patches.
No Linux presenter, captured signed catalogue transport, guest, lock or test
feature. The original source/lock/signature and graph gates remain mandatory.
"""
from pathlib import Path
import hashlib,json,sys,tempfile,subprocess,re,tomllib
import stage_sdk
HERE=Path(__file__).resolve().parent
REENTRY_MANIFEST_SHA='63efad4435aff07b315f2b227d22a8f4edb8bab166ccfef8fa6571aadb449d7b'
ENGINE_COMMIT='69462f01ee04c2d1040eb553fdbfc70217f71ff3';SDK_COMMIT='7ec3f5b46c2cd06bff377e8080bffef3e7edff19';LOCK='7b309ee4f9cb8486b8f6fdc5dc481a1aea9d71126ed264f7dcca60d319d2b36c'
CARGO='crates/horizon-client/Cargo.toml'
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def fail(ok,why):
 if not ok:raise SystemExit('STOP production HMOD reentry: '+why)
def git(tree,*args):return subprocess.check_output(['git','-C',str(tree),*args],text=True).strip()
def rootpath(tree,n):
 p=Path(n);fail(not p.is_absolute() and p.as_posix()==n and '..' not in p.parts and n.startswith('crates/') and p.suffix in {'.rs','.toml','.in'},'unexpected source path '+n)
 f=tree/p;fail(not f.is_symlink() and f.resolve().is_relative_to(tree.resolve()),'unexpected source symlink or escaped path '+n);return f
def current(tree,n):p=rootpath(tree,n);return sha(p) if p.is_file() else None
def check_files(tree,rows):
 for n,h in rows.items():fail(current(tree,n)==h,'exact source mismatch '+n)
def allowed_rows(rows):
 for n,row in rows.items():
  fail(set(row)=={'before','after'} and row['before']!=row['after'],'empty/unexpected source delta '+n)
  fail(row['before'] is None or re.fullmatch('[a-f0-9]{64}',row['before']),'invalid before digest')
  fail(re.fullmatch('[a-f0-9]{64}',row['after']) is not None,'invalid after digest')
def bundle():
 p=HERE/'reentry-source.json';fail(sha(p)==REENTRY_MANIFEST_SHA,'exact reviewed manifest digest mismatch')
 m=json.loads(p.read_text());fail(m['schema']==1 and m['base_release']=='e0f72cb0a08a59eb5a3ef818a20733b66cc66470' and m['base_qa_run_id']==51895380945 and m['base_qa_receipts_zip_sha256']=='547d83f6c776e91ae41d5a1ea5e2f8823e72656924df3c6b12c30892a5aaf6c4' and m['physical_iphone_verified'] is False,'reviewed native evidence identity')
 fail(len(m['qa_source_layers'])==7 and len(m['engine_changes'])==29 and len(m['sdk_changes'])==26 and len(m['combined_engine_files'])==65 and len(m['combined_sdk_files'])==43,'reviewed source counts drift')
 for typ in ('engine','sdk'):
  allowed_rows(m[typ+'_changes']);fail(sha(HERE/('reentry-'+typ+'.patch'))==m[typ+'_patch_sha256'],'reviewed patch digest mismatch '+typ)
 fail(m['original_guest_layout']=='ffd44b2f4c3ef9db' and m['official_std_sha256']=='3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc','official guest/std pin drift')
 return m
def apply_patch(tree,typ,rows):
 p=HERE/('reentry-'+typ+'.patch');check_files(tree,{n:r['before'] for n,r in rows.items()})
 stats=git(tree,'apply','--numstat',str(p)).splitlines();got={}
 for line in stats:
  a,b,n=line.split('\t',2);fail(a.isdecimal() and b.isdecimal() and n not in got,'non-source or duplicate patch member');got[n]=(a,b)
 fail(set(got)==set(rows),'reviewed patch path set drift')
 for options in (['--check'],[]):
  subprocess.run(['git','-C',str(tree),'apply','--whitespace=nowarn',*options,str(p)],check=True)
 check_files(tree,{n:r['after'] for n,r in rows.items()})
def build72(m):
 # Exact previous release layers remain mandatory, not reimplemented.
 host=HERE.parent.parent
 fail(sha(HERE/'production-source.json')==m['base_engine_manifest'],'previous engine manifest drift')
 fail(sha(HERE/'engine.Cargo.lock')==LOCK,'reviewed dependency lock drift')
 fail(sha(host/'ios/HPEGameViewport.swift')==m['build72_viewport_swift_sha256'],'Build72 Swift geometry lost')
 post={}
 for patch,ph,receipt,rh in m['build72_pins']:
  fail(sha(host/'patches'/patch)==ph and sha(host/'scripts'/receipt)==rh,'Build72 patch or file receipt changed')
  for n,row in json.loads((host/'scripts'/receipt).read_text()).items():post[n]=row['after']
 return post
def feature(engine,sdk):
 t=tomllib.loads((engine/CARGO).read_text());required={'dep:sdk_api','dep:sdk_core','dep:sdk_package','dep:sdk_wasm','dep:sdk_runtime','dep:libc','sdk_api/hpe-scoped-original','sdk_wasm/hpe-scoped-original'}
 fail(set(t['features']['pe-original-code-runtime'])==required and 'pe-original-proof' not in t['features'] and 'hpe-world-probe' not in t['features'],'scoped production feature not selected or diagnostic feature active')
 fail(t['dependencies']['sdk_wasm']['features']==['mobile-wasmi'] and t['dependencies']['sdk_wasm']['default-features'] is False,'interpreter selection changed')
 fail(t['dependencies']['pe_registry_sign']['git']=='https://github.com/horizon-rust/horizon.git' and t['dependencies']['pe_registry_sign']['rev']=='aa3b2806e9b0b857774d1360fae760c90649a315','official signed registry dependency changed')
 for crate in ('horizon-mod-api','horizon-mod-vocab','horizon-mod-wasm'):
  c=tomllib.loads((sdk/'crates'/crate/'Cargo.toml').read_text());fail('hpe-scoped-original' in c['features'],'missing native-only owner API '+crate)
def base(engine,sdk,m,prior):
 fail(engine.name=='engine' and sdk.name=='hpe-sdk' and git(engine,'rev-parse','HEAD')==ENGINE_COMMIT and git(sdk,'rev-parse','HEAD')==SDK_COMMIT,'original engine/SDK ref changed')
 stage_sdk.verify_source_bundle();stage_sdk.verify_checkout(sdk,False);stage_sdk.verify_feature_pin(sdk)
 fail(prior.is_absolute() and prior.is_file() and sha(prior)==m['base_sdk_receipt_sha256'],'previous official SDK receipt missing or changed')
 fail(sha(engine/'Cargo.lock')==LOCK,'production lock changed')
 build72(m)
def verify_sdk_replay(sdk,m,prior):
 # Replay the previous exact official SDK source stage on actual tracked bytes
 # from the pinned SDK commit (only reviewed Rust/manifest paths, no media).
 # Then replay new immutable delta; compare the entire actual touched set.
 p=stage_sdk.verify_source_bundle();prev=json.loads(prior.read_text())
 fail(prev['schema']==1 and prev['sdk_commit']==SDK_COMMIT and prev['pins_sha256']==sha(HERE/'pins.json') and set(prev['files'])==stage_sdk.TRACKED|stage_sdk.ADDED,'previous official SDK receipt contents')
 rows=m['sdk_changes'];extra={n for n,r in rows.items() if r['before'] is not None and n not in stage_sdk.ADDED}
 with tempfile.TemporaryDirectory(prefix='hpe-reentry-sdk-replay-') as name:
  tmp=Path(name);subprocess.run(['git','-C',str(tmp),'init','-q'],check=True)
  for n in sorted(stage_sdk.TRACKED|extra):
   f=rootpath(tmp,n);f.parent.mkdir(parents=True,exist_ok=True)
   f.write_bytes(subprocess.check_output(['git','-C',str(sdk),'show',SDK_COMMIT+':'+n]))
  expected=stage_sdk.apply_exact(tmp,p)
  fail(expected==prev['files'],'independent previous official SDK source replay differs')
  apply_patch(tmp,'sdk',rows)
  check_files(tmp,m['combined_sdk_files'])
  tracked=stage_sdk.TRACKED|extra
  added=stage_sdk.ADDED|{n for n,r in rows.items() if r['before'] is None}
  fail(set(git(sdk,'diff','--name-only',SDK_COMMIT).splitlines())==tracked,'unexpected actual SDK tracked changes')
  fail(set(git(sdk,'ls-files','--others','--exclude-standard').splitlines())==added,'unexpected actual SDK added sources')
  check_files(sdk,m['combined_sdk_files'])
def expected_receipt(m):
 return {'schema':1,'reentry_source_sha256':REENTRY_MANIFEST_SHA,'prior_sdk_stage_sha256':m['base_sdk_receipt_sha256'],'engine_files':m['combined_engine_files'],'sdk_files':m['combined_sdk_files'],'base_native_qa_run':m['base_qa_run_id'],'base_native_qa_receipt':m['base_qa_receipts_zip_sha256'],'lock_sha256':LOCK,'iphone_verified':False}
def verify(engine,sdk,m,prior,receipt):
 base(engine,sdk,m,prior);fail(receipt.is_file() and json.loads(receipt.read_text())==expected_receipt(m),'reviewed reentry stage receipt drift')
 check_files(engine,m['combined_engine_files']);verify_sdk_replay(sdk,m,prior);feature(engine,sdk)
 for f in ('crates/horizon-client/src/pe_proof_ffi.rs','crates/horizon-client/src/game/pe_original_proof.rs'):
  fail(not (engine/f).exists(),'diagnostic player presenter source present')
 for n in m['combined_engine_files']:
  if not n.endswith('.rs'):continue
  t=(engine/n).read_text();fail(not any(x in t for x in ('pe-original-proof','HPE_SIGNED_REPLAY_ROOT','HPE_PROOF_SEAL_FILE','B9_REAL_WORLD','B14_VERIFIED_CATALOG','hpe_writer_core')),'diagnostic code present '+n)
 print('HPE_PRODUCTION_ORIGINAL_REENTRY_STAGE_VERIFIED engine_files=65 sdk_files=43 lock_unchanged=true native_owner_generation=true iphone_verified=false')
def stage(engine,sdk,m,prior,receipt):
 base(engine,sdk,m,prior)
 # Required previous exact source and current focus/viewport preimages.
 stage_sdk.verify_staged(sdk,prior);post=build72(m)
 check_files(engine,post)
 old=json.loads((HERE/'production-source.json').read_text())['files']
 check_files(engine,{n:h for n,h in old.items() if n not in post})
 fail(receipt.is_absolute() and not receipt.exists() and not receipt.is_relative_to(engine) and not receipt.is_relative_to(sdk),'fresh separate receipt required')
 apply_patch(sdk,'sdk',m['sdk_changes']);apply_patch(engine,'engine',m['engine_changes'])
 receipt.write_text(json.dumps(expected_receipt(m),sort_keys=True,indent=2)+'\n')
 verify(engine,sdk,m,prior,receipt)
if __name__=='__main__':
 m=bundle()
 if sys.argv[1:] == ['--bundle-only']:
  build72(m);print('HPE_REVIEWED_ORIGINAL_REENTRY_SOURCE_BUNDLE');sys.exit(0)
 fail(len(sys.argv)==5 and sys.argv[1] in ('apply','verify'),'expected apply|verify engine prior_sdk_receipt reentry_receipt')
 engine,prior,receipt=(Path(x).resolve() for x in sys.argv[2:]);sdk=engine.parent/'hpe-sdk'
 (stage if sys.argv[1]=='apply' else verify)(engine,sdk,m,prior,receipt)
