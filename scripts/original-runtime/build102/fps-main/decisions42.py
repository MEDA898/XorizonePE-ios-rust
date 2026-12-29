"""Isolate actual gfx.rs expressions and run the pass selection truth table with rustc.
This checks pass selection, not GPU output. Run from a prepared C42 stage."""
from pathlib import Path
import tempfile,subprocess
src=Path('engine/crates/horizon-client-render/src/gfx.rs').read_text().split('fn draw_overlay(',1)[1]
def stmt(q):
    a=src.index(q)
    return src[a:src.index(';',a)+1]
radius=stmt('let radius = frame.menu_blur.filter')
panel=stmt('let panel_pass = spatial')
late=stmt('let menu_blur = radius.filter')
sampler=stmt('.filter(|_| self.hv_canvas.liquid && radius.is_some()')
# Use bools for the presence of COPY_SRC and a texture, never construct a device.
radius=radius.replace('self.config.usage.contains(wgpu::TextureUsages::COPY_SRC)','copy_src')
rust="""
struct Overlay { hand_drawn: bool }
struct Frame { menu_blur: Option<f32> }
struct Canvas { open: bool, liquid: bool }
struct Gfx { hv_canvas: Canvas }
impl Gfx {
    fn plan(&self, frame: Frame, overlay: Overlay, spatial: bool, copy_src: bool, has_view:bool) -> (u32,bool) {
        RADIUS
        PANEL
        LATE
        let back=has_view.then_some(1u8) SAMPLER
        let runs=u32::from(panel_pass && radius.is_some())+u32::from(menu_blur.is_some());
        (runs,back.is_some())
    }
}
fn main(){
    for mask in 0..128{
        let bit=|n:u32| mask & (1i32<<n)!=0;
        let (spatial,hand,open,liquid,copy,enabled,view)=(bit(0),bit(1),bit(2),bit(3),bit(4),bit(5),bit(6));
        let frame=Frame{menu_blur:enabled.then_some(0.193)};
        let gfx=Gfx{hv_canvas:Canvas{open,liquid}};
        let (runs,bound)=gfx.plan(frame,Overlay{hand_drawn:hand},spatial,copy,view);
        assert!(runs<=1,"duplicate work, {mask}");
        assert_eq!(runs==1,copy && enabled && (!spatial || hand || open),"pass {mask}");
        if open {assert_eq!(bound,liquid && enabled && copy && view,"wrong source {mask}");}
        if !view || !liquid || !enabled || !copy {assert!(!bound,"stale view {mask}");}
    }
    println!("PASS 128 pass-selection combinations");
}
""".replace('RADIUS',radius).replace('PANEL',panel).replace('LATE',late).replace('SAMPLER',sampler)
with tempfile.TemporaryDirectory() as t:
    file=Path(t)/'pass.rs'
    file.write_text(rust)
    out=Path(t)/'probe'
    subprocess.run(['rustc','--edition','2024','-C','strip=symbols',str(file),'-o',str(out)],check=True)
    subprocess.run([str(out)],check=True)
