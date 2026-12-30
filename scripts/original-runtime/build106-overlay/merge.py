#!/usr/bin/env python3
"""Merge only reviewed deltas against a verified private Build104 source.
All source and merge receipts stay on the owner-authorized ephemeral runner.
A conflict must stop the build without printing or publishing private source.
"""
import hashlib, json, os, shutil, subprocess, sys, tempfile
from pathlib import Path
here=Path(__file__).resolve().parent
root=Path.cwd().resolve()
runner=Path(os.environ['RUNNER_TEMP']).resolve(strict=True)
cache=runner/'hpe106-merge-state'
layers=[here/'visual105',here/'motion']
def need(ok,msg):
    if not ok: raise RuntimeError(msg)
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def checked(base,n,must=True):
    p=base/n
    need(p.is_relative_to(base) and p.resolve()==p and not p.is_symlink(),'unsafe source path')
    if must: need(p.is_file(),'missing source')
    return p
names=[]
for layer in layers:
    m=json.loads((layer/'manifest.json').read_text())
    names.extend(m['files'])
    if 'exact_anchor' in m: names.append(m['exact_anchor']['path'])
need(len(names)==len(set(names))==14,'unexpected overlay scope')
names=sorted(names)
def clone(src,dst):
    for n in names:
        a=checked(src,n);b=checked(dst,n,False)
        b.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(a,b)
def quiet(cmd):
    need(subprocess.run(cmd,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==0,
         'reviewed candidate preimage/patch check failed')
def hashset(base):
    return {n:sha(checked(base,n)) for n in names}
def receipt():
    p=cache/'receipt.json'
    need(p.is_file() and not p.is_symlink(),'missing merge receipt')
    return json.loads(p.read_bytes())
def reviewed_resolution(n, a, b, c, rows):
    # The owner supplied both exact B104 files for manual conflict review.
    # Strictly pin all three inputs, apply only reviewed line edits, and
    # require the expected resolved bytes. No private source is serialized.
    row=rows[n]
    need(sha(a)==row['before'] and sha(b)==row['common'] and sha(c)==row['desired'],
         'reviewed resolution preimage differs')
    lines=a.read_bytes().decode('utf-8').splitlines(keepends=True)
    prev=0
    for op in row['edits']:
        i,j=op['start'],op['end']
        need(isinstance(i,int) and isinstance(j,int) and prev<=i<=j<=len(lines),
             'invalid reviewed resolution range')
        prev=j
    for op in reversed(row['edits']):
        lines[op['start']:op['end']]=op['replacement'].splitlines(keepends=True)
    result=''.join(lines).encode('utf-8')
    need(hashlib.sha256(result).hexdigest()==row['after'],'reviewed resolution output differs')
    return result
def capture():
    need(not cache.is_symlink(),'unsafe cache')
    if cache.exists():
        need(hashset(root)==hashset(cache/'common'),'B103 replay preimage differs');return
    os.umask(0o077);cache.mkdir(mode=0o700)
    for n in ('common','desired'):
        d=cache/n;d.mkdir(mode=0o700);clone(root,d)
    for layer in layers:
        for mode in ('check','apply','verify'):
            quiet([sys.executable,str(layer/'apply.py'),str(cache/'desired'),mode])
    print('HPE106_EXACT_REVIEWED_B103_DELTAS_READY')
def apply():
    need(cache.is_dir() and not cache.is_symlink(),'capture first')
    original=cache/'b104';merged=cache/'merged'
    if (cache/'receipt.json').exists():
        m=receipt()
        need(hashset(root)==m['before'] and hashset(original)==m['before']
             and hashset(merged)==m['after'],'B104 replay integrity')
    else:
        need(not original.exists() and not merged.exists(),'unfinished merge')
        original.mkdir(mode=0o700);merged.mkdir(mode=0o700);clone(root,original)
        doc=json.loads((here/'resolution.json').read_text())
        rows=doc['files']
        need(doc['schema']==1 and doc['b104_source_patch_sha256']=='fa4e1f91474f93af13824f8b0e275e2c0cd127ebf923565d6813ddb6d06ea5c7'
             and set(rows)=={n for n in names if n.endswith('/visuals/companion.rs') or n.endswith('/visuals/mod.rs')},
             'unexpected manual resolution scope')
        conflicts=[]
        for n in names:
            a=checked(original,n); b=checked(cache/'common',n); c=checked(cache/'desired',n)
            if n in rows:
                resolved=reviewed_resolution(n,a,b,c,rows)
            else:
                r=subprocess.run(['git','merge-file','-p',str(a),str(b),str(c)],capture_output=True)
                if r.returncode!=0:
                    conflicts.append(n.rsplit('/',1)[-1]);continue
                resolved=r.stdout
            p=checked(merged,n,False);p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(resolved)
        if conflicts:
            # Only names of already public code files, never private content.
            print('STOP Build104 and requested delta conflict in: '+', '.join(conflicts))
            raise RuntimeError('three-way source merge needs reviewed resolution')
        m={'before':hashset(original),'after':hashset(merged)}
        (cache/'receipt.json').write_text(json.dumps(m,sort_keys=True))
    (cache/'active').write_text('1')
    clone(merged,root);verify()
    print('HPE106_B104_CLEAN_THREE_WAY_MERGE_PASS')
def verify():
    m=receipt()
    need(hashset(root)==m['after'],'merged source hash mismatch')
def reverse():
    m=receipt();verify()
    need(hashset(cache/'b104')==m['before'],'original source hash mismatch')
    clone(cache/'b104',root)
    need(hashset(root)==m['before'],'B104 restore failed')
    (cache/'active').unlink(missing_ok=True)
    print('HPE106_B104_EXACT_RESTORE_PASS')
def cleanup():
    need(os.environ.get('GITHUB_ACTIONS')=='true' and Path(os.environ['GITHUB_WORKSPACE']).resolve()==root,'cleanup scope')
    if not cache.is_dir() or cache.is_symlink():return
    if (cache/'active').is_file():
        # Restore the pinned original runner snapshot even if a failed compile
        # interrupted an earlier step; do not emit its content.
        m=receipt();need(hashset(cache/'b104')==m['before'],'cleanup original hash mismatch')
        clone(cache/'b104',root)
    shutil.rmtree(cache)
    print('HPE106_PRIVATE_MERGE_CACHE_REMOVED')
try:
    modes={'capture':capture,'apply':apply,'verify':verify,'reverse':reverse,'cleanup':cleanup}
    need(len(sys.argv)==2 and sys.argv[1] in modes,'invalid merge mode')
    modes[sys.argv[1]]()
except BaseException as e:
    # Assertions above permit only fixed non-content guidance. Never publish
    # subprocess stdout, raw exceptions, or merge-file conflict markers.
    msg=str(e) if isinstance(e,RuntimeError) else 'private merge gate failed'
    print('STOP '+msg,file=sys.stderr);raise SystemExit(1)
