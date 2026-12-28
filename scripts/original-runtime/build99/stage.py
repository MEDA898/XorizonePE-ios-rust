"""B99: exact C28 + verified independent layers; V5 diagnostics single explicit opt-in."""
import argparse,hashlib,json,os,subprocess,sys
from pathlib import Path
here=Path(__file__).resolve().parent
m=json.loads((here/'stage99.json').read_bytes())
sha=lambda f: hashlib.sha256(f.read_bytes()).hexdigest() if f.is_file() else None
def need(ok,label):
 if not ok: raise RuntimeError(label)
def verify_payload():
 for n,h in m['payloads'].items():
  p=here/n;need(not p.is_symlink() and sha(p)==h,'B99 payload: '+n)
def verify(root,rows,key):
 for n,row in rows.items():
  p=root/n;need(p.resolve().is_relative_to(root) and not p.is_symlink() and sha(p)==row[key],f'B99 {key} {n}')
def checkpoint(root,mode):
 subprocess.run([sys.executable,str(here/'apply.py'),str(root),'--mode',mode],check=True)
def paste(root,reverse=False):
 a,b=('after','before') if reverse else ('before','after')
 verify(root,m['paste'],a)
 command=['git','-C',str(root),'apply','--whitespace=error-all']
 if reverse:command+=['--reverse']
 p=str(here/'catalog.patch')
 subprocess.run(command+['--check',p],check=True)
 subprocess.run(command+[p],check=True)
 verify(root,m['paste'],b)
def ffi(root,reverse=False):
 a,b=('after','before') if reverse else ('before','after')
 doc=json.loads((here/'ffi.json').read_bytes())
 rows=doc['files']
 need(doc['schema']==1 and doc['base']=='C23 exact' and rows==m['ffi'],'B99 FFI manifest identity')
 patch=here/'ffi.patch'
 need(doc['patch_sha256']==sha(patch),'B99 FFI patch identity')
 verify(root,rows,a)
 command=['git','-C',str(root/'engine'),'apply','--whitespace=error-all']
 names=[line.split('\t',2)[2] for line in subprocess.check_output(command+['--numstat',str(patch)],text=True).splitlines()]
 need(len(names)==len(rows) and set('engine/'+name for name in names)==set(rows),'B99 FFI patch scope')
 if reverse:command+=['--reverse']
 subprocess.run(command+['--check',str(patch)],check=True)
 subprocess.run(command+[str(patch)],check=True)
 verify(root,rows,b)
 need('#![forbid(unsafe_code)]' in (root/'engine/crates/horizon-client/src/lib.rs').read_text(),'B99 library unsafe-code prohibition unchanged')
def overlay(root,layer,patch,engine=False,reverse=False):
 a,b=('after','before') if reverse else ('before','after')
 rows=m[layer]
 verify(root,rows,a)
 command=['git','-C',str(root/'engine' if engine else root),'apply','--no-index','--whitespace=error-all']
 p=str(here/patch)
 names=[line.split('\t',2)[2] for line in subprocess.check_output(command+['--numstat',p],text=True).splitlines()]
 need(len(names)==len(rows) and set(('engine/' if engine else '')+name for name in names)==set(rows),'B99 overlay scope '+layer)
 if reverse:command+=['--reverse']
 subprocess.run(command+['--check',p],check=True)
 subprocess.run(command+[p],check=True)
 verify(root,rows,b)
def c33(root,mode):
 # Preserve the original C33 archive checks, with the separate UI-label-only overlay.
 if mode=='apply':
  subprocess.run([sys.executable,str(here/'visuals-c33/apply.py'),str(root),'check'],check=True)
 if mode in ('reverse','verify'):
  overlay(root,'panic_label','panic-label.patch',True,True)
 try:
  subprocess.run([sys.executable,str(here/'visuals-c33/apply.py'),str(root),mode],check=True)
  if mode=='apply':
   subprocess.run([sys.executable,str(here/'visuals-c33/apply.py'),str(root),'verify'],check=True)
 finally:
  if mode=='verify':
   overlay(root,'panic_label','panic-label.patch',True)
 if mode=='apply':
  overlay(root,'panic_label','panic-label.patch',True)
 if mode in ('apply','verify'):
  print('HPE_BUILD99_PANIC_MODE_LABEL_ONLY_PASS')
def apply(root):
 verify(root,m['files'],'before')
 checkpoint(root,'apply')
 paste(root)
 ffi(root)
 overlay(root,'touch','touch/touch.patch')
 overlay(root,'funtime','funtime/pack.patch',True)
 overlay(root,'diagnostics','diagnostics/host.patch')
 overlay(root,'diagnostics_v5','diagnostics-v5/source.patch')
 overlay(root,'hold','hold/source.patch')
 overlay(root,'diagnostics_privacy','diagnostics-privacy/source.patch')
 overlay(root,'cache_fix','cache-fix/source.patch')
 overlay(root,'folder_fix','folder-fix/server-pack-files.patch')
 overlay(root,'http_pack_fix','http-pack-fix/source.patch')
 c33(root,'apply')
 verify(root,m['files'],'after')
def reverse(root):
 verify(root,m['files'],'after')
 c33(root,'reverse')
 overlay(root,'http_pack_fix','http-pack-fix/source.patch',reverse=True)
 overlay(root,'folder_fix','folder-fix/server-pack-files.patch',reverse=True)
 overlay(root,'cache_fix','cache-fix/source.patch',reverse=True)
 overlay(root,'diagnostics_privacy','diagnostics-privacy/source.patch',reverse=True)
 overlay(root,'hold','hold/source.patch',reverse=True)
 overlay(root,'diagnostics_v5','diagnostics-v5/source.patch',reverse=True)
 overlay(root,'diagnostics','diagnostics/host.patch',reverse=True)
 overlay(root,'funtime','funtime/pack.patch',True,True)
 overlay(root,'touch','touch/touch.patch',reverse=True)
 ffi(root,True)
 paste(root,True)
 checkpoint(root,'reverse')
 verify(root,m['files'],'before')
def main():
 a=argparse.ArgumentParser();a.add_argument('mode',choices=['apply','verify','reverse','with-base','with-v2','with-v5','with-cache','with-b97','identity']);a.add_argument('root',type=Path);a.add_argument('command',nargs=argparse.REMAINDER);v=a.parse_args();root=v.root.resolve()
 verify_payload()
 need(m['build']==99 and m['version']=='0.24.38','B99 identity')
 if v.mode=='identity':
  need(os.environ.get('HPE_RELEASE_BUILD')==str(m['build']) and os.environ.get('HPE_RELEASE_VERSION')==m['version'],'B99 package identity')
 elif v.mode=='apply':apply(root)
 elif v.mode=='reverse':reverse(root)
 elif v.mode=='verify':
  verify(root,m['files'],'after')
  c33(root,'verify')
 elif v.mode=='with-b97':
  need(v.command,'missing prior command')
  verify(root,m['files'],'after')
  c33(root,'reverse')
  overlay(root,'http_pack_fix','http-pack-fix/source.patch',reverse=True)
  try:subprocess.run(v.command,cwd=root,check=True)
  finally:
   overlay(root,'http_pack_fix','http-pack-fix/source.patch')
   c33(root,'apply')
  verify(root,m['files'],'after')
 elif v.mode=='with-cache':
  need(v.command,'missing prior command')
  verify(root,m['files'],'after')
  c33(root,'reverse')
  overlay(root,'http_pack_fix','http-pack-fix/source.patch',reverse=True)
  overlay(root,'folder_fix','folder-fix/server-pack-files.patch',reverse=True)
  try:subprocess.run(v.command,cwd=root,check=True)
  finally:
   overlay(root,'folder_fix','folder-fix/server-pack-files.patch')
   overlay(root,'http_pack_fix','http-pack-fix/source.patch')
   c33(root,'apply')
  verify(root,m['files'],'after')
 elif v.mode in ('with-v2','with-v5'):
  need(v.command,'missing prior command')
  verify(root,m['files'],'after')
  c33(root,'reverse')
  overlay(root,'http_pack_fix','http-pack-fix/source.patch',reverse=True)
  overlay(root,'folder_fix','folder-fix/server-pack-files.patch',reverse=True)
  overlay(root,'cache_fix','cache-fix/source.patch',reverse=True)
  overlay(root,'diagnostics_privacy','diagnostics-privacy/source.patch',reverse=True)
  overlay(root,'hold','hold/source.patch',reverse=True)
  if v.mode=='with-v2':overlay(root,'diagnostics_v5','diagnostics-v5/source.patch',reverse=True)
  try:subprocess.run(v.command,cwd=root,check=True)
  finally:
   if v.mode=='with-v2':overlay(root,'diagnostics_v5','diagnostics-v5/source.patch')
   overlay(root,'hold','hold/source.patch')
   overlay(root,'diagnostics_privacy','diagnostics-privacy/source.patch')
   overlay(root,'cache_fix','cache-fix/source.patch')
   overlay(root,'folder_fix','folder-fix/server-pack-files.patch')
   overlay(root,'http_pack_fix','http-pack-fix/source.patch')
   c33(root,'apply')
  verify(root,m['files'],'after')
 else:
  need(v.command,'missing base command')
  reverse(root)
  try:subprocess.run(v.command,cwd=root,check=True)
  finally:apply(root)
 print('HPE_BUILD99_EXACT_C28_CATALOG_SAFE_FFI_TOUCH_FUNTIME_V5_CONSENT_DIAGNOSTICS_HOLD_OPT_IN_PRIVACY_ORDINARY_CONSENT_PACK_CACHE_FILES_HTTP_C33_'+v.mode.upper()+'_PASS')
if __name__=='__main__':main()
