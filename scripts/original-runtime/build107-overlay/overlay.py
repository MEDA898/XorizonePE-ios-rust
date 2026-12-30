#!/usr/bin/env python3
"""Apply exact B107 visual and presentation deltas to a verified B106 stage.
No protected source or receipts leave the ephemeral runner. Reverse all bytes before
historical B106 verification; stop on hash, scope, conflict, or test failure.
"""
import hashlib,json,os,re,shutil,subprocess,sys
from pathlib import Path
root=Path.cwd().resolve(); here=Path(__file__).resolve().parent
runner=Path(os.environ['RUNNER_TEMP']).resolve(strict=True); cache=runner/'hpe107-overlay-state'
V='engine/crates/horizon-client/src/game/visuals/'
G='engine/crates/horizon-client-render/src/gfx/'
R=here/'r3.patch'; P=here/'projectile.patch'; L=here/'lifecycle.patch'; C=here/'combined.patch'
def need(ok,msg):
    if not ok: raise RuntimeError(msg)
def read(p): return json.loads(p.read_bytes())
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def manifest(leaf,patch,key):
    m=read(here/leaf);need(sha(patch)==m['patch_sha256'],'patch digest mismatch');return m[key]
r3=manifest('r3.json',R,'files'); projectile=manifest('projectile.json',P,'changed'); lifecycle=manifest('lifecycle.json',L,'files'); combined=manifest('combined.json',C,'files')
need(set(r3)=={V+n for n in ('config.rs','liquid.rs','mod.rs','panels.rs','swing_motion.rs','ui.rs','world_panel.rs')}|{G+'visuals.rs',G+'visuals.wgsl'},'R3 scope mismatch')
need(set(projectile)=={V+n for n in ('flight.rs','scene.rs','mod.rs','panels.rs')},'projectile scope mismatch')
need(set(lifecycle)=={V+'mod.rs',V+'pause.rs','ios/VisualsTestAccess.swift'},'lifecycle scope mismatch')
need(set(combined)=={V+n for n in ('mod.rs','panels.rs','liquid.rs')},'combined resolution scope mismatch')
for patch,paths in [(R,r3),(P,projectile),(L,lifecycle),(C,combined)]:
    h=re.findall(rb'^diff --git a/(\S+) b/(\S+)$',patch.read_bytes(),re.M)
    need(len(h)==len(paths) and {a.decode() for a,b in h if a==b}==set(paths),'unexpected patch paths')
need(read(here/'r3.json')['commit']==read(here/'lifecycle.json')['commit']=='712cff20b182589f5e7739506c735254e65e4706','wrong B106 ancestor')
need(read(here/'projectile.json')['base']=='5b1caead32feefc7a2530ca38bb222e93444fe5a','wrong projectile ancestor')
for n in combined:need(combined[n]['before']==r3[n]['after'],'reviewed overlap preimage mismatch')
need(lifecycle[V+'mod.rs']['before']==r3[V+'mod.rs']['before'],'lifecycle B106 preimage mismatch')
need(projectile[V+'panels.rs']['before']==r3[V+'panels.rs']['before'],'projectile B106 preimage mismatch')
projectile_only=[V+'flight.rs',V+'scene.rs']; lifecycle_only=[V+'pause.rs','ios/VisualsTestAccess.swift']
before={n:d['before'] for n,d in r3.items()};before.update({n:projectile[n]['before'] for n in projectile_only});before.update({n:lifecycle[n]['before'] for n in lifecycle_only});names=sorted(before)
expected={n:d['after'] for n,d in r3.items()};expected.update({n:combined[n]['after'] for n in combined});expected.update({n:projectile[n]['after'] for n in projectile_only});need(len(names)==13,'unexpected final scope')
def path(base,n):
    p=base/n;need(p.is_relative_to(base) and p.resolve()==p and not p.is_symlink(),'unsafe path');return p
def digest(base,n):
    p=path(base,n)
    need(not p.exists() or p.is_file(),'non-file overlay target')
    return sha(p) if p.is_file() else None
def verify_hash(base,m,msg):
    bad=[n.rsplit('/',1)[-1] for n,h in m.items() if digest(base,n)!=h]
    need(not bad,msg+': '+', '.join(bad))
def hashes(base):return {n:digest(base,n) for n in names}
def copy(src,dst):
    for n in names:
        a=path(src,n);b=path(dst,n)
        if a.is_file():b.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(a,b)
        else:b.unlink(missing_ok=True)
def quiet(cmd,cwd=root,label='candidate gate failed'):
    r=subprocess.run(cmd,cwd=cwd,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    need(r.returncode==0,label)
def patch(base,p,inc=(),reverse=False):
    a=['git','apply','--whitespace=error']+(['--reverse'] if reverse else [])+['--include='+i for i in inc]
    for mode in (['--check'],[]):quiet(a+mode+[str(p)],base,'patch preflight or apply failed: '+p.name)
def stages(base,reverse=False):
    steps=[(R,()),(C,()),(P,projectile_only),(L,lifecycle_only)]
    for p,inc in reversed(steps) if reverse else steps:patch(base,p,inc,reverse)
def receipt():return read(cache/'receipt.json')
def apply():
    verify_hash(root,before,'exact assembled B106 mismatch')
    need(not cache.is_symlink(),'unsafe cache')
    old=cache/'before';new=cache/'after';replay=cache/'reverse-check'
    if (cache/'receipt.json').is_file():
        m=receipt();need(m['before']==before and set(m['after'])==set(names),'wrong replay receipt');verify_hash(old,before,'saved baseline mismatch');verify_hash(new,m['after'],'saved overlay mismatch')
    else:
        need(not cache.exists(),'unfinished candidate cache');os.umask(0o077);cache.mkdir(mode=0o700)
        for d in (old,new,replay):d.mkdir(mode=0o700)
        copy(root,old);copy(old,new)
        patch(new,R);verify_hash(new,{n:r3[n]['after'] for n in r3},'R3 output mismatch')
        patch(new,C);patch(new,P,projectile_only);patch(new,L,lifecycle_only)
        verify_hash(new,expected,'combined output mismatch')
        # For Swift/pause only exact before digests were available to the worker;
        # require a reversible exact patch and a full Apple target check later.
        for n in lifecycle_only:need(digest(new,n)!=before[n] and digest(new,n) is not None,'missing lifecycle change')
        quiet([sys.executable,str(here/'combined_check.py'),str(new)],label='combined UI regression gate failed')
        quiet([sys.executable,str(here/'lifecycle_check.py'),str(new)],label='lifecycle state-machine gate failed')
        copy(new,replay);stages(replay,True);verify_hash(replay,before,'reverse byte mismatch');shutil.rmtree(replay)
        m={'before':before,'after':hashes(new)};(cache/'receipt.json').write_text(json.dumps(m,sort_keys=True));print('HPE107_OVERLAY_EXACT_HASHES_R3_PROJECTILES_LIFECYCLE_TESTS_PASS')
    (cache/'active').write_text('1');copy(new,root);verify();print('HPE107_REVIEWED_OVERLAY_APPLIED')
def verify():
    m=receipt();need(set(m['after'])==set(names),'receipt scope mismatch');verify_hash(root,m['after'],'active overlay mismatch')
def reverse():
    verify();verify_hash(cache/'before',before,'baseline cache mismatch');copy(cache/'before',root);verify_hash(root,before,'B106 restore mismatch');(cache/'active').unlink(missing_ok=True);print('HPE107_B106_EXACT_RESTORE_PASS')
def cleanup():
    need(os.environ.get('GITHUB_ACTIONS')=='true' and Path(os.environ['GITHUB_WORKSPACE']).resolve()==root,'cleanup scope')
    if not cache.is_dir() or cache.is_symlink():return
    if (cache/'active').is_file():verify_hash(cache/'before',before,'cleanup baseline mismatch');copy(cache/'before',root)
    shutil.rmtree(cache);print('HPE107_PRIVATE_CACHE_REMOVED')
try:
    commands={'apply':apply,'verify':verify,'reverse':reverse,'cleanup':cleanup};need(len(sys.argv)==2 and sys.argv[1] in commands,'invalid mode');commands[sys.argv[1]]()
except Exception as e:
    print('STOP '+(str(e) if isinstance(e,RuntimeError) else 'B107 private overlay gate failed'),file=sys.stderr);raise SystemExit(1)
