"""Apply host-only changes to the pinned ios-build tree. Fail on source drift."""
from pathlib import Path
from lifecycle import own_session
from hud import install_hud
from live_hud import install_live_hud
from game_invites import install_invites
from server_keyboard import install_server_keyboard
import json
import os
import sys
import shutil

base = Path(__file__).resolve().parents[1]
crates = Path(sys.argv[1]) / 'crates'
src = crates / 'horizon-client/src'
install_server_keyboard(src)

def once(s, before, after):
    if s.count(before) != 1:
        raise ValueError(f'Unexpected upstream source around {before!r}')
    return s.replace(before, after)

def patch(path, before, after):
    path.write_text(once(path.read_text(), before, after))

# Match the resource pack loader after the shared ZIP safety checks.
pack_loader = crates/'horizon-client-render/src/packs.rs'
pack_anchor = 'fn pack(id: String, title: Text, source: Source) -> Option<Pack> {'
patch(pack_loader, pack_anchor, '''/// Validate metadata and usable resource entries of an already bounded ZIP.
pub fn catalog_resource_assets(raw: &[u8], names: &[String]) -> Result<bool, &'static str> {
    let meta = parse_meta(raw).ok_or("Некорректный pack.mcmeta")?;
    if !meta.get("pack").is_some_and(|p| p.is_object()) {
        return Err("Некорректный pack.mcmeta");
    }
    let overlay_assets: Vec<_> = overlays_of(&meta).iter().map(|dir| format!("{dir}/assets/")).collect();
    Ok(names.iter().filter(|name| stays_inside(name)).any(|name| {
        std::iter::once("assets/").chain(overlay_assets.iter().map(String::as_str))
            .any(|prefix| name.strip_prefix(prefix).is_some_and(|tail| !tail.is_empty()))
    }))
}

#[cfg(test)]
mod catalog_resource_assets_tests {
    use super::*;
    #[test]
    fn catalog_matches_supported_metadata_and_active_overlay() {
        let version = RESOURCE_FORMAT.0;
        let json = serde_json::json!({"pack": {}, "overlays":{"entries":[
            {"directory":"current","formats":version}, {"directory":"future","formats":version+1}
        ]}});
        let decorated = format!("\\u{feff}{json} signed");
        let good = vec!["current/assets/minecraft/textures/block/test.png".to_owned()];
        let inactive = vec!["future/assets/minecraft/textures/block/test.png".to_owned()];
        let unsafe_path = vec!["assets/../pack.mcmeta".to_owned()];
        assert_eq!(catalog_resource_assets(decorated.as_bytes(), &good), Ok(true));
        assert_eq!(catalog_resource_assets(decorated.as_bytes(), &inactive), Ok(false));
        assert_eq!(catalog_resource_assets(decorated.as_bytes(), &unsafe_path), Ok(false));
        assert!(catalog_resource_assets(br#"{"oops":{}}"#, &good).is_err());
    }
}

''' + pack_anchor)
patch(pack_loader, '            } else if name.ends_with(".zip") {',
      '''            } else if name.ends_with(".zip")
                || (format == RESOURCE_FORMAT && path.extension().is_some_and(|ext| ext.eq_ignore_ascii_case("zip"))) {
'''.rstrip())

shutil.copyfile(base/'scripts/bridge/phone_language.rs',src/'game/phone_language.rs')
shutil.copyfile(base/'scripts/bridge/pe_input.rs',src/'game/pe_input.rs')
shutil.copyfile(base/'scripts/bridge/voxel.rs',src/'game/voxel.rs')
shutil.copyfile(base/'scripts/bridge/ios_ffi.rs',src/'ios_ffi.rs')
if os.environ.get('HORIZON_SIGNED_REGISTRY', '1') == '1':
    # Pin the official verifier separately; do not upgrade the game engine.
    manifest = crates/'horizon-client/Cargo.toml'
    patch(manifest, '[dependencies]\n', """[dependencies]
pe_registry_sign = { package = "horizon-release-sign", git = "https://github.com/horizon-rust/horizon.git", rev = "aa3b2806e9b0b857774d1360fae760c90649a315" }
pe_registry_url = { package = "url", version = "2" }
pe_registry_tempfile = { package = "tempfile", version = "3" }
""")
    (src/'pe_registry_install.rs').write_text((base/'scripts/bridge/pe_registry_install.rs').read_text())
    # Reuse the synchronous bridge callback; for these opcodes the callback's
    # value is JSON on success and the normal diagnostic on failure.
    ffi = src/'ios_ffi.rs'
    patch(ffi, 'fn addon_action(op:i32,a:&str,b:&str) -> Result<(),String> {',
          '#[path = "pe_registry_install.rs"]\nmod pe_registry_install;\n\n'
          'fn addon_action(op:i32,a:&str,b:&str) -> Result<(),String> {')
    patch(ffi, '    match std::panic::catch_unwind(|| addon_action(op,a,b)) {',
          """    if matches!(op, 8 | 9) {
        return match std::panic::catch_unwind(|| pe_registry_install::run(std::path::Path::new(b), a, op==9)) {
            Ok(Ok(json)) => match CString::new(json) {
                Ok(s) => { failure(s.as_ptr()); 1 }
                Err(_) => 0,
            },
            Ok(Err(err)) => {
                if let Ok(s)=CString::new(err.replace('\\0'," ")) { failure(s.as_ptr()); }
                0
            }
            Err(_) => 0,
        };
    }
    match std::panic::catch_unwind(|| addon_action(op,a,b)) {""")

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
# Horizon PE has a launcher; the upstream in-game store button is redundant.
# Removing its shared hit rectangle suppresses both drawing and touch activation.
mods = src/'game/mod_browser.rs'
s = mods.read_text()
start = s.index("    /// The title screen's \"Get mods\" button")
end = s.index("    /// A touch for the mods screen", start)
s = s[:start] + "    fn get_mods_button(&self, _batch: &HudBatch) -> Option<Area> { None }\n\n" + s[end:]
mods.write_text(s)
patch(src/'game/touch.rs', '        if !TOUCH_CONTROLS\n            || self.pad.mod_browser.is_some()',
      '        if !TOUCH_CONTROLS\n            || self.title.is_some()\n            || self.player.is_none()\n            || self.pad.mod_browser.is_some()')
# The iPhone's requested cap is runtime-only; do not overwrite options.txt.
# Horizon's own 60 FPS battery clamp still applies unless high refresh is
# explicitly requested in a focused world. AFK/menu throttles still apply.
patch(src/'game/options.rs', '        let limit = framerate_limit(self.settings.max_fps as i32, context);',
      '        let limit = framerate_limit(super::voxel::runtime_fps(self.settings.max_fps as i32), context);')
patch(src/'game/options.rs', '''        let limit = self
            .settings
            .horizon
            .battery_limit(limit, self.title.is_none(), self.focused);''', '''        let limit = if super::voxel::high_refresh() && context.has_level && context.focused {
            limit
        } else {
            self.settings.horizon.battery_limit(limit, context.has_level, context.focused)
        };''')
# Reload once per Play, including when returning from another game in this process.
shutil.copyfile(base/'scripts/bridge/pe_touch.rs',src/'game/pe_touch.rs')
patch(src/'game.rs', 'mod touch;', 'mod touch;\nmod pe_touch;')
patch(src/'game/voxel.rs', '    horizon_client_input::touch::voxel_delay(request.delay as u64);',
      """    let preferences = if benchmark {
        String::new()
    } else {
        std::fs::read_to_string("pe-touch.txt").unwrap_or_default()
    };
    super::pe_touch::configure(&preferences);
    horizon_client_input::touch::voxel_delay(request.delay as u64);""")
touch = src/'game/touch.rs'
patch(touch, 'join("touch-controls.txt")', 'join(super::pe_touch::layout_file())')
patch(touch, 'icons::icon(button)', 'super::pe_touch::glyph(button)')
for axis in (0, 1):
    patch(touch, f'f64::from(frame.look.{axis}) * LOOK_SPEED',
          f'super::pe_touch::speed(f64::from(frame.look.{axis}) * LOOK_SPEED)')

# Phone inventory gestures and the independent touch HUD setting.
touch = src/'game/touch.rs'
patch(touch, '    /// Once per loop iteration, before the pads are read:',
      (base/'scripts/bridge/pe_inventory_glue.rs').read_text() + '    /// Once per loop iteration, before the pads are read:')
patch(touch, '        self.pad.touch_mouse.translate(WindowEvent::Touch(touch))',
      '        if let Some(events) = self.pe_inventory_touch(&touch) { return events; }\n'
      '        self.pad.touch_mouse.translate(WindowEvent::Touch(touch))')
patch(touch, '        self.mods_poll();', '''        self.mods_poll();
        if !self.pe_inventory_open() { super::voxel::clear_inventory_touch(); }
        let (yaw,pitch) = super::voxel::take_gyro();
        if !self.pad_in_menu() && self.player.is_some() && self.focused
            && self.pending_save.is_none() && !self.screen_over_playing()
            && !self.pad.touch.editing() && (yaw != 0.0 || pitch != 0.0)
        {
            self.look_turn(yaw, pitch);
        }''')
patch(touch, '''        Some((
            self.pad.touch.layout(batch.width, batch.height, safe),
            batch.scale,
        ))''', '''        let mut layout = self.pad.touch.layout(batch.width, batch.height, safe);
        if !super::voxel::shows_touch_hud() && !self.pad.touch.editing() {
            for item in &mut layout.items {
                if item.control != Control::Hotbar { item.hidden = true; }
            }
        }
        Some((layout, batch.scale))''')
patch(touch, '        if !TOUCH_CONTROLS || !self.touch_playing() {',
      '        if !TOUCH_CONTROLS || !self.touch_playing() || !super::voxel::shows_touch_hud() {')
install_hud(src, patch)
install_live_hud(src, patch)
install_invites(src, patch)
game = src/'game.rs'
s = game.read_text()
s = once(s, 'mod startup_menu;', 'mod startup_menu;\npub mod voxel;')
s = once(s, '        self.draw_touch_close(&mut batch);',
            '        self.pe_draw_inventory_controls(&mut batch);\n        self.draw_touch_close(&mut batch);')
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
                                if voxel::FIRST_FRAME.with(|flag| flag.replace(false)) {
                                    let line = format!("Horizon PE world frame={} chunks={}\\n",
                                        self.world_frames, self.world.chunks.len());
                                    log::info!("{}", line.trim());
                                    let _ = std::fs::write("voxel-frame.txt", line);
                                }
                            }''')
# Both title paths share this action. Leave world Save and Quit unchanged.
quit_arm = 'Action::Quit => event_loop.exit(),'
host_quit = '''Action::Quit if cfg!(target_os = "ios") => voxel::request_return(),
            Action::Quit => event_loop.exit(),'''
s = once(s, quit_arm, host_quit)
menu = src/'game/startup_menu.rs'
patch(menu, quit_arm, host_quit)
for path in [menu, src/'game/options.rs']:
    patch(path,'Event::Language(code) => {','''Event::Language(code) => {
                    super::voxel::manual_language();''')
s = once(s, '''            thread_local! {
                static TOUCH: std::cell::RefCell<horizon_client_input::touch::TouchMouse> =
                    Default::default();
            }
            for event in TOUCH.with_borrow_mut''','''            for event in voxel::TOUCH.with_borrow_mut''')
# Only loading failures are sent back to Swift. Never stop UIApplicationMain on retry.
a, b = s.index('impl Loading {', s.index('struct Loading {')), s.index("struct BigStack<'a, A>")
part = s[a:b].replace('Step::Done => event_loop.exit(),', '''Step::Done if cfg!(target_os = "ios") => voxel::request_return(),
            Step::Done => event_loop.exit(),''')
part = part.replace('event_loop.exit();','if !cfg!(target_os = "ios") { event_loop.exit(); }')
part = once(part, 'let window_step = startup::step("window.create");', '''#[cfg(target_os = "ios")]
        let attributes = winit::platform::ios::WindowAttributesExtIOS::with_valid_orientations(
            attributes, voxel::orientations());
        let window_step = startup::step("window.create");''')
s = s[:a] + part + s[b:]
game.write_text(own_session(crates.parent,src,s,once))

lang = crates/'horizon-client/assets/horizon/lang'
ru = json.loads((lang/'ru_ru.json').read_text())
en = json.loads((lang/'en_us.json').read_text())
touch_labels = {
    'jump':'Прыжок', 'sneak':'Красться', 'attack':'Атака', 'use':'Действие',
    'inventory':'Инвентарь', 'pause':'Пауза', 'chat':'Чат', 'drop':'Выбросить',
    'perspective':'Вид', 'stick':'Джойстик', 'hotbar':'Панель быстрого доступа',
    'edit':'Настроить кнопки', 'escape':'Esc', 'debug':'Отладка (F3)',
    'edit.smaller':'Размер −', 'edit.bigger':'Размер +',
    'edit.fainter':'Непрозр. −', 'edit.stronger':'Непрозр. +',
    'edit.hide':'Скрыть', 'edit.show':'Показать', 'edit.reset':'Сброс', 'edit.done':'Готово',
    'edit.caption':'{name} · размер {size}%, непрозрачность {opacity}%',
    'edit.hidden':'{name} · скрыто',
    'edit.hint':'Перетащи кнопку или коснись для настройки. Без выбора меняются все кнопки.',
}
for suffix, translation in touch_labels.items():
    key = 'horizon.touch.' + suffix
    assert key in en, key
    ru[key] = translation
(lang/'ru_ru.json').write_text(json.dumps(ru,ensure_ascii=False,indent=2)+'\n')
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
            return Err("Horizon PE demo is single-player only".into());
        }""")
# Presets sourced from existing resources; only the local avatar can use this override.
patch(crates/'horizon-client-render/src/skins.rs',
      'fn read_offline_skin(path:', 'pub fn read_offline_skin(path:')
perspective = src/'game/perspective.rs'
patch(perspective, '        let Some(p) = self.player.as_ref() else {\n            self.player_model = None;',
      '''        let chosen_skin = if self.remote.is_none() && self.player.is_some() {
            super::voxel::selected_local_skin(self)
        } else { None };
        let Some(p) = self.player.as_ref() else {
            self.player_model = None;''')
patch(perspective, '        m.extra.ints[1] = bed;',
      '''        if let Some((texture,slim)) = chosen_skin {
            m.skin = Some(texture.into());
            m.slim = slim;
        }
        m.extra.ints[1] = bed;''')
remote = src/'game/remote.rs'
patch(remote,
      '''        if !resolved.iter().any(|(u, _)| *u == local)
            && let Some((rgba, is_slim)) = horizon_client::skins::offline_skin()
        {''',
      '''        if !resolved.iter().any(|(u, _)| *u == local) {
            if let Some((texture,is_slim)) = super::voxel::selected_local_skin(self) {
                if is_slim { slim.insert(local); }
                resolved.push((local,texture.into()));
            }
        }
        if !resolved.iter().any(|(u, _)| *u == local)
            && let Some((rgba, is_slim)) = horizon_client::skins::offline_skin()
        {''')
# Reuse the game's checked registry installer (including revocations and signatures)
# from the launcher instead of accepting arbitrary native executable mods.
patch(crates/'horizon-client-render/src/mod_registry.rs',
      'fn install(\n    index: &Index,', 'pub fn install(\n    index: &Index,')

# Launcher render scale sets winit's UIView content scale before either game window is created.
# Resized surfaces and touches then use that same physical pixel coordinate space.
patch(game, '''    if cfg!(target_os = "ios") {
        attributes
    } else {
        attributes.with_inner_size(winit::dpi::LogicalSize::new(size[0], size[1]))
    }''', '''    #[cfg(target_os = "ios")]
    {
        let _ = size;
        voxel::apply_render_scale(attributes)
    }
    #[cfg(not(target_os = "ios"))]
    {
        attributes.with_inner_size(winit::dpi::LogicalSize::new(size[0], size[1]))
    }''')

# This setting limits decoded sound samples retained for reuse, not playing
# sounds or total app RAM. Outside iOS the upstream cache policy is unchanged.
audio = crates/'horizon-client-render/src/audio.rs'
patch(audio, 'const CACHE_BYTES: usize = 64 << 20;', '''const CACHE_BYTES: usize = 64 << 20;

#[cfg(target_os = "ios")]
static IOS_CACHE_BYTES: std::sync::atomic::AtomicUsize =
    std::sync::atomic::AtomicUsize::new(CACHE_BYTES);

#[cfg(target_os = "ios")]
pub fn set_ios_cache_mib(mib: i32) {
    let mib = match mib { 16 | 32 | 64 => mib, _ => 32 };
    IOS_CACHE_BYTES.store((mib as usize) << 20, std::sync::atomic::Ordering::Relaxed);
}''')
patch(audio, '        self.bytes += Self::size(&samples);', '''        let budget = CACHE_BYTES;
        #[cfg(target_os = "ios")]
        let budget = IOS_CACHE_BYTES.load(std::sync::atomic::Ordering::Relaxed).min(budget);
        let sample_bytes = Self::size(&samples);
        // An oversized sample may still play from the decoder's caller, but
        // does not occupy this reusable cache. Keep the desktop policy intact.
        if cfg!(target_os = "ios") && sample_bytes > budget {
            return;
        }
        self.bytes += sample_bytes;''')
patch(audio, 'while self.bytes > CACHE_BYTES && self.entries.len() > 1 {',
      'while self.bytes > budget && self.entries.len() > 1 {')

# Resolve the launcher's optional atlas budget in the actual resource loader,
# before startup/reload workers build the textures. A zero override preserves
# Horizon's saved in-game budget (and zero here still means engine default).
patch(game, 'horizon_client::sprites::set_texture_budget(settings.horizon.texture_budget_mib);',
      'horizon_client::sprites::set_texture_budget(voxel::atlas_budget_mib(settings.horizon.texture_budget_mib));')
