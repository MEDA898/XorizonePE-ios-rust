"""B91: exact C25 + verified independent layers; ordinary diagnostics inactive."""
import argparse,hashlib,json,os,subprocess,sys
from pathlib import Path
here=Path(__file__).resolve().parent
m=json.loads((here/'stage91.json').read_bytes())
sha=lambda f: hashlib.sha256(f.read_bytes()).hexdigest() if f.is_file() else None
def need(ok,label):
 if not ok: raise RuntimeError(label)
def verify_payload():
 for n,h in m['payloads'].items():
  p=here/n;need(not p.is_symlink() and sha(p)==h,'B91 payload: '+n)
def verify(root,rows,key):
 for n,row in rows.items():
  p=root/n;need(p.resolve().is_relative_to(root) and not p.is_symlink() and sha(p)==row[key],f'B91 {key} {n}')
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
 need(doc['schema']==1 and doc['base']=='C23 exact' and rows==m['ffi'],'B91 FFI manifest identity')
 patch=here/'ffi.patch'
 need(doc['patch_sha256']==sha(patch),'B91 FFI patch identity')
 verify(root,rows,a)
 command=['git','-C',str(root/'engine'),'apply','--whitespace=error-all']
 names=[line.split('\t',2)[2] for line in subprocess.check_output(command+['--numstat',str(patch)],text=True).splitlines()]
 need(len(names)==len(rows) and set('engine/'+name for name in names)==set(rows),'B91 FFI patch scope')
 if reverse:command+=['--reverse']
 subprocess.run(command+['--check',str(patch)],check=True)
 subprocess.run(command+[str(patch)],check=True)
 verify(root,rows,b)
 need('#![forbid(unsafe_code)]' in (root/'engine/crates/horizon-client/src/lib.rs').read_text(),'B91 library unsafe-code prohibition unchanged')
def overlay(root,layer,patch,engine=False,reverse=False):
 a,b=('after','before') if reverse else ('before','after')
 rows=m[layer]
 verify(root,rows,a)
 command=['git','-C',str(root/'engine' if engine else root),'apply','--no-index','--whitespace=error-all']
 p=str(here/patch)
 names=[line.split('\t',2)[2] for line in subprocess.check_output(command+['--numstat',p],text=True).splitlines()]
 need(len(names)==len(rows) and set(('engine/' if engine else '')+name for name in names)==set(rows),'B91 overlay scope '+layer)
 if reverse:command+=['--reverse']
 subprocess.run(command+['--check',p],check=True)
 subprocess.run(command+[p],check=True)
 verify(root,rows,b)
def apply(root):
 verify(root,m['files'],'before')
 checkpoint(root,'apply')
 paste(root)
 ffi(root)
 overlay(root,'touch','touch/touch.patch')
 overlay(root,'funtime','funtime/pack.patch',True)
 overlay(root,'diagnostics','diagnostics/host.patch')
 verify(root,m['files'],'after')
def reverse(root):
 verify(root,m['files'],'after')
 overlay(root,'diagnostics','diagnostics/host.patch',reverse=True)
 overlay(root,'funtime','funtime/pack.patch',True,True)
 overlay(root,'touch','touch/touch.patch',reverse=True)
 ffi(root,True)
 paste(root,True)
 checkpoint(root,'reverse')
 verify(root,m['files'],'before')
def main():
 a=argparse.ArgumentParser();a.add_argument('mode',choices=['apply','verify','reverse','with-base','identity']);a.add_argument('root',type=Path);a.add_argument('command',nargs=argparse.REMAINDER);v=a.parse_args();root=v.root.resolve()
 verify_payload()
 need(m['build']==91 and m['version']=='0.24.38','B91 identity')
 if v.mode=='identity':
  need(os.environ.get('HPE_RELEASE_BUILD')==str(m['build']) and os.environ.get('HPE_RELEASE_VERSION')==m['version'],'B91 package identity')
 elif v.mode=='apply':apply(root)
 elif v.mode=='reverse':reverse(root)
 elif v.mode=='verify':verify(root,m['files'],'after')
 else:
  need(v.command,'missing base command')
  reverse(root)
  try:subprocess.run(v.command,cwd=root,check=True)
  finally:apply(root)
 print('HPE_BUILD91_EXACT_C25_CATALOG_SAFE_FFI_TOUCH_FUNTIME_DISABLED_DIAGNOSTICS_'+v.mode.upper()+'_PASS')
if __name__=='__main__':main()
