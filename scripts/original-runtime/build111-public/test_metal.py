"""Check the iOS Metal timeout and existing renderer soft-failure path on actual staged sources."""
import pathlib,subprocess,re,sys,tomllib
root=pathlib.Path(sys.argv[1]).resolve();eng=root/'engine'
plat=subprocess.check_output(['rustc','--print','cfg','--target','aarch64-apple-ios'],text=True).splitlines()
assert 'target_os="ios"' in plat
toml=tomllib.loads((eng/'Cargo.toml').read_text())
assert toml['patch']['crates-io']['wgpu-hal']['path']=='third_party/wgpu-hal'
s=(eng/'third_party/wgpu-hal/src/metal/surface.rs').read_text()
assert s.count('render_layer.setAllowsNextDrawableTimeout(cfg!(target_os = "ios"));')==1
assert s.count('setAllowsNextDrawableTimeout(')==1
acquire=s.split('unsafe fn acquire_texture(',1)[1]
assert acquire.index('.nextDrawable()')<acquire.index('None => return Err(crate::SurfaceError::Timeout),')
gfx=(eng/'crates/horizon-client-render/src/gfx.rs').read_text()
assert re.search(r'Some\(wgpu::CurrentSurfaceTexture::Timeout\s*\|\s*wgpu::CurrentSurfaceTexture::Occluded\)\s*=>\s*\{\s*return Ok\(false\);',gfx)
print('HPE111_IOS_METAL_GRACEFUL_TIMEOUT_SOURCE_PASS')
