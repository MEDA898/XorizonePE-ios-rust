#!/usr/bin/env python3
"""Before any expensive build, require reviewed actual source and lock evidence.
The current PENDING draft deliberately supplies neither production manifest.
"""
from pathlib import Path
import argparse,hashlib,json
from stage_engine import REQUIRED,require,PINS
from stage_sdk import verify_source_bundle
from stage_reentry import bundle,build72,expected_receipt,REENTRY_MANIFEST_SHA
from verify_scoped_abi import verify_bundle as verify_scoped_abi_bundle
from stage_build75 import bundle as build75_bundle,expected_receipt as build75_expected,MANIFEST_SHA as BUILD75_SHA
HERE=Path(__file__).resolve().parent
def read(name):
 p=HERE/name;require(p.is_file() and not p.is_symlink(),'missing '+name);return p
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def verify_ready(mode):
 verify_source_bundle()
 manifest=read('production-source.json');m=json.loads(manifest.read_text());patch=read('production-engine.patch')
 require(m['schema']==1 and m['engine_commit']==PINS['engine_commit'] and m['sdk_commit']==PINS['sdk_commit'] and sha(patch)==m['patch_sha256'],'actual host source manifest differs')
 require(REQUIRED<=set(m['files']),'production typed host/lifecycle/shared registry evidence absent')
 if mode=='source-only':return
 lock_meta=read('production-lock.json');l=json.loads(lock_meta.read_text());lock=read('engine.Cargo.lock');offer=read('source-offer.txt')
 require(l['schema']==1 and l['source_manifest_sha256']==sha(manifest) and l['engine_lock_sha256']==sha(lock) and l['stage_pins_sha256']==sha(HERE/'pins.json') and l['source_offer_sha256']==sha(offer),'reviewed source/lock/offer identity differs')
 if l.get('registry_delta_sha256') is not None:require(sha(read('registry-deltas.json'))==l['registry_delta_sha256'],'reviewed dependency delta differs')
 else:require(not (HERE/'registry-deltas.json').exists(),'unreviewed registry delta')
 require(isinstance(l.get('sdk_staged_sha256'),str) and len(l['sdk_staged_sha256'])==64,'reviewed SDK stage identity absent')
 require(l.get('purpose')=='integrated-source-lock-internal-test' and l.get('selected_policy') in ('PASS','REGISTRY_DELTA_REVIEWED') and l.get('actual_selected_policy') in ('PASS','REGISTRY_DELTA') and l.get('metadata_policy') in ('PASS','TARGET_NATIVE_COMPILER') and l.get('target_native_compiler') is False and l.get('iphone_gameplay_verified') is False,'reviewed selected target graph receipt absent')
 require((l.get('selected_policy')=='PASS' and l.get('actual_selected_policy')=='PASS' and l.get('reviewed_registry_delta_count')==0 and l.get('registry_delta_sha256') is None) or (l.get('selected_policy')=='REGISTRY_DELTA_REVIEWED' and l.get('actual_selected_policy')=='REGISTRY_DELTA' and isinstance(l.get('reviewed_registry_delta_count'),int) and 0<l['reviewed_registry_delta_count']<=100 and l.get('registry_delta_sha256') is not None),'reviewed registry delta policy missing')
 import re
 require(re.fullmatch('[0-9]+',l.get('actual_graph_run_id','')) is not None and all(re.fullmatch('[a-f0-9]{64}',l.get(k,'')) for k in ('actual_graph_metadata_sha256','actual_selected_tree_sha256')),'actual selected graph receipt digest absent')
 require(l.get('wire_layout_native_preflight_required') is True and l.get('wire_layout_expected')==PINS['wire_layout_repair']['expected_pristine_and_original_guest'] and l.get('internal_test_build')==80,'native SDK layout preflight/build80 identity absent')
 root=HERE.parents[1]
 for k,n in [('viewport72_patch_sha256','patches/hpe-build72-game-viewport.patch'),('viewport72_file_receipt_sha256','scripts/build72-viewport-files.json'),('viewport72_swift_sha256','ios/HPEGameViewport.swift'),('jei72_focus_patch_sha256','patches/hpe-build72-jei-typed-focus.patch'),('jei72_field_receipt_sha256','scripts/build72-jei-files.json')]:
  f=root/n;require(f.is_file() and not f.is_symlink() and sha(f)==l[k],'Build72 viewport source receipt differs: '+n)
 reentry=bundle();build72(reentry)
 require(l.get('reentry_source_manifest_sha256')==REENTRY_MANIFEST_SHA and l.get('reentry_stage_receipt_sha256')==hashlib.sha256((json.dumps(expected_receipt(reentry),sort_keys=True,indent=2)+'\n').encode()).hexdigest(),'reviewed production owner generation source/receipt differs')
 require(l.get('reentry_native_qa_run_id')==str(reentry['base_qa_run_id']) and l.get('reentry_native_qa_receipts_zip_sha256')==reentry['base_qa_receipts_zip_sha256'] and l.get('reentry_native_qa_commit')=='49291daa00f628c16bb94edf7861c4d74d9b2255','reviewed native same-process QA receipt differs')
 require(l.get('build72_parent_commit')=='e0f72cb0a08a59eb5a3ef818a20733b66cc66470' and l.get('reentry_relink_guide_sha256')==sha(read('REVIEWED-BUILD-AND-RELINK.md')),'Build73 exact parent/relink guide identity differs')
 require(l.get('build73_parent_commit')=='ee68146ba52a2c16a8f4a24b0e112cebb8819e5e','exact Build73 predecessor differs')
 verify_scoped_abi_bundle()
 new,p0=build75_bundle()
 require(l.get('build74_parent_commit')=='5a9ada870d8ee0e184d960a05620b01eddc97a62' and l.get('build75_source_manifest_sha256')==BUILD75_SHA and l.get('build75_stage_receipt_sha256')==hashlib.sha256((json.dumps(build75_expected(new,p0),sort_keys=True,indent=2)+'\n').encode()).hexdigest(),'Build75 exact native source and stage receipt differ')
 import stage_build76 as atom
 source76=atom.bundle();receipt76=atom.receipt(source76,build75_expected(new,p0))
 require(l.get('build75_parent_commit')==atom.BASE and l.get('build76_source_manifest_sha256')==atom.MANIFEST_SHA and l.get('build76_stage_receipt_sha256')==atom.digest(atom.old.enc(receipt76)),'Build76 combined source/receipt mismatch')
 require(l.get('build76_parent_commit')=='b973f09ab4e88e2748b6fa3b9dc4c93b506fd56b' and l.get('build77_host_toolchain_sha256')==sha(read('storage76/host_toolchain.py')) and l.get('build77_storage_test_sha256')==sha(read('storage76/test_storage.py')),'Build77 native host-only QA identity')
 import stage_build78 as recover
 m78,_,_,_,_,r76=recover.bundle()
 require(l.get('build77_parent_commit')==recover.BASE and l.get('build78_source_manifest_sha256')==recover.MANIFEST_SHA and l.get('build78_stage_receipt_sha256')==atom.digest(atom.old.enc(recover.receipt(m78,r76))) and l.get('build78_storage_test_sha256')==sha(read('storage78/test_legacy_cache.py')),'Build78 recovery source/receipt mismatch')
 import stage_build80 as visuals
 visuals.review_lock(*visuals.bundle())
 require(offer.stat().st_size>0,'empty source/relink offer')
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--mode',choices=['source-only','release'],required=True);a=p.parse_args();verify_ready(a.mode);print('HPE_REVIEWED_SOURCE_READY '+a.mode)
