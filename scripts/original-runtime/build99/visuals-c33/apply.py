"""Overlay B97 or B98 after its original staging and validation. Only use a disposable copy."""
import argparse, hashlib, json, subprocess, shutil, os, tempfile
from pathlib import Path
here = Path(__file__).resolve().parent
m = json.loads((here/'manifest.json').read_bytes())
parser = argparse.ArgumentParser()
parser.add_argument('stage', type=Path)
parser.add_argument('mode', choices=['check','apply','verify','reverse'])
args = parser.parse_args()
root = args.stage.resolve(strict=True)
reverse = args.mode in ('reverse', 'verify')
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
def safe(d, key):
    p = d / key
    if not p.is_relative_to(d) or p.resolve() != p or p.is_symlink() or (p.exists() and not p.is_file()):
        raise ValueError(key)
    return p
def verify(d, expected):
    for key, h in expected.items():
        if sha(safe(d,key)) != h:
            raise ValueError('SHA mismatch or unexpected presence: '+key)
# Select by untouched distinguishing hashes, then check *every* staged file.
candidates = [name for name, row in m['bases'].items() if
    all(sha(safe(root,k)) == h for k,h in row['files'].items() if k not in m['files'])]
if len(candidates) != 1:
    raise SystemExit('Expected precisely prepared B97 or B98. Check prior stages and integrity.')
build = candidates[0]
m['base'] = m['bases'][build]['files']
print('Staged base',build,m['bases'][build]['commit'])
def state(after):
    return {**m['base'], **{f:v[int(after)] for f,v in m['files'].items()}}
verify(root, state(reverse))
if args.mode == 'verify':
    print('Verified',len(m['layers']),'Visuals layers on',build)
    raise SystemExit
with tempfile.TemporaryDirectory() as td:
    work = Path(td).resolve()
    for key in m['files']:
        p = safe(root,key)
        q = safe(work,key)
        q.parent.mkdir(parents=True,exist_ok=True)
        if p.exists():
            shutil.copy2(p,q)
    for layer in (reversed(m['layers']) if reverse else m['layers']):
        p = safe(here,layer['file'])
        if sha(p) != layer['sha256']:
            raise ValueError(layer['file'])
        rows = layer['files']
        verify(work, {k:v[int(reverse)] for k,v in rows.items()})
        cmd = ['git','-C', str(work/layer['root']), 'apply','--no-index','--whitespace=error-all']
        if reverse:
            cmd.append('--reverse')
        subprocess.run(cmd+['--check',str(p)],check=True)
        subprocess.run(cmd+[str(p)],check=True)
        verify(work, {k:v[int(not reverse)] for k,v in rows.items()})
        print('checked',layer['file'],len(rows))
    verify(work, {k:v[int(not reverse)] for k,v in m['files'].items()})
    if args.mode != 'check':
        verify(root,state(reverse))
        for key in m['files']:
            dst = safe(root,key)
            src = safe(work,key)
            if not src.exists():
                dst.unlink()
                continue
            with tempfile.NamedTemporaryFile(dir=dst.parent,delete=False) as f:
                tmp = Path(f.name)
            try:
                shutil.copy2(src,tmp)
                tmp.replace(dst)
            finally:
                tmp.unlink(missing_ok=True)
        verify(root,state(not reverse))
print(args.mode, 'OK')

