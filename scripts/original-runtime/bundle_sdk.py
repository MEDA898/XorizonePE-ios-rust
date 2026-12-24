#!/usr/bin/env python3
"""Package only the pinned SDK standard member and actual licence/source notices.
Never collect or embed installed guest HMODs, original game resources or music.
"""
from pathlib import Path
import hashlib,json,shutil,sys
HERE=Path(__file__).resolve().parent;P=json.loads((HERE/'pins.json').read_text())
def req(c,m):
 if not c:raise SystemExit('STOP SDK bundle: '+m)
def digest(b):return hashlib.sha256(b).hexdigest()
def put(path,bytes_):
 req(not path.exists() and not path.is_symlink(),'output already exists '+path.name)
 with path.open('xb') as f:f.write(bytes_)
def read_regular(p,limit=1<<20):
 req(p.is_file() and not p.is_symlink() and 0<p.stat().st_size<=limit,'missing/invalid notice or member '+p.name)
 data=p.read_bytes();req(len(data)<=limit,'changed file size');return data
if len(sys.argv)!=5:raise SystemExit('usage: bundle_sdk.py APP hpe-sdk horizon-wasm-std.wasm verified-metadata.json')
app,sdk,std,meta=map(Path,sys.argv[1:]);req(app.name=='HorizonPE.app' and app.is_dir(),'wrong app bundle')
raw=read_regular(std,P['sdk_std_size']);req(len(raw)==P['sdk_std_size'] and digest(raw)==P['sdk_std_sha256'] and raw[:8]==b'\0asm\1\0\0\0','std pin mismatch')
# Distribution notices: exact upstream license + provided text, not a claim
# that static-link source/relink obligations have automatically been fulfilled.
put(app/'horizon-wasm-std.wasm',raw)
put(app/'Horizon-Original-SDK-LICENSE.txt',read_regular(sdk/'LICENSE'))
put(app/'Horizon-Original-SDK-GPL-3.0.txt',read_regular(HERE/'licenses/GPL-3.0.txt'))
put(app/'Horizon-Original-SDK-LGPL-3.0.txt',read_regular(HERE/'licenses/Horizon-SDK-LGPL-3.0.txt'))
metadata=json.loads(read_regular(meta,64<<20));notices=[]
for name in ('wasmi','wasmi_core','wasmi_ir','wasmi_collections'):
 matches=[p for p in metadata['packages'] if p['name']==name and p['version']=='2.0.6'];req(len(matches)==1,'Wasmi dependency notice identity differs: '+name)
 pkg=matches[0];root=Path(pkg['manifest_path']).parent;req(pkg.get('source','').startswith('registry+'),'untrusted notice source')
 # Copy actual crate-supplied licenses, do not manufacture package notices.
 candidates=sorted(p for p in root.iterdir() if p.is_file() and p.name.upper().startswith(('LICENSE','COPYRIGHT','NOTICE')))
 req(candidates and len(candidates)<=16,'actual crate notices absent: '+name)
 notices.append(f'\n=== {name} {pkg["version"]} ({pkg.get("license")}) ===\n'.encode())
 for f in candidates:notices.append(f'\n--- {f.name} ---\n'.encode()+read_regular(f)+b'\n')
put(app/'Horizon-Original-Wasmi-NOTICES.txt',b''.join(notices))
# A reviewed corresponding-source and relink offer must be supplied with the
# final distribution. This verifier merely ensures actual reviewed text exists
# and matches the final source/lock proof; no external publication is performed.
source=HERE/'source-offer.txt';review=json.loads((HERE/'production-lock.json').read_text());data=read_regular(source);req(digest(data)==review.get('source_offer_sha256'),'reviewed SDK source/relink notice absent or changed')
put(app/'Horizon-Original-SDK-SOURCE-OFFER.txt',data)
print('HPE_SDK_BUNDLE_PIN_VERIFIED exact SDK std, licence notices; no guest mod embedded')
