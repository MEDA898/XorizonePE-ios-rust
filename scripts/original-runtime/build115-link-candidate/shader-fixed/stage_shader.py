"""Both reviewed shader overlays, pinned B112 source. No dynamic trust of staged hashes."""
from __future__ import annotations
import hashlib, json, os, re, subprocess, sys, tempfile
from pathlib import Path

HERE=Path(__file__).resolve().parent
M=json.loads((HERE/'shader-manifest.json').read_text())
NAMES=('shader-prior.patch','shader-pressure.patch')
ANCHORS={
 'engine/crates/horizon-client-render/src/gfx.rs':'ce2d0171ad591fa08ec2ad30ffd2135bdcedff819d25424fd4076453d1c8d1d6',
 'engine/crates/horizon-client/src/game.rs':'ffbd312f3fee43a97682e06371517ea6a714921e53c764e870e927d87088232f',
}
ALLOWED={
 'engine/crates/horizon-client-render/src/gfx.rs',
 'engine/crates/horizon-client-render/src/gfx/arena.rs',
 'engine/crates/horizon-client-render/src/gfx/pack_images.rs',
 'engine/crates/horizon-client-render/src/gfx/pack_post.rs',
 'engine/crates/horizon-client-render/src/gfx/pack_post/custom_type_tests.rs',
 'engine/crates/horizon-client-render/src/gfx/pack_post/world_target_tests.rs',
 'engine/crates/horizon-client/src/game.rs',
 'engine/crates/horizon-client/src/game/shader_packs.rs',
 'engine/crates/horizon-shaders/src/post.rs',
 'engine/crates/horizon-shaders/src/properties.rs',
 'engine/third_party/wgpu-hal/src/metal/device.rs',
}
def need(ok,msg):
    if not ok: raise RuntimeError(msg)
def sha(b):return hashlib.sha256(b).hexdigest()
def scoped(root,n):
    p=root/n
    need(n in ALLOWED and p.resolve()==p and p.is_relative_to(root) and p.is_file() and not p.is_symlink(),'shader source scope: '+n)
    return p
def run(root,*args):
    return subprocess.check_output(args,cwd=root)
def patchfile(step):
    p=HERE/step['patch']
    need(step['patch'] in NAMES and p.parent==HERE and p.resolve()==p and sha(p.read_bytes())==step['digest'],'shader patch identity')
    return p
def targets(step,root):
    p=patchfile(step); data=p.read_bytes()
    # Modified source files only. No path, mode or binary operations.
    need(not re.search(rb'(?m)^(rename from|rename to|copy from|copy to|GIT binary patch|old mode|new mode|new file mode|deleted file mode)\b',data),'shader patch mode')
    names=[]
    for ln in run(root,'git','apply','--numstat','-z',str(p)).split(b'\0'):
        if not ln:continue
        a,b,n=ln.decode().split('\t',2)
        need(a.isdecimal() and b.isdecimal() and n not in names and n in ALLOWED,'shader patch file scope')
        names.append(n)
    need(set(names)==set(step['files']),'shader patch file set')
    return p
def strict_hunks(p,n):
    data=p.read_bytes()
    marker=('--- a/'+n+'\n+++ b/'+n+'\n').encode()
    need(data.count(marker)==1,'shader unique path '+n)
    seg=data.split(marker,1)[1].split(b'diff --git ',1)[0].splitlines(keepends=True)
    hunks=[]
    for l in seg:
        if l.startswith(b'@@ '):hunks.append([])
        else:
            need(hunks and l[:1] in (b'+',b'-',b' '),'shader unified hunk syntax')
            hunks[-1].append(l)
    need(bool(hunks),'shader hunks nonempty')
    return [(b''.join(l[1:] for l in h if l[:1] in (b'-',b' ')),
             b''.join(l[1:] for l in h if l[:1] in (b'+',b' '))) for h in hunks]
def inverse_proof(data,n,spec):
    # All bytes outside the exact unique patch hunks must match a historical
    # full-file B112 hash. No postimage derived by trusting the runner.
    need(n in ANCHORS and spec['anchor']==ANCHORS[n],'shader historical hash anchor')
    need(spec['reverse'] in ([NAMES[0]],[NAMES[1]],[NAMES[1],NAMES[0]]),'shader inverse proof chain')
    for name in spec['reverse']:
        step=next(s for s in M['steps'] if s['patch']==name)
        p=patchfile(step)
        pairs=strict_hunks(p,n)
        # Git patch's hunks are non-overlapping in the same patch. Prove matching
        # exact context and transform backwards in descending source order.
        for old,new in reversed(pairs):
            need(new and data.count(new)==1,'shader inverse postimage must be exact and unique: '+n)
            data=data.replace(new,old,1)
    need(sha(data)==spec['anchor'],'shader historical complete preimage mismatch: '+n)
def verify(root,rows,side):
    for n,r in rows.items():
        data=scoped(root,n).read_bytes(); want=r[side]
        if isinstance(want,dict):
            inverse_proof(data,n,want)
            print('HPE_SHADER_FINAL_FULL_SHA256',n,sha(data))
        else:
            need(sha(data)==want,'shader exact '+side+' image mismatch: '+n)
def patch(root,step,back=False):
    p=targets(step,root)
    verify(root,step['files'],'after' if back else 'before')
    # Before apply the exact context of each immutable hunk must be present
    # once. This guards against shifting an insertion into an unrelated method.
    for n in step['files']:
        data=scoped(root,n).read_bytes()
        for old,new in strict_hunks(p,n):
            selected=new if back else old
            need(selected and data.count(selected)==1,'shader source hunk unique: '+n)
    args=['git','apply','--whitespace=error-all']+(['--reverse'] if back else [])
    run(root,*args,'--check',str(p))
    run(root,*args,str(p))
    verify(root,step['files'],'before' if back else 'after')
def main():
    need(len(sys.argv)==3,'usage: stage_shader.py <root> apply|verify|reverse')
    root=Path(sys.argv[1]).resolve(); mode=sys.argv[2]
    need(M['base_commit']=='a331ad78226a3b7104a17140623b2ae5fab52269' and M['engine_commit']=='69462f01ee04c2d1040eb553fdbfc70217f71ff3' and M['schema']==1,'shader base identity')
    need(set(M['files'])==ALLOWED and [s['patch'] for s in M['steps']]==list(NAMES),'shader manifest scope and order')
    for n,anchor in ANCHORS.items():need(M['files'][n]['before']==anchor,'shader historical full-file anchor')
    if mode=='apply':
        verify(root,M['files'],'before')
        for s in M['steps']:patch(root,s)
        verify(root,M['files'],'after')
    elif mode=='verify':
        verify(root,M['files'],'after')
    elif mode=='reverse':
        verify(root,M['files'],'after')
        for s in reversed(M['steps']):patch(root,s,True)
        verify(root,M['files'],'before')
    else: raise SystemExit('invalid shader stage mode')
    print('HPE_SHADER_BOTH_OVERLAYS_'+mode.upper()+'_PASS')
if __name__=='__main__':main()
