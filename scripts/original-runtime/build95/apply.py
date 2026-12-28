"""Apply one cumulative checkpoint to clean, staged B80 only."""
import argparse,hashlib,subprocess,json
from pathlib import Path
base=Path(__file__).resolve().parent
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest() if p.exists() else None
def require(ok,msg):
 if not ok:raise SystemExit(msg)
def run():
 a=argparse.ArgumentParser(description=__doc__);a.add_argument('stage',type=Path);a.add_argument('--mode',choices=['check','apply','verify','reverse'],default='check');a=a.parse_args()
 m=json.loads((base/'manifest.json').read_bytes());s=a.stage.resolve()
 require(sha(s/'scripts/original-runtime/visuals79/source80.json')==m['source80'],'Wrong source80')
 require(sha(s/'engine/Cargo.lock')==(m['changes']['engine/Cargo.lock']['after'] if a.mode in ('verify','reverse') else m['lock']),'Wrong release lock')
 def verify(field):
  for n,d in m['changes'].items():
   p=s/n
   require(p.resolve().is_relative_to(s) and not p.is_symlink() and sha(p)==d[field],'Unexpected input '+n)
 verify('after' if a.mode in ('verify','reverse') else 'before')
 if a.mode=='verify':return
 jobs=[]
 for n,d in m['patches'].items():
  p=base/n;require(sha(p)==d,'Patch checksum mismatch')
  cmd=['git','-C',str(s/'engine' if n=='engine.patch' else s),'apply','--whitespace=error-all']
  if a.mode=='reverse':cmd+=['--reverse']
  subprocess.run(cmd+['--check',str(p)],check=True)
  jobs.append(cmd+[str(p)])
 if a.mode!='check':
  for cmd in jobs:subprocess.run(cmd,check=True)
  verify('before' if a.mode=='reverse' else 'after')
if __name__=='__main__':
 run();print('OK')
