"""Read-only source guard for C42 shared-backdrop fallback, plus prior pass truth table."""
from pathlib import Path
import subprocess,sys
root=Path(sys.argv[1]).resolve()
source=(root/'engine/crates/horizon-client-render/src/gfx.rs').read_text()
assert source.count('let panel_pass = spatial && overlay.hand_drawn;')==1
assert source.count('let menu_blur = radius.filter(|_| !spatial || (self.hv_canvas.open && !panel_pass));')==1
assert source.count('&& (menu_blur.is_some() || (panel_pass && self.hv_canvas.open))')==1
assert source.count('if self.hv_canvas.open { None } else {\n                            self.hv_gpu.as_ref().and_then(|hv| hv.lens_bounds(true))')==1
assert source.count('if spatial && self.hv_canvas.open { None } else {\n                        self.hv_gpu.as_ref().and_then(|hv| hv.lens_bounds(false))')==1
subprocess.run([sys.executable,str(Path(__file__).with_name('decisions42.py'))],cwd=root,check=True)
print('HPE_FPS_C42_SHARED_BACKDROP_FULL_FALLBACK_PASS')
