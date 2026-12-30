"""Public-only B109 stage: exact public B102 and reviewed public deltas.
Checks every pre/postimage and reverses before historical gates. No private input.
"""
from pathlib import Path
import hashlib,json,os,re,subprocess,sys
ROOT=Path.cwd().resolve()
HERE=Path(__file__).resolve().parent
def need(ok,msg):
    if not ok: raise RuntimeError(msg)
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
m=json.loads((HERE/'manifest.json').read_bytes())
need(m['schema']==1 and m['base']=='4a407b13adf8b3dddca5b67a7e6e8e8926b31f44','B109 public base identity')
steps=m['steps']
need([s['patch'] for s in steps]==['visuals.patch','build103-network.patch','build106-overlay_visual105.patch','build106-overlay_motion.patch'],'B109 stage order')
def check_scope(n):
    p=ROOT/n
    need(p.resolve()==p and p.is_relative_to(ROOT) and not p.is_symlink(),'B109 path safety')
    need(n.startswith('engine/crates/horizon-client/src/game/visuals/') and n.endswith('.rs') or n in {
       'engine/crates/horizon-client/src/game/names.rs','engine/crates/horizon-client/src/game/remote.rs',
       'engine/crates/horizon-client/src/game/fov.rs','engine/crates/horizon-client/src/game/render_tick.rs',
       'engine/crates/horizon-client-render/src/gfx/visuals.rs','ios/VisualsTestAccess.swift'},'B109 path allowlist')
    return p
def verify(rows, key):
    for n,h in rows.items():
        p=check_scope(n)
        need(sha(p)==h[key],'B109 image mismatch '+n.rsplit('/',1)[-1])
def patch(step,reverse):
    src=HERE/step['patch'];rows=step['files']
    need(sha(src)==step['sha256'],'B109 patch digest')
    paths=re.findall(rb'^diff --git a/(\S+) b/(\S+)$',src.read_bytes(),re.M)
    need(len(paths)==len(rows) and {a.decode() for a,b in paths if a==b}==set(rows),'B109 patch exact scope')
    verify(rows,'after' if reverse else 'before')
    cmd=['git','apply','--whitespace=nowarn']+(['--reverse'] if reverse else [])
    for extra in (['--check'],[]):
        subprocess.run(cmd+extra+[str(src)],cwd=ROOT,check=True)
    verify(rows,'before' if reverse else 'after')
def final_rows():
    result={}
    for s in steps:
        result.update(s['files'])
    return result
def regression():
    v=ROOT/'engine/crates/horizon-client/src/game/visuals'
    body=(v/'mod.rs').read_text()
    guard=body.split('pub(super) fn visuals_tick(&mut self) {',1)[1]
    core=guard.split('        if let Some(start)',1)[0]
    need('self.res.rest.get().is_none()' in core and 'self.visuals.sync_test_access();' in core and 'return;' in core,'B109 early readiness and lease revocation guard')
    for file,entry in [('ui.rs','pub(super) fn draw('),('scene.rs','pub(super) fn scene(')]:
        text=(v/file).read_text().split(entry,1)[1]
        need('g.res.rest.get().is_none() { return; }' in text.split('\n',2)[1],'B109 draw readiness guard')
    ui=(v/'ui.rs').read_text();config=(v/'config.rs').read_text();panel=(v/'panels.rs').read_text()
    need('Fx::Swing=>8' in config and '"Saber", "Lunge", "Sweep", "Rebound"' in ui,'B109 eight styles')
    need('Toggle(Fx::View)' in panel and 'Toggle(Fx::NoBob)' in panel and 'Flag(f, 0)' in panel,'B109 both-hand and position controls')
    sw=(ROOT/'ios/VisualsTestAccess.swift').read_text()
    need('self?.holdGestureFrame()\n                self?.suspend()' in sw and 'self?.releaseGestureFrame(); self?.suspend()' in sw,'B109 revoke unchanged on lifecycle transition')
    need('snapshot.isUserInteractionEnabled=false' in sw and 'snapshot.accessibilityElementsHidden=true' in sw,'B109 snapshot presentation only')
    need('nativeVisualsTestLease(0)' in sw and 'VisualsTestRequestGuard.accepts' in sw,'B109 authorization retained')
    need(not (v/'companion/labubu.mesh').exists() and not (v/'companion/labubu.rs').exists(),'No owner-private assets')
    # Compile and exercise the EXACT startup guard from actual source in a
    # minimal OnceLock host; panic if it calls resources before publication.
    import tempfile
    code=b'''use std::sync::OnceLock;
struct Resources { rest: OnceLock<()> }
#[derive(Default)]struct Visuals { ticks:usize }
impl Visuals {fn sync_test_access(&mut self)->bool{self.ticks+=1;true}}
struct Game {res:Resources,visuals:Visuals,world_ticks:usize}
impl Game {
fn visuals_tick(&mut self) {
'''+core.encode()+b'''
self.res.rest.get().expect("world resources joined before entry");
self.world_ticks+=1;
}
}
#[test] fn load_then_play_and_keep_revocation() {
let mut g=Game{res:Resources{rest:OnceLock::new()},visuals:Visuals::default(),world_ticks:0};
for _ in 0..100 {g.visuals_tick();}
assert_eq!(g.visuals.ticks,100);assert_eq!(g.world_ticks,0);
g.res.rest.set(()).unwrap();
g.visuals_tick();assert_eq!(g.world_ticks,1);
}
'''
    with tempfile.TemporaryDirectory() as td:
        p=Path(td)/'startup.rs';p.write_bytes(code);out=Path(td)/'test'
        subprocess.run(['rustc','--edition=2024','--test',str(p),'-o',str(out)],check=True)
        subprocess.run([str(out)],check=True)
        swing=Path(td)/'swing.rs'
        swing.write_text('fn ease(t:f32)->f32{let t=t.clamp(0.,1.);t*t*(3.-2.*t)}\n#[path="'+str(v/'swing_motion.rs')+'"] mod swing_motion;\n')
        subprocess.run(['rustc','--edition=2024','--test',str(swing),'-o',str(out)],check=True)
        subprocess.run([str(out)],check=True)
    print('HPE109_STARTUP_GUARD_SWING_AND_PRESENTATION_PASS')
if __name__=='__main__':
    mode=sys.argv[1]
    if mode=='apply':
        for s in steps: patch(s,False)
        verify(final_rows(),'after')
        regression()
        print('HPE109_PUBLIC_SOURCE_APPLY_PASS')
    elif mode=='verify':
        verify(final_rows(),'after');print('HPE109_PUBLIC_SOURCE_VERIFY_PASS')
    elif mode=='reverse':
        verify(final_rows(),'after')
        for s in reversed(steps):patch(s,True)
        print('HPE109_PUBLIC_SOURCE_RESTORE_PASS')
    else: raise SystemExit('invalid stage mode')
