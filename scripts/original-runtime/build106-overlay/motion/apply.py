#!/usr/bin/env python3
"""Apply only the targeted client compatibility delta to an exact staged B105 copy."""
import argparse, hashlib, json, subprocess, tempfile, shutil
from pathlib import Path
here = Path(__file__).resolve().parent
m = json.loads((here / 'manifest.json').read_bytes())
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
patch = here / 'source.patch'
assert sha(patch) == m['source_patch_sha256'], 'patch integrity failure'
args = argparse.ArgumentParser()
args.add_argument('root', type=Path)
args.add_argument('mode', choices=('check','apply','verify','reverse'))
a = args.parse_args(); root = a.root.resolve(strict=True)
def path(r,n):
    p=r/n
    if p.is_symlink() or p.resolve() != p or not p.is_relative_to(r) or not p.is_file():
        raise ValueError('unsafe or missing source: '+n)
    return p
def verify(r, which):
    for n,h in m['files'].items():
        if sha(path(r,n)) != h[which]: raise ValueError('exact source mismatch: '+n)
reverse=a.mode=='reverse'
verify(root,'after' if a.mode in ('verify','reverse') else 'before')
if a.mode != 'verify':
    with tempfile.TemporaryDirectory() as d:
        stage=Path(d).resolve()
        for n in m['files']:
            p=stage/n; p.parent.mkdir(parents=True,exist_ok=True); shutil.copy2(path(root,n),p)
        cmd=['git','-C',str(stage),'apply','--no-index','--whitespace=error-all']+(['--reverse'] if reverse else [])
        subprocess.run(cmd+['--check',str(patch)],check=True)
        subprocess.run(cmd+[str(patch)],check=True)
        verify(stage,'before' if reverse else 'after')
        if a.mode!='check':
            verify(root,'after' if reverse else 'before')
            for n in m['files']:
                p=path(root,n)
                with tempfile.NamedTemporaryFile(dir=p.parent,delete=False) as t: tmp=Path(t.name)
                try: shutil.copy2(stage/n,tmp); tmp.replace(p)
                finally: tmp.unlink(missing_ok=True)
            verify(root,'before' if reverse else 'after')
print(a.mode,'OK;',len(m['files']),'exact sources')
