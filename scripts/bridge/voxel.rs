//! One winit loop owns UIApplication for the whole process. SwiftUI owns
//! a temporary window. Its Play action queues a winit event, avoiding a
//! recursive UIKit call or a second UIApplicationMain on the main thread.
use super::*;
use std::cell::RefCell;
use winit::event_loop::EventLoopProxy;

struct UI {
    present: fn(),
    close: fn(),
    live_sensitivity: fn(f64),
    report: fn(&str),
    failure: fn(&str),
    benchmark: fn(&str),
}
static UI_HOOKS: std::sync::OnceLock<UI> = std::sync::OnceLock::new();
pub fn install(present: fn(), close: fn(), live_sensitivity: fn(f64), report: fn(&str), failure: fn(&str), benchmark: fn(&str)) {
    assert!(
        UI_HOOKS
            .set(UI {
                present,
                close,
                live_sensitivity,
                report,
                failure,
                benchmark,
            })
            .is_ok()
    );
}
pub(super) fn store_live_sensitivity(percent: f64) { if let Some(ui) = UI_HOOKS.get() { (ui.live_sensitivity)(percent); } }
fn ui() -> &'static UI {
    UI_HOOKS
        .get()
        .expect("Horizon PE callbacks installed before entry")
}
#[path = "phone_language.rs"]
mod phone_language;
#[path = "pe_input.rs"]
pub(super) mod pe_input;

thread_local! {
    static PHONE_INPUT: std::cell::Cell<(pe_input::Mode,bool)> =
        const { std::cell::Cell::new((pe_input::Mode::Classic,true)) };
    pub(super) static INVENTORY_TOUCH: RefCell<pe_input::InventoryTouch> = Default::default();
    static GYRO: std::cell::Cell<(f64,f64)> = const { std::cell::Cell::new((0.0,0.0)) };
    static PHONE: RefCell<(String, bool, i32)> = RefCell::new(("en-US".to_owned(), true, 60));
    static RETURN: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    pub(super) static FIRST_FRAME: std::cell::Cell<bool> = const { std::cell::Cell::new(true) };
    pub(super) static TOUCH: RefCell<horizon_client_input::touch::TouchMouse> = Default::default();
}

pub fn prepare(locale: String, landscape: bool, fps: i32) {
    PHONE.with_borrow_mut(|state| *state = (locale, landscape, fps.clamp(60, 120)));
}

#[cfg(target_os = "ios")]
thread_local! {
    static CONTENT_SCALE: std::cell::Cell<Option<f64>> = const { std::cell::Cell::new(None) };
}

/// UIKit scale keeps window bounds and input in points; winit converts
/// touch coordinates and renderer dimensions using the same view factor.
#[cfg(target_os = "ios")]
pub fn set_render_scale(percent: i32, native_scale: f64) {
    let percent = match percent { 50 | 65 | 75 | 100 => percent, _ => 75 };
    let scale = if native_scale.is_finite() && (1.0..=4.0).contains(&native_scale) {
        native_scale
    } else {
        1.0
    };
    CONTENT_SCALE.with(|value| value.set(Some(scale * f64::from(percent) / 100.0)));
}

#[cfg(target_os = "ios")]
pub(super) fn apply_render_scale(attributes: winit::window::WindowAttributes) -> winit::window::WindowAttributes {
    use winit::platform::ios::WindowAttributesExtIOS;
    match CONTENT_SCALE.with(|value| value.get()) {
        Some(scale) => attributes.with_scale_factor(scale),
        None => attributes,
    }
}

/// Resources are built by a worker rather than the UIKit thread.
#[cfg(target_os = "ios")]
static ATLAS_BUDGET_OVERRIDE: std::sync::atomic::AtomicU32 =
    std::sync::atomic::AtomicU32::new(0);

#[cfg(target_os = "ios")]
pub fn set_atlas_budget_override(mib: i32) {
    let mib = match mib { 64 | 128 | 256 => mib as u32, _ => 0 };
    ATLAS_BUDGET_OVERRIDE.store(mib, std::sync::atomic::Ordering::Release);
}

pub(super) fn atlas_budget_mib(game_setting: u32) -> u32 {
    #[cfg(target_os = "ios")]
    {
        let value = ATLAS_BUDGET_OVERRIDE.load(std::sync::atomic::Ordering::Acquire);
        if value != 0 { return value; }
    }
    game_setting
}

pub(super) fn runtime_fps(game_option: i32) -> i32 {
    if cfg!(target_os = "ios") { PHONE.with_borrow(|(_, _, fps)| *fps) }
    else { game_option }
}

pub(super) fn high_refresh() -> bool {
    cfg!(target_os = "ios") && PHONE.with_borrow(|(_, _, fps)| *fps > 60)
}

pub fn display_tick() {
    WAKE.with_borrow(|queue| {
        if let Some(proxy) = queue { let _ = proxy.send_event(()); }
    });
}

#[cfg(target_os = "ios")]
pub(super) fn orientations() -> winit::platform::ios::ValidOrientations {
    use winit::platform::ios::ValidOrientations;
    PHONE.with_borrow(|(_,wide,_)| if *wide {
        ValidOrientations::Landscape
    } else {
        ValidOrientations::LandscapeAndPortrait
    })
}

pub fn input_preferences(mode: i32, hud: bool) {
    PHONE_INPUT.with(|state| state.set((pe_input::Mode::from_code(mode),hud)));
    clear_inventory_touch();
    let _ = take_gyro();
}

pub(super) fn inventory_mode() -> pe_input::Mode {
    if cfg!(target_os = "ios") { PHONE_INPUT.with(|state| state.get().0) }
    else { pe_input::Mode::Classic }
}

pub(super) fn shows_touch_hud() -> bool {
    !cfg!(target_os = "ios") || PHONE_INPUT.with(|state| state.get().1)
}

pub(super) fn clear_inventory_touch() { INVENTORY_TOUCH.with_borrow_mut(|state| state.clear()); }

pub fn gyro_sample(x: f64, y: f64) {
    let (x,y) = pe_input::gyro_delta(x,y);
    GYRO.with(|g| {
        let before = g.get();
        g.set(((before.0+x).clamp(-8.0,8.0),(before.1+y).clamp(-8.0,8.0)));
    });
}

pub(super) fn take_gyro() -> (f64,f64) { GYRO.with(|g| g.replace((0.0,0.0))) }

pub(super) fn request_return() {
    RETURN.with(|flag| flag.set(true));
}

const LANGUAGE_MARKER: &str = ".horizon-pe-language";
pub(super) fn manual_language() {
    if cfg!(target_os = "ios") {
        let _ = std::fs::write(Game::options_path().with_file_name(LANGUAGE_MARKER), "manual");
    }
}
fn apply_language(root: &std::path::PathBuf, settings: &mut Settings) {
    let path = Game::options_path();
    let marker = path.with_file_name(LANGUAGE_MARKER);
    let previous = std::fs::read_to_string(&marker).unwrap_or_default();
    let raw = std::fs::read_to_string(path).unwrap_or_default();
    let saved = raw.lines().filter_map(|line| line.strip_prefix("lang:")).last().unwrap_or("").trim();
    let codes: Vec<_> = horizon_client::lang::available(&[root]).into_iter().map(|l| l.code).collect();
    let selected = PHONE.with_borrow(|(tag,_,_)| phone_language::choose(tag,&codes,saved,&previous));
    if saved.is_empty() || previous.strip_prefix("auto:") == Some(saved) {
        let _ = std::fs::write(marker, format!("auto:{selected}"));
    }
    settings.language = selected;
}

struct Launch {
    name: String,
    mode: i32,
    delay: i32,
}
thread_local! {
    static WAKE: RefCell<Option<EventLoopProxy<()>>> = const { RefCell::new(None) };
    static REQUEST: RefCell<Option<Launch>> = const { RefCell::new(None) };
}
pub fn play(name: String, mode: i32, delay: i32) -> bool {
    if !(0..=3).contains(&mode) || !(delay == 0 || (150..=1200).contains(&delay)) {
        return false;
    }
    REQUEST.with_borrow_mut(|req| {
        if req.is_some() {
            return false;
        }
        *req = Some(Launch { name, mode, delay });
        let sent = WAKE.with_borrow(|p| p.as_ref().is_some_and(|p| p.send_event(()).is_ok()));
        if !sent {
            *req = None;
        }
        sent
    })
}
struct Host {
    shown: bool,
    game: Option<App>,
    splash: bool,
    last_log: Instant,
}
pub(super) fn run() -> Result<()> {
    let events = EventLoop::new()?;
    WAKE.with_borrow_mut(|p| *p = Some(events.create_proxy()));
    let mut host = Host {
        shown: false,
        game: None,
        splash: false,
        last_log: Instant::now(),
    };
    events.run_app(&mut BigStack(&mut host))?;
    Ok(())
}
// Disk names are fixed by the app, never by imported JSON paths.
const LOCAL_SKIN_TEXTURE: &str = "horizon/offline_skin";
thread_local! {
    static LOCAL_SKIN: RefCell<Option<(Vec<u8>, bool)>> = const { RefCell::new(None) };
}
fn load_local_skin(root:&std::path::Path) {
    let pick = std::fs::read("horizon-pe-skin.json").ok()
        .filter(|b| b.len() < 4096)
        .and_then(|b| serde_json::from_slice::<serde_json::Value>(&b).ok())
        .unwrap_or_default();
    let name = pick["preset"].as_str().unwrap_or("steve");
    let slim = pick["slim"].as_bool().unwrap_or(false);
    let model = if slim { "slim" } else { "classic" };
    let allowed = ["steve","alex","ari","efe","kai","makena","noor","sunny","zuri"];
    let file = if name == "custom" {
        std::path::PathBuf::from("horizon-pe-user-skin.png")
    } else {
        let safe = if allowed.contains(&name) { name } else { "steve" };
        let folder = if slim { "slim" } else { "wide" };
        root.join(format!("assets/minecraft/textures/entity/player/{folder}/{safe}.png"))
    };
    let result = std::fs::metadata(&file).ok().filter(|m| m.is_file() && m.len() <= 1_048_576)
        .and_then(|_| horizon_client::skins::read_offline_skin(&file,model).ok());
    LOCAL_SKIN.with_borrow_mut(|current| *current = result);
}
pub(super) fn selected_local_skin(game:&mut Game<'_>) -> Option<(&'static str,bool)> {
    if !cfg!(target_os = "ios") { return None; }
    let registered = game.gui.atlas.sprites.contains_key(LOCAL_SKIN_TEXTURE);
    let (bytes,slim) = LOCAL_SKIN.with_borrow(|slot| {
        slot.as_ref().map(|(rgba,slim)| ((!registered).then(|| rgba.clone()),*slim))
    })?;
    if let Some(bytes) = bytes { game.store_skin(LOCAL_SKIN_TEXTURE.into(),bytes); }
    game.gui.atlas.sprites.contains_key(LOCAL_SKIN_TEXTURE).then_some((LOCAL_SKIN_TEXTURE,slim))
}

#[cfg(feature = "pe-orbital-preview")]
pub(super) fn verified_orbital_packages(root: &std::path::Path) -> bool {
    use sha2::{Digest, Sha256};
    use std::io::Read;
    fn sha_file(path: &std::path::Path, expected: Option<&str>) -> bool {
        let Some(expected) = expected.filter(|h| h.len() == 64) else { return false };
        let Ok(meta) = path.symlink_metadata() else { return false };
        if !meta.file_type().is_file() || meta.len() == 0 || meta.len() > 225 * 1024 * 1024 { return false; }
        let Ok(mut file) = std::fs::File::open(path) else { return false };
        let mut digest = Sha256::new();
        let mut buf = [0; 64 * 1024];
        loop {
            match file.read(&mut buf) {
                Ok(0) => break,
                Ok(n) => digest.update(&buf[..n]),
                Err(_) => return false,
            }
        }
        format!("{:x}", digest.finalize()) == expected
    }
    let private = root.join(".orbital-pe");
    let mods = root.join("horizon-mods");
    if [&private, &mods].into_iter().any(|d| !d.symlink_metadata().is_ok_and(|m| m.is_dir())) { return false; }
    let marker = private.join("ready-0.5.20");
    if !marker.symlink_metadata().is_ok_and(|m| m.file_type().is_file() && m.len() == 7) { return false; }
    std::fs::read(marker).is_ok_and(|m| m == b"0.5.20\n")
        && sha_file(&private.join("orbital.hmod"), option_env!("HORIZON_ORBITAL_RUNTIME_PACKAGE_SHA256"))
        && sha_file(&mods.join("orbital.hmod"), option_env!("HORIZON_ORBITAL_CONTENT_PACKAGE_SHA256"))
}

fn load(request: Launch) -> Result<App> {
    let started = Instant::now();
    let mut personal = std::path::Path::new("java-resources-26.3");
    if !personal.exists() && std::path::Path::new(".java-resources-26.3-old").exists() {
        personal = std::path::Path::new(".java-resources-26.3-old");
    }
    let has_personal = personal.join("horizon-resources.json").is_file();
    if request.mode >= 2 && !has_personal {
        return Err("Сначала загрузи ресурсы игры.".into());
    }
    let mut args = vec![
        "--resources".to_owned(),
        if has_personal { personal.to_string_lossy().into_owned() } else { "lab-resources-v2".to_owned() },
        "--name".to_owned(),
        request.name,
    ];
    if !has_personal { args.push("--test-terrain".to_owned()); }
    if request.mode < 2 {
        let world = if std::path::Path::new("saves/VOXEL Lab/level.dat").is_file() {
            "VOXEL Lab"
        } else {
            "Horizon PE"
        };
        args.extend(["--world".to_owned(), world.to_owned()]);
        if request.mode == 1 {
            args.push("--creative".to_owned());
        }
    }
    let benchmark = request.mode == 3;
    if benchmark {
        args.extend(["--benchmark", "forest", "--world", "horizon-benchmark", "--seed", "1234", "--creative"].into_iter().map(str::to_owned));
    }
    let mut options = Options::parse(args.into_iter())?.ok_or("Missing launch options")?;
    if benchmark {
        options.resources = std::path::absolute(&options.resources)?;
    }
    let root = options.resources.clone();
    if let Some(error) = missing_resources(&root) {
        return Err(error.into());
    }
    let json: serde_json::Value =
        serde_json::from_slice(&std::fs::read(root.join("horizon-resources.json"))?)?;
    if json["schema"].as_i64() != Some(7) || json["minecraft"].as_str() != Some("26.3")
        || (request.mode >= 2 && (json["data_version"].as_i64() != Some(5023) || !json["voxel_fixture"].is_null()))
    {
        return Err("Нужны ресурсы Horizon 26.3, схема 7".into());
    }
    load_local_skin(&root);
    horizon_client_input::touch::voxel_delay(request.delay as u64);
    log::info!("Horizon PE: Play accepted, opening {:?}", options.world);
    mods::register_components(&root)?;
    static MODELS: std::sync::Once = std::sync::Once::new();
    MODELS.call_once(mods::register_standalone_models);
    let mut settings = Settings::load(&Game::options_path());
    if benchmark {
        enter_benchmark()?;
        settings.resource_packs.clear();
        settings.mods.enabled.clear();
        options.no_pause = true;
    }
    apply_language(&root, &mut settings);
    unclean_start_recovery(&mut settings);
    settings.file.set(
        "startedCleanly",
        horizon_client::options_file::V::Bool(false),
    );
    // Horizon PE already has its own first-run screen. Enter the engine title
    // directly; its Options menu still exposes the accessibility controls.
    if request.mode >= 2 {
        settings.file.set("onboardAccessibility", horizon_client::options_file::V::Bool(false));
    }
    settings.save(&Game::options_path());
    narrator::start(&settings);
    Behaviours::set_cache_dir(std::env::current_dir()?.join(".horizon-cache"));
    let pack_error = match packs::startup_root(&root,&settings.resource_packs,&[]) {
        Ok(selected) => { options.resources=selected; None }
        Err(error) => { log::warn!("Horizon PE: {error}"); Some(error.to_string()) }
    };
    #[cfg(feature = "pe-orbital-preview")]
    if settings.mods.enabled.contains("orbital") {
        if verified_orbital_packages(&Game::game_dir()) {
            options.resources = mods::content_root(&options.resources, &settings.mods.enabled, &options.dev_mods);
        } else {
            settings.mods.enabled.remove("orbital");
            log::warn!("Horizon PE: Orbital package verification failed; not starting it");
        }
    }
    make_loading(options, settings, root, pack_error, started)
}
struct BenchmarkSession {
    previous: std::path::PathBuf,
    temporary: std::path::PathBuf,
    deadline: Instant,
    route: Option<BenchmarkRoute>,
    report: Option<String>,
}
thread_local! {
    static BENCHMARK: RefCell<Option<BenchmarkSession>> = const { RefCell::new(None) };
    static BENCH_INTERRUPTED: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}
pub(super) fn benchmark_running() -> bool { BENCHMARK.with_borrow(Option::is_some) }

fn enter_benchmark() -> Result<()> {
    use std::{fs, time::{SystemTime, UNIX_EPOCH}};
    let previous = std::env::current_dir()?;
    // iOS Documents and Library are siblings. Never put a workload in saves/.
    let caches = previous.parent().ok_or("Нет папки кэша iOS")?.join("Library/Caches");
    fs::create_dir_all(&caches)?;
    let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos();
    let temporary = caches.join(format!("horizon-pe-benchmark-{}-{now}", std::process::id()));
    fs::create_dir(&temporary)?;
    if let Err(error) = std::env::set_current_dir(&temporary) {
        let _ = fs::remove_dir(&temporary);
        return Err(error.into());
    }
    BENCH_INTERRUPTED.with(|flag| flag.set(false));
    BENCHMARK.with_borrow_mut(|slot| {
        *slot = Some(BenchmarkSession { previous, temporary, deadline: Instant::now() + Duration::from_secs(90), route: None, report: None });
    });
    Ok(())
}


const BENCHMARK_WARMUP: Duration = Duration::from_secs(3);
const BENCHMARK_DURATION: Duration = Duration::from_secs(12);

struct BenchmarkRoute {
    began: Instant,
    origin: Vec3,
    last_frame: Option<Instant>,
    last_update: Option<Instant>,
    frame_ms: Vec<f32>,
}
impl BenchmarkRoute {
    fn new(now: Instant, spawn: Vec3) -> Self {
        Self {
            began: now,
            origin: Vec3::new(spawn.x, spawn.y + 35.0, spawn.z),
            last_frame: None,
            last_update: None,
            frame_ms: Vec::with_capacity(1500),
        }
    }

    fn elapsed(&self, now: Instant) -> Duration {
        now.saturating_duration_since(self.began).saturating_sub(BENCHMARK_WARMUP)
    }
}

/// Run immediately before rendering and after input/simulation. Never wait for
/// the entire streaming radius; the moving camera drives streaming naturally.
pub(super) fn benchmark_motion(game: &mut Game<'_>) {
    if !benchmark_running() || game.title.is_some() || game.screen != Screen::Playing
        || game.world_frames == 0 || game.world.chunks.len() == 0 { return; }
    let Some(player) = game.player.as_mut() else { return; };
    let now = Instant::now();
    BENCHMARK.with_borrow_mut(|slot| {
        let Some(session) = slot.as_mut() else { return; };
        let route = session.route.get_or_insert_with(|| BenchmarkRoute::new(now, player.position));
        // A 144-block flight along +Z from the fixed-seed spawn; warm up in
        // place to orient the camera and draw the first chunks before timing.
        let t = (route.elapsed(now).as_secs_f64() / BENCHMARK_DURATION.as_secs_f64()).clamp(0.0, 1.0);
        let at = Vec3::new(route.origin.x, route.origin.y, route.origin.z + 144.0 * t);
        game.yaw = 0.0;
        game.pitch = 28.0;
        player.position = at;
        player.velocity = Vec3::new(0.0, 0.0, 0.0);
        player.fall_distance = 0.0;
        player.flying = true;
        game.previous_position = at;
    });
}

/// Feed actual elapsed time between rendered gameplay frames only.
pub(super) fn benchmark_rendered(game: &Game<'_>) {
    if !benchmark_running() || game.title.is_some() || game.screen != Screen::Playing || game.player.is_none() {
        return;
    }
    let now = Instant::now();
    let update = BENCHMARK.with_borrow_mut(|slot| {
        let session = slot.as_mut()?;
        if session.report.is_some() { return None; }
        let route = session.route.as_mut()?;
        let warm = now.duration_since(route.began) < BENCHMARK_WARMUP;
        if !warm && let Some(previous) = route.last_frame.replace(now) {
            let frame = now.duration_since(previous).as_secs_f32() * 1000.0;
            if frame > 0.0 { route.frame_ms.push(frame); }
        }
        let render_distance = game.streaming.radius;
        let simulation_distance = game.settings.simulation_distance;
        let render_scale = game.settings.horizon.resolution_scale;
        if route.elapsed(now) >= BENCHMARK_DURATION {
            let frame = horizon_bench::Frames::of("spawn-flight", 0, &route.frame_ms, &[], &[]);
            session.report = Some(serde_json::json!({
                "frames": frame.into_iter().collect::<Vec<_>>(),
                "render_distance": render_distance,
                "simulation_distance": simulation_distance,
                "render_scale": render_scale,
            }).to_string());
            return None;
        }
        if route.last_update.is_some_and(|last| now.duration_since(last) < Duration::from_millis(250)) {
            return None;
        }
        route.last_update = Some(now);
        let (fps, worst_ms) = live_frame_stats(&route.frame_ms);
        let latest_ms = route.frame_ms.last().copied();
        Some(serde_json::json!({
            "stage": if warm { "warmup" } else { "flight" },
            "elapsed": if warm { now.duration_since(route.began).as_secs_f64() } else { route.elapsed(now).as_secs_f64() },
            "duration": if warm { BENCHMARK_WARMUP.as_secs_f64() } else { BENCHMARK_DURATION.as_secs_f64() },
            "fps": fps,
            "latest_ms": latest_ms,
            "worst_ms": worst_ms,
            "chunks_in_memory": game.world.chunks.len(),
        }).to_string())
    });
    if let Some(payload) = update { (ui().benchmark)(&payload); }
}

/// Rolling FPS over the latest ~1 second of real intervals; the inclusive
/// oldest interval prevents a long frame from quietly disappearing.
fn live_frame_stats(samples: &[f32]) -> (Option<f64>, Option<f32>) {
    let mut total = 0.0;
    let mut count = 0;
    let worst = samples.iter().copied().filter(|n| n.is_finite() && *n > 0.0)
        .max_by(f32::total_cmp);
    for &ms in samples.iter().rev().filter(|n| n.is_finite() && **n > 0.0) {
        total += f64::from(ms);
        count += 1;
        if total >= 1000.0 { break; }
    }
    ((count != 0).then(|| f64::from(count) * 1000.0 / total), worst)
}

#[cfg(test)]
mod benchmark_tests {
    use super::*;
    #[test]
    fn mobile_live_frames_are_rolling_and_keep_stalls() {
        assert_eq!(live_frame_stats(&[f32::NAN, 0.0, -1.0]), (None, None));
        let mut frames = vec![45.0; 30];
        frames.extend([20.0; 50]);
        assert_eq!(live_frame_stats(&frames), (Some(50.0), Some(45.0)));
        frames.push(1250.0);
        assert_eq!(live_frame_stats(&frames), (Some(0.8), Some(1250.0)));
    }

    #[test]
    fn mobile_benchmark_excludes_warmup_time() {
        let now = Instant::now();
        let route = BenchmarkRoute::new(now, Vec3::new(0.0, 0.0, 0.0));
        assert_eq!(route.elapsed(now + Duration::from_secs(2)), Duration::ZERO);
        assert_eq!(route.elapsed(now + Duration::from_secs(15)), BENCHMARK_DURATION);
    }
}

pub fn cancel_benchmark() {
    if benchmark_running() {
        BENCH_INTERRUPTED.with(|flag| flag.set(true));
        display_tick();
    }
}

fn benchmark_result() -> Option<Result<String>> {
    if BENCH_INTERRUPTED.with(|flag| flag.get()) {
        return Some(Err("Бенчмарк остановлен.".into()));
    }
    BENCHMARK.with_borrow_mut(|slot| {
        let session = slot.as_mut()?;
        if let Some(report) = session.report.take() { return Some(Ok(report)); }
        if Instant::now() >= session.deadline {
            return Some(Err("Не удалось загрузить тестовый мир или закончить полёт.".into()));
        }
        None
    })
}

fn leave_benchmark() -> Result<()> {
    BENCH_INTERRUPTED.with(|flag| flag.set(false));
    let Some(session) = BENCHMARK.with_borrow_mut(Option::take) else { return Ok(()); };
    if let Err(error) = std::env::set_current_dir(&session.previous) {
        // Retain isolation and block subsequent launches; never start the normal game here.
        BENCHMARK.with_borrow_mut(|slot| *slot = Some(session));
        return Err(error.into());
    }
    let _ = std::fs::remove_dir_all(&session.temporary);
    Ok(())
}

impl Host {
    fn persist_graphics(&mut self) {
        match &mut self.game {
            Some(App::Ready(owned)) => owned.game(|split| {
                split.host.settings.save(&Game::options_path());
            }),
            Some(App::Loading(state)) => state.settings.save(&Game::options_path()),
            None => {}
        }
    }
    fn leave(&mut self, el: &ActiveEventLoop, error: Option<String>) {
        super::friends::reset_party();
        if let Some(mut app) = self.game.take() {
            if let App::Ready(owned) = &mut app {
                owned.game(|split| {
                    split.host.release_keyboard_mouse();
                    split.host.settings.save(&Game::options_path());
                });
            }
            app.exiting(el);
            let release = |window: &mut Option<Arc<Window>>, renderer: &mut Option<Renderer>| {
                if let Some(mut r) = renderer.take() { r.release_surface(); }
                if let Some(w) = window.take() { w.set_visible(false); }
            };
            match &mut app {
                App::Loading(state) => release(&mut state.window, &mut state.renderer),
                App::Ready(owned) => owned.game(|split| {
                    release(&mut split.host.window, &mut split.host.renderer);
                    if let Some(tail) = split.host.rest_loader.take() {
                        // Never let an old worker write caches into a replacement pack.
                        if let Err(e) = tail.finish() { log::warn!("Horizon PE: {e}"); }
                    }
                }),
            }
            // Drop this session's input, audio and GPU objects before re-presenting.
            drop(app);
        }
        let cleanup = leave_benchmark();
        narrator::stop();
        TOUCH.with_borrow_mut(|t| *t = Default::default());
        clear_inventory_touch();
        let _ = take_gyro();
        RETURN.with(|flag| flag.set(false));
        self.splash = false;
        el.set_control_flow(ControlFlow::Wait);
        if cleanup.is_err() { (ui().failure)("Не удалось вернуть папку игры. Перезапусти приложение."); }
        else if let Some(reason) = error { (ui().failure)(&reason); }
        else { (ui().present)(); }
    }
}

impl ApplicationHandler for Host {
    fn resumed(&mut self, el: &ActiveEventLoop) {
        if let Some(app) = &mut self.game {
            app.resumed(el);
        } else if !self.shown {
            self.shown = true;
            (ui().present)();
        }
    }
    fn user_event(&mut self, el: &ActiveEventLoop, _: ()) {
        let Some(request) = REQUEST.with_borrow_mut(Option::take) else {
            if let Some(App::Ready(owned)) = &mut self.game {
                owned.game(|split| {
                    if let Some(window) = &split.host.window { window.request_redraw(); }
                });
            }
            return;
        };
        if self.game.is_some() { return; }
        if benchmark_running() {
            (ui().failure)("Перезапусти приложение перед запуском игры.");
            return;
        }
        FIRST_FRAME.with(|flag| flag.set(true));
        match load(request) {
            Ok(mut app) => {
                self.splash = true;
                app.resumed(el);
                self.game = Some(app);
                // Keep the proxy for the next Play. The event loop is process-wide.
            }
            Err(err) => self.leave(el, Some(err.to_string())),
        }
    }
    fn window_event(&mut self, el: &ActiveEventLoop, id: WindowId, event: WindowEvent) {
        if (self.splash || benchmark_running()) && matches!(event, WindowEvent::Touch(_)) { return; }
        if benchmark_running() && matches!(event,
            WindowEvent::KeyboardInput { .. } | WindowEvent::MouseInput { .. } |
            WindowEvent::MouseWheel { .. }
        ) { return; }
        if let Some(app) = &mut self.game { app.window_event(el,id,event); }
    }
    fn device_event(&mut self, el: &ActiveEventLoop, id: DeviceId, event: DeviceEvent) {
        if let Some(app) = &mut self.game { app.device_event(el,id,event); }
    }
    fn about_to_wait(&mut self, el: &ActiveEventLoop) {
        if let Some(result) = benchmark_result() {
            match result {
                Ok(payload) => { self.leave(el,None); (ui().benchmark)(&payload); }
                Err(error) => self.leave(el,Some(error.to_string())),
            }
            return;
        }
        if RETURN.with(|flag| flag.get()) {
            self.leave(el,None);
            return;
        }
        if let Some(app) = &mut self.game {
            app.about_to_wait(el);
            if !benchmark_running() && let App::Ready(owned) = app {
                owned.game(|split| split.host.pe_party_tick());
            }
            if let App::Loading(state) = app {
                if let Some(error) = &state.error {
                    let msg = error.to_string();
                    self.leave(el,Some(msg));
                    return;
                }
                if self.splash && self.last_log.elapsed() >= Duration::from_millis(150) {
                    self.last_log = Instant::now();
                    let lines = horizon_client::logging::recent_lines();
                    if !lines.is_empty() {
                        (ui().report)(&lines[lines.len().saturating_sub(5)..].join("\n"));
                    }
                }
            } else if self.splash {
                self.splash = false;
                (ui().close)();
            }
        }
    }
    fn suspended(&mut self, _el: &ActiveEventLoop) {
        if benchmark_running() { BENCH_INTERRUPTED.with(|flag| flag.set(true)); }
        self.persist_graphics();
    }
    fn exiting(&mut self, el: &ActiveEventLoop) {
        self.persist_graphics();
        if let Some(app) = &mut self.game { app.exiting(el); }
    }
}
