#!/usr/bin/env python3
"""Exact B103 staged source patch, with reversible Camera Clip anchor."""
import argparse, hashlib, json, subprocess, tempfile, shutil
from pathlib import Path
here = Path(__file__).resolve().parent
m = json.loads((here / 'manifest.json').read_bytes())
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
patch = here / 'source.patch'
assert sha(patch) == m['source_patch_sha256'], 'patch integrity failure'
args=argparse.ArgumentParser()
args.add_argument('root',type=Path)
args.add_argument('mode',choices=('check','apply','verify','reverse'))
a=args.parse_args(); root=a.root.resolve(strict=True)
anchor=m['exact_anchor']; names=[*m['files'],anchor['path']]
def path(r,n):
    p=r/n
    if p.is_symlink() or p.resolve()!=p or not p.is_relative_to(r) or not p.is_file():
        raise ValueError('unsafe or missing source: '+n)
    return p
def transform(data,reverse):
    old,new=(anchor['new'],anchor['old']) if reverse else (anchor['old'],anchor['new'])
    old=old.encode();new=new.encode()
    if data.count(old)!=1 or data.count(new): raise ValueError('Camera Clip exact anchor mismatch')
    return data.replace(old,new,1)
def verify(r,which):
    for n,h in m['files'].items():
        if sha(path(r,n))!=h[which]: raise ValueError('exact source mismatch: '+n)
    d=path(r,anchor['path']).read_bytes()
    if which=='after': d=transform(d,True)
    else: transform(d,False)
    if hashlib.sha256(d).hexdigest()!=anchor['before']: raise ValueError('Camera Clip exact preimage mismatch')
reverse=a.mode=='reverse'
verify(root,'after' if a.mode in ('verify','reverse') else 'before')
if a.mode!='verify':
    with tempfile.TemporaryDirectory() as d:
        stage=Path(d).resolve()
        for n in names:
            p=stage/n;p.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(path(root,n),p)
        cmd=['git','-C',str(stage),'apply','--no-index','--whitespace=error-all']+(['--reverse'] if reverse else [])
        subprocess.run(cmd+['--check',str(patch)],check=True)
        subprocess.run(cmd+[str(patch)],check=True)
        p=path(stage,anchor['path']);p.write_bytes(transform(p.read_bytes(),reverse))
        verify(stage,'before' if reverse else 'after')
        if a.mode!='check':
            verify(root,'after' if reverse else 'before')
            for n in names:
                p=path(root,n)
                with tempfile.NamedTemporaryFile(dir=p.parent,delete=False) as t:tmp=Path(t.name)
                try: shutil.copy2(stage/n,tmp);tmp.replace(p)
                finally:tmp.unlink(missing_ok=True)
            verify(root,'before' if reverse else 'after')
print(a.mode,'OK;',len(names),'exact sources; camera sha256:',sha(path(root,anchor['path'])))
