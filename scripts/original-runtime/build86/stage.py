"""Private B86 overlay, reversibly checked against the exact Build80 stage."""
import argparse,hashlib,json,os,subprocess,sys
from pathlib import Path
here=Path(__file__).resolve().parent
m=json.loads((here/'stage86.json').read_bytes())
sha=lambda f: hashlib.sha256(f.read_bytes()).hexdigest() if f.is_file() else None
def need(ok,label):
 if not ok: raise RuntimeError(label)
def verify_payload():
 for n,h in m['payloads'].items():
  p=here/n;need(not p.is_symlink() and sha(p)==h,'B86 payload: '+n)
def verify(root,rows,key):
 for n,row in rows.items():
  p=root/n;need(p.resolve().is_relative_to(root) and not p.is_symlink() and sha(p)==row[key],f'B86 {key} {n}')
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
def apply(root):
 verify(root,m['files'],'before')
 checkpoint(root,'apply')
 paste(root)
 verify(root,m['files'],'after')
def reverse(root):
 verify(root,m['files'],'after')
 paste(root,True)
 checkpoint(root,'reverse')
 verify(root,m['files'],'before')
def main():
 a=argparse.ArgumentParser();a.add_argument('mode',choices=['apply','verify','reverse','with-base','identity']);a.add_argument('root',type=Path);a.add_argument('command',nargs=argparse.REMAINDER);v=a.parse_args();root=v.root.resolve()
 verify_payload()
 need(m['build']==86 and m['version']=='0.24.38','B86 identity')
 if v.mode=='identity':
  need(os.environ.get('HPE_RELEASE_BUILD')==str(m['build']) and os.environ.get('HPE_RELEASE_VERSION')==m['version'],'B86 package identity')
 elif v.mode=='apply':apply(root)
 elif v.mode=='reverse':reverse(root)
 elif v.mode=='verify':verify(root,m['files'],'after')
 else:
  need(v.command,'missing base command')
  reverse(root)
  try:subprocess.run(v.command,cwd=root,check=True)
  finally:apply(root)
 print('HPE_BUILD86_EXACT_C17_CATALOG_'+v.mode.upper()+'_PASS')
if __name__=='__main__':main()
