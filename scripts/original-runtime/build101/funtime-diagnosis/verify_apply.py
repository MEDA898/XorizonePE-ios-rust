"""Apply/reverse exact post-B98 source-only diagnosis; no other writes."""
from pathlib import Path
import argparse,hashlib,json,subprocess
p=Path(__file__).resolve().parent
a=argparse.ArgumentParser();a.add_argument("stage",type=Path);a.add_argument("--mode",choices=("check","apply","verify","reverse"),default="check");o=a.parse_args();root=o.stage.resolve()
m=json.loads((p/'manifest.json').read_text())
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
patch=p/'source.patch';assert sha(patch)==m['patch_sha256'],"patch digest"
pre='after' if o.mode in ('verify','reverse') else 'before'
for f,h in m['files'].items(): assert sha(root/f)==h[pre],f'drift {f}'
if o.mode!='verify':
 args=['git','apply','--no-index','--whitespace=error-all'];rev=['--reverse'] if o.mode=='reverse' else []
 changed=subprocess.check_output(args+['--numstat',str(patch)],cwd=root,text=True).splitlines()
 assert {row.split('\t',2)[2] for row in changed}==set(m['files']),"patch scope"
 subprocess.run(args+rev+['--check',str(patch)],cwd=root,check=True)
 if o.mode!='check':subprocess.run(args+rev+[str(patch)],cwd=root,check=True)
post='after' if o.mode in ('apply','verify') else 'before'
for f,h in m['files'].items():assert sha(root/f)==h[post],f'postimage {f}'
print("PASS",o.mode,len(m['files']))
