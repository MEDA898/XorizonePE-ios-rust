"""Check exact permitted one-commit diff, path, mode and bytes; previous release workflow blobs may not change."""
import hashlib,json,subprocess,sys
from pathlib import Path
def check(v,msg):
 if not v:raise ValueError(msg)
def verify(r,b):
 def cmd(*args):return subprocess.check_output(['git','-C',str(r),*args])
 qa='qa/hmod-reentry/'; workflow='.github/workflows/hpe-original-mod-reentry-linux.yml'
 manifest=qa+'files.json';db=json.loads((r/manifest).read_text());want=set(db)|{manifest}
 check(len(want)==len(db)+1 and workflow in want and qa+'RUN' in want,'source manifest malformed')
 def valid_name(n):
  p=Path(n);return (n==workflow or n.startswith(qa)) and not p.is_absolute() and all(x not in ('','.','..') for x in n.split('/'))
 check(all(valid_name(n) for n in want),'invalid candidate path')
 raw=cmd('diff','--name-status','--no-renames','-z',b,'HEAD','--').decode().split('\0');check(raw[-1]=='' and len(raw)%2==1,'malformed commit diff')
 changed=dict(zip(raw[1:-1:2],raw[0:-1:2]));check(set(changed)==want and set(changed.values())=={'A'},'diagnostic commit must only add exact listed files')
 for name in want:
  row=cmd('ls-tree','-z','HEAD','--',name).decode().split('\t');check(len(row)==2 and row[0].split()[:2]==['100644','blob'] and row[1]==name+'\0','unexpected mode/path')
  f=r/name;check(f.is_file() and not f.is_symlink(),'not a regular diagnostic file')
  if name in db:check(hashlib.sha256(f.read_bytes()).hexdigest()==db[name],'unexpected bytes '+name)
 for old in cmd('ls-tree','-r','--name-only',b,'.github/workflows').decode().splitlines():
  check(cmd('rev-parse',b+':'+old)==cmd('rev-parse','HEAD:'+old),'preexisting workflow changed')
 print('EXACT_SOURCE_ONLY_DIFF',len(want))
if __name__=='__main__':
 r=Path(sys.argv[1]).resolve();b=sys.argv[2];check(b=='49af54e1509336fb5d1b164261fa2b548943307c','unexpected release base');verify(r,b)
