"""Apply host-only changes to the pinned ios-build tree. Fail on source drift."""
from pathlib import Path
import sys
import shutil

base = Path(__file__).resolve().parents[1]
crates = Path(sys.argv[1]) / 'crates'
src = crates / 'horizon-client/src'

def once(s, before, after):
    if s.count(before) != 1:
        raise ValueError(f'Unexpected upstream source around {before!r}')
    return s.replace(before, after)

def patch(path, before, after):
    path.write_text(once(path.read_text(), before, after))

shutil.copyfile(base/'scripts/bridge/voxel.rs',src/'game/voxel.rs')
shutil.copyfile(base/'scripts/bridge/ios_ffi.rs',src/'ios_ffi.rs')
shutil.copyfile(base/'scripts/bridge/resource_zip.rs',src/'resource_zip.rs')
# Use the same offline UUID implementation as the embedded client.
bridge = (base/'src/lib.rs').read_text()
bridge = once(bridge, 'md5::compute(format!("OfflinePlayer:{n}")).0', 'horizon_protocol::crypto::offline_uuid(n).to_be_bytes()')
(src/'settings_ffi.rs').write_text(bridge.replace('#[no_mangle]', '#[unsafe(no_mangle)]'))
patch(src/'main.rs', '#![forbid(unsafe_code)]', '''#![deny(unsafe_code)]
#[allow(unsafe_code)]
mod ios_ffi;
#[allow(unsafe_code)]
mod settings_ffi;''')
patch(src/'main.rs','    horizon_client::entry::main();','    ios_ffi::install();\n    horizon_client::entry::main();')
game = src/'game.rs'
s = game.read_text()
s = once(s, 'mod startup_menu;', 'mod startup_menu;\npub mod voxel;')
s = once(s, '    let vanilla_root = options.resources.clone();', '''    if cfg!(target_os = "ios") && !synchronous_startup(&options) {
        return voxel::run();
    }
    let vanilla_root = options.resources.clone();''')
# Keep Horizon's loader, renderer, startup menu and world handoff intact.
start = s.index('fn run_loading(')
body = s.index('    let progress = Progress::new();', start)
end = s.index('    let result = EventLoop::new()?.run_app', body)
helper = s[start:body].replace('fn run_loading(', 'fn make_loading(').replace('Result<()>', 'Result<App>')
helper += once(s[body:end], 'let mut app = App::Loading(Box::new(loading));', 'Ok(App::Loading(Box::new(loading)))') + '}\n'
s = s[:start] + helper + s[start:body] + '    let mut app = make_loading(options, settings, vanilla_root, pack_error, started)?;\n' + s[end:]
s = once(s, 'self.world_frames += 1;', '''self.world_frames += 1;
                            if self.world.chunks.len() > 0 {
                                static FIRST: std::sync::Once = std::sync::Once::new();
                                FIRST.call_once(|| {
                                    let line = format!("VOXEL world frame={} chunks={}\\n",
                                        self.world_frames, self.world.chunks.len());
                                    log::info!("{}", line.trim());
                                    let _ = std::fs::write("voxel-frame.txt", line);
                                });
                            }''')
game.write_text(s)
touch = crates/'horizon-client-input/src/touch/controls.rs'
patch(touch,'const HOLD: Duration = Duration::from_millis(300);','''static HOLD_MS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(300);
pub fn voxel_delay(ms: u64) {
    HOLD_MS.store(if ms == 0 {u64::MAX} else {ms}, std::sync::atomic::Ordering::Relaxed);
}''')
patch(touch,'now.duration_since(*since) >= HOLD','now.duration_since(*since) >= Duration::from_millis(HOLD_MS.load(std::sync::atomic::Ordering::Relaxed))')
# Let the settings key handle Hold vs Toggle. Do not toggle a second time on touch.
patch(src/'game/touch.rs','''self.pad.touch.sneak_taps =
            self.settings.controller.toggle_sneak && !self.settings.toggle_crouch;''','''self.pad.touch.sneak_taps = true;''')
patch(src/'game/pad.rs','if self.settings.controller.toggle_sneak && !self.settings.toggle_crouch =>','if !cfg!(target_os = "ios") && self.settings.controller.toggle_sneak && !self.settings.toggle_crouch =>')

# The fixture's protocol registry is deliberately local-only.
lan = src/'game/lan.rs'
patch(lan, '    pub(super) fn lan_open(&mut self, settings: LanSettings) -> Result<()> {',
"""    pub(super) fn lan_open(&mut self, settings: LanSettings) -> Result<()> {
        if self.options.test_terrain {
            return Err("VOXEL Lab is single-player only".into());
        }""")
