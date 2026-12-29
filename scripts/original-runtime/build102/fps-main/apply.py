"""Exact C42 + main FPS overlay; only use a disposable prepared stage."""
from pathlib import Path
import sys,json,hashlib,subprocess,tempfile,shutil
if len(sys.argv)!=3 or sys.argv[2] not in ('check','apply','verify','reverse'):
    raise SystemExit('usage: apply.py STAGE check|apply|verify|reverse')
root=Path(sys.argv[1]).resolve(strict=True)
mode=sys.argv[2]
here=Path(__file__).resolve().parent
m=json.loads((here/'manifest.json').read_bytes())
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
def check(ok,label):
    if not ok:raise RuntimeError(label)
def verify(d,rows):
    for k,h in rows.items():
        p=d/k
        check(p.is_relative_to(d) and p.resolve()==p and not p.is_symlink() and (not p.exists() or p.is_file()) and sha(p)==h,k)
pre=m['full_before'];after={**pre,**{k:v['after'] for k,v in m['changed'].items()}}
check(m['schema']==1 and m['sky_excluded'] and len(pre)==119 and len(m['changed'])==3,'manifest scope')
check(all(pre[k]==v['before'] for k,v in m['changed'].items()),'preimage scope')
check(all(pre[k]==after[k]==v for k,v in m['unchanged_guard'].items()),'shader guards')
patch=here/'source.patch';check(sha(patch)==m['patch_sha256'],'patch SHA')
cmdnames=subprocess.check_output(['git','apply','--numstat',str(patch)],text=True).splitlines()
names=[l.split('\t',2)[2] for l in cmdnames];check(len(names)==len(m['changed']) and set(names)==set(m['changed']),'exact three source paths')
rev=mode in ('verify','reverse');verify(root,after if rev else pre)
if mode=='verify':
    print('HPE_FPS_C42_EXACT_119_FINAL_SOURCE_PASS')
    raise SystemExit
def apply(d):
    cmd=['git','-C',str(d),'apply','--no-index','--whitespace=error-all']+(['--reverse'] if rev else [])
    subprocess.run(cmd+['--check',str(patch)],check=True);subprocess.run(cmd+[str(patch)],check=True)
with tempfile.TemporaryDirectory() as t:
    temp=Path(t).resolve()
    for k in m['changed']:
        dst=temp/k;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(root/k,dst)
    apply(temp)
    verify(temp,{k:v['before' if rev else 'after'] for k,v in m['changed'].items()})
    if mode!='check':
        # Revalidate entire tree before writing; never modify another layer.
        verify(root,after if rev else pre)
        apply(root)
        verify(root,pre if rev else after)
print('HPE_FPS_C42_119_'+mode.upper()+'_PASS')
