"""Derive Build106 packaging helpers from exact reviewed Build102 scripts.
No change to the historical gates, keys, or private companion input.
"""
from pathlib import Path
import hashlib
root=Path.cwd()
pack=root/'scripts/original-runtime/build102/packaging.py'
private=root/'scripts/original-runtime/build102-private-companion/private_stage.py'
def adapt(p,digest,edits,out):
    data=p.read_bytes()
    if hashlib.sha256(data).hexdigest()!=digest: raise RuntimeError('historical script hash mismatch')
    for a,b in edits:
        if data.count(a)!=1: raise RuntimeError('exact version adaptation anchor missing')
        data=data.replace(a,b,1)
    q=p.with_name(out)
    if q.exists(): raise RuntimeError('unexpected helper already present')
    compile(data,str(q),'exec')
    q.write_bytes(data)
adapt(pack,'c9b30a1c7bd3254069bddda34a488cf28b253b6351c8d7ee767ecde1519e366d',[(b"get('HPE_RELEASE_BUILD')=='102'",b"get('HPE_RELEASE_BUILD')=='106'"),(b'internal_test_build=102)',b'internal_test_build=106)')],'packaging106.py')
adapt(private,'f0c17ac409d20f8f1293e05c713f3c3b371c93fe9bc498ecdd06614def353689',[(b"scripts/original-runtime/build102/packaging.py",b"scripts/original-runtime/build102/packaging106.py"),(b"Horizon-PE-0.24.38-build102.ipa.age",b"Horizon-PE-0.24.38-build106.ipa.age")],'private_stage106.py')
print('HPE_B106_VERSION_ADAPTATION_FROM_EXACT_B102_PASS')
# Execute the actual tested pointer opacity logic on the production staged file.
import subprocess, tempfile
markers=root/'engine/crates/horizon-client/src/game/visuals/markers.rs'
mod=root/'engine/crates/horizon-client/src/game/visuals/mod.rs'
s=markers.read_text(); m=mod.read_text()
unit=m[m.index('fn ease(t: f32)'):m.index('fn delta(a: f32')]+s[s.index('fn pointer_weight'):s.index('fn pointer_mark')]
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'pointer.rs'; p.write_text(unit)
    out=Path(d)/'pointer-tests'
    subprocess.run(['rustc','--edition','2024','--test',str(p),'-o',str(out)],check=True)
    subprocess.run([str(out)],check=True)

ui=(root/'engine/crates/horizon-client/src/game/visuals/ui.rs').read_text()
unit='type Rect = [f32;4];\n'+ui[ui.index('pub(super) fn stretch_rect'):ui.index('fn contains(')].replace('pub(super) fn','fn')
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'resize.rs';p.write_text(unit)
    out=Path(d)/'resize-tests'
    subprocess.run(['rustc','--edition','2024','--test',str(p),'-o',str(out)],check=True)
    subprocess.run([str(out)],check=True)
canvas=(root/'engine/crates/horizon-client-render/src/gfx/visuals.rs').read_text()
method=canvas[canvas.index('    pub fn hud_checkpoint'):canvas.index('    /// These view-dependent labels',canvas.index('    pub fn hud_checkpoint'))]
unit='#[derive(Clone,Copy)] struct Vertex {pos:[f32;4],style:[f32;4]}\nstruct Canvas {ui:Vec<Vertex>,size:[f32;2],opening:f32}\nimpl Canvas {\n'+method+'}\n#[test]\nfn scoped_canvas_stretch_keeps_previous_geometry_and_shader() {\n let v=Vertex{pos:[-0.8,0.8,0.,1.],style:[50.,25.,8.,2.]};\n let w=Vertex{pos:[-0.6,0.6,0.,1.],style:[50.,25.,8.,2.]};\n let mut c=Canvas{ui:vec![v,w],size:[1000.,500.],opening:1.};\n c.stretch_hud_since(1,[100.,50.,100.,50.],[100.,50.,200.,50.]);\n assert_eq!(c.ui[0].pos,v.pos);\n assert!((c.ui[1].pos[0]+0.4).abs()<0.00001);\n assert!((c.ui[1].pos[1]-0.6).abs()<0.00001);\n assert_eq!(c.ui[1].style,[100.,25.,8.,2.]);\n}\n'
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'canvas_resize.rs';p.write_text(unit)
    out=Path(d)/'canvas-resize-tests'
    subprocess.run(['rustc','--edition','2024','--test',str(p),'-o',str(out)],check=True)
    subprocess.run([str(out)],check=True)

assist=(root/'engine/crates/horizon-client/src/game/visuals/assist.rs').read_text()
unit=assist[assist.index('#[derive(Default)]\nstruct Flight'):assist.index('#[derive(Default)]\npub(super) struct Placement')]+assist[assist.index('impl Flight {'):assist.index("impl Game<'_> {",assist.index('impl Flight {'))]+'#[derive(Clone,Copy)] enum Fx {Fly,WaterSpeed}\n#[derive(Default)] struct Settings {on:bool}\n#[derive(Default)] struct Assist {fly:Flight}\n#[derive(Default)] struct Visuals {flight:Settings,water:Settings,assist:Assist}\nimpl Visuals {fn get(&self,f:Fx)->&Settings{match f{Fx::Fly=>&self.flight,Fx::WaterSpeed=>&self.water}} fn cfg_mut(&mut self)->&mut Self{self} fn set(&mut self,f:Fx)->&mut Settings{match f{Fx::Fly=>&mut self.flight,Fx::WaterSpeed=>&mut self.water}}}\n#[derive(Default)] struct Game {local:bool,visuals:Visuals}\nimpl Game {fn has_singleplayer_server(&self)->bool{self.local}\n'+assist[assist.index('    pub(in super::super) fn stop_remote_flight_assist'):assist.index('    pub(in super::super) fn assists_movement')].replace('pub(in super::super) fn','fn')+'}\n#[test]\nfn stops_automatic_flight_after_remote_correction() {\n let mut g=Game::default();g.visuals.flight.on=true;\n g.visuals.assist.fly.sample(true,false,false,0);\n assert!(g.visuals.assist.fly.pulse.is_some());\n g.stop_remote_flight_assist();\n assert!(!g.visuals.flight.on);assert!(g.visuals.assist.fly.pulse.is_none());\n assert!(!g.visuals.assist.fly.sample(false,false,false,0));\n}\n#[test]\nfn remote_water_correction_stops_water_only() {\n let mut g=Game::default();g.visuals.flight.on=true;g.visuals.water.on=true;\n g.stop_remote_water_assist();assert!(!g.visuals.water.on);assert!(g.visuals.flight.on);\n}\n#[test]\nfn retains_singleplayer_behavior() {\n let mut g=Game{local:true, ..Default::default()};g.visuals.flight.on=true;g.visuals.water.on=true;\n g.stop_remote_flight_assist();g.stop_remote_water_assist();\n assert!(g.visuals.flight.on&&g.visuals.water.on);\n}\n'

with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'movement_stop.rs';p.write_text(unit)
    out=Path(d)/'movement-stop-tests'
    subprocess.run(['rustc','--edition','2024','--test',str(p),'-o',str(out)],check=True)
    subprocess.run([str(out)],check=True)
