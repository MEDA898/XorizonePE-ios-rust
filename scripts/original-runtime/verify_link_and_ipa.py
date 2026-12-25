#!/usr/bin/env python3
"""Post-link/package sanity. Actual SDK graph is separately checked from locked
Cargo metadata; symbol/ZIP checks are not a physical-device execution proof.
"""
from pathlib import Path,PurePosixPath
import hashlib,json,plistlib,subprocess,sys,zipfile
HERE=Path(__file__).resolve().parent;P=json.loads((HERE/'pins.json').read_text())
def req(c,m):
 if not c:raise SystemExit('STOP original runtime package: '+m)
if len(sys.argv)!=3:raise SystemExit('usage: verify_link_and_ipa.py linked-horizon-client dist/Horizon-PE.ipa')
bin,ipa=map(Path,sys.argv[1:]);req(bin.is_file() and ipa.is_file(),'missing link/bundle')
arch=subprocess.check_output(['lipo','-archs',str(bin)],text=True).strip();req(arch=='arm64','not ARM64 iOS candidate')
# Existing build is non-stripped. Confirm interpreter code survives the actual
# link and diagnostic unrestricted entry points do not appear in text symbols.
symbols=subprocess.check_output(['nm','-U',str(bin)],text=True,errors='replace')
req('wasmi' in symbols,'actual executable lacks Wasmi symbols')
from ios_rustc_guard import FORBIDDEN
req(not any(n in symbols for n in FORBIDDEN if n != 'winch'),'target native Wasm compiler symbols linked')
req(not any(n in symbols for n in ('hpe_named_gate_probe','complete_official_host_audit','hpe_actual_screen_probe','hpe_actual_hud_probe')),'lab unrestricted/probe symbols linked')
app='Payload/HorizonPE.app/'
with zipfile.ZipFile(ipa) as z:
 names=z.namelist();req(len(names)==len(set(names)),'duplicate ZIP path')
 std=app+'horizon-wasm-std.wasm';req(names.count(std)==1,'pinned SDK std missing');data=z.read(std);req(len(data)==P['sdk_std_size'] and hashlib.sha256(data).hexdigest()==P['sdk_std_sha256'],'packaged SDK std differs')
 # Existing compact Orbital delta is preserved by the prior pipeline.
 # No selected JEI/Jade or arbitrary HMOD, Wasm, native or precompiled archive
 # is added by this new runtime source path. Don't strip legacy content hashes.
 unexpected=[n for n in names if n.startswith(app) and n!=std and PurePosixPath(n).suffix.lower() in {'.hmod','.wasm','.cwasm'}]
 req(not unexpected,'guest module unexpectedly embedded')
 for f in ('Horizon-Original-SDK-LICENSE.txt','Horizon-Original-SDK-GPL-3.0.txt','Horizon-Original-SDK-LGPL-3.0.txt','Horizon-Original-Wasmi-NOTICES.txt','Horizon-Original-SDK-SOURCE-OFFER.txt'):
  req(app+f in names and len(z.read(app+f))>0,'missing '+f)
 from wasmi_notices import verify_notice_blob
 try:verify_notice_blob(z.read(app+'Horizon-Original-Wasmi-NOTICES.txt'),HERE)
 except (ValueError,OSError,KeyError,TypeError) as e:raise SystemExit('STOP original runtime package: '+str(e))
 info=plistlib.loads(z.read(app+'Info.plist'));req(info.get('CADisableMinimumFrameDurationOnPhone') is True,'layer19 ProMotion flag missing')
 from release_identity import expected_identity
 import os
 try:identity=expected_identity(json.loads((HERE/'production-lock.json').read_text()),os.environ)
 except ValueError as e:raise SystemExit('STOP original runtime package: '+str(e))
 req((info.get('CFBundleShortVersionString'),info.get('CFBundleVersion'))==identity,'release identity changed')
 req(z.read(app+'HorizonPE')==bin.read_bytes(),'linked binary modified during packaging')
print('HPE_ORIGINAL_RUNTIME_ARM64_LINK_BUNDLE_VERIFIED; physical device test remains separate')
