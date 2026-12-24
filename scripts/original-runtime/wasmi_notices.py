#!/usr/bin/env python3
"""Package exact Wasmi 2.0.6 dual upstream licenses when crates omit the files.

The four published, lock-pinned archives all identify the same immutable
wasmi-labs/wasmi VCS commit. Its root LICENSE-MIT and LICENSE-APACHE cover
these workspace crates and are included verbatim, not a generic replacement.
"""
from pathlib import Path
import hashlib,json,tomllib
REV='73043945031ca07ab283bcad9d0d45c0c01cb4c7'
REPO='https://github.com/wasmi-labs/wasmi'
REG='registry+https://github.com/rust-lang/crates.io-index'
CRATES={
 'wasmi':('crates/wasmi','f3f534336d3e3b8dbb46536709482591cfecfc1efa060424242c2a7b0ad1a5ce'),
 'wasmi_core':('crates/core','330754f7444461731da70bfb6f675be079745f1489effa33050907dda71a0a4e'),
 'wasmi_ir':('crates/ir','1087dd09108e51ea829e584f80443c1c424b811898eda4a832c660294051a3b0'),
 'wasmi_collections':('crates/collections','8b07dc3cdaeec8e0502b5fb00e92dbf1db10ee8c5324972b7045e68f896289f3'),
}
LICENSES={
 'LICENSE-MIT':(1062,'172bc1497507c1c363496bc23b0f16de8fa8e94befa85db6c8d9fa790e0a8657','1399b075915d94e530b1aa7de1938139d713ab31'),
 'LICENSE-APACHE':(10842,'f031c1608e4a19e8cbcc3394cdba838067e79189610227459e8ffcd669e6f52d','b35f96d23531d1d9108fdbfe418eba812d3f3fb7'),
}
def req(ok,what):
 if not ok:raise ValueError('Wasmi notices: '+what)
def regular(p,limit=1<<20):
 req(p.is_file() and not p.is_symlink() and 0<p.stat().st_size<=limit,'missing/invalid '+p.name)
 raw=p.read_bytes();req(len(raw)<=limit,'file bound '+p.name);return raw
def texts(here):
 out={}
 for name,(size,sha,blob) in LICENSES.items():
  data=regular(here/'licenses'/('Wasmi-2.0.6-'+name),size)
  req(len(data)==size and hashlib.sha256(data).hexdigest()==sha and hashlib.sha1(b'blob '+str(size).encode()+b'\0'+data).hexdigest()==blob,'official upstream license identity '+name)
  out[name]=data
 return out
def header(name):
 return (f'=== {name} 2.0.6 (MIT OR Apache-2.0) ===\n'
         f'{REPO}/tree/{REV}/{CRATES[name][0]}\n').encode()
def verify_notice_blob(data,here):
 for name in CRATES:req(data.count(header(name))==1,'missing/duplicate crate identity '+name)
 req(data.count((REPO+'/tree/'+REV+'\n').encode())==1,'missing upstream source commitment')
 for name,raw in texts(here).items():
  req(data.count(raw)==1,'missing/duplicate exact license '+name)
def build(metadata,here):
 lock=tomllib.loads(regular(here/'engine.Cargo.lock',512<<10).decode());out=[b'Wasmi 2.0.6 dual upstream licenses (verbatim)\n',(REPO+'/tree/'+REV+'\n').encode(),b'The published crate archives omit the workspace root license files. The exact upstream commit recorded in all four crate VCS receipts supplies these MIT and Apache-2.0 license texts.\n\n']
 for name,(path,checksum) in CRATES.items():
  rows=[p for p in lock['package'] if p['name']==name and p['version']=='2.0.6']
  req(len(rows)==1 and rows[0].get('source')==REG and rows[0].get('checksum')==checksum,'exact registry lock identity '+name)
  matches=[p for p in metadata['packages'] if p['name']==name and p['version']=='2.0.6']
  req(len(matches)==1 and matches[0].get('source')==REG,'actual metadata identity '+name)
  pkg=matches[0];manifest=Path(pkg['manifest_path']);req(manifest.name=='Cargo.toml','crate manifest name '+name)
  cm=tomllib.loads(regular(manifest).decode())['package']
  req((cm.get('name'),cm.get('version'),cm.get('license'),cm.get('repository'))==(name,'2.0.6','MIT/Apache-2.0',REPO),'actual published manifest identity '+name)
  req(pkg.get('license') in ('MIT/Apache-2.0','MIT OR Apache-2.0'),'actual package license '+name)
  vcs=json.loads(regular(manifest.parent/'.cargo_vcs_info.json',4096).decode())
  req(vcs=={'git':{'sha1':REV},'path_in_vcs':path},'actual published VCS identity '+name)
  out.append(header(name))
  # Preserve any genuine extra package-specific notices if present. Exact
  # 2.0.6 archives today have none; root texts below are the pinned license.
  others=sorted(p for p in manifest.parent.iterdir() if p.is_file() and p.name.upper().startswith(('LICENSE','COPYRIGHT','NOTICE')))
  req(len(others)<=16,'crate notice count '+name)
  for p in others:out.extend((('--- '+p.name+' ---\n').encode(),regular(p),b'\n'))
  out.append(b'\n')
 for name,data in texts(here).items():out.extend((('\n--- official upstream '+name+' ---\n').encode(),data,b'\n'))
 result=b''.join(out);verify_notice_blob(result,here);return result
