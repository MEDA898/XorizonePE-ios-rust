//! One winit loop owns UIApplication for the whole process. SwiftUI owns
//! a temporary window. Its Play action queues a winit event, avoiding a
//! recursive UIKit call or a second UIApplicationMain on the main thread.
use super::*;
use std::cell::RefCell;
use winit::event_loop::EventLoopProxy;

struct UI {
    present: fn(),
    close: fn(),
    failure: fn(&str),
}
static UI_HOOKS: std::sync::OnceLock<UI> = std::sync::OnceLock::new();
pub fn install(present: fn(), close: fn(), failure: fn(&str)) {
    assert!(
        UI_HOOKS
            .set(UI {
                present,
                close,
                failure
            })
            .is_ok()
    );
}
fn ui() -> &'static UI {
    UI_HOOKS
        .get()
        .expect("VOXEL callbacks installed before entry")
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
    if !(0..=2).contains(&mode) || !(delay == 0 || (150..=1200).contains(&delay)) {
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
}
pub(super) fn run() -> Result<()> {
    let events = EventLoop::new()?;
    WAKE.with_borrow_mut(|p| *p = Some(events.create_proxy()));
    let mut host = Host {
        shown: false,
        game: None,
    };
    events.run_app(&mut BigStack(&mut host))?;
    Ok(())
}
fn load(request: Launch) -> Result<App> {
    let started = Instant::now();
    let mut personal = std::path::Path::new("java-resources-26.3");
    if !personal.exists() && std::path::Path::new(".java-resources-26.3-old").exists() {
        personal = std::path::Path::new(".java-resources-26.3-old");
    }
    let has_personal = personal.join("horizon-resources.json").is_file();
    let mut args = vec![
        "--resources".to_owned(),
        if has_personal { personal.to_string_lossy().into_owned() } else { "lab-resources-v2".to_owned() },
        "--name".to_owned(),
        request.name,
    ];
    if !has_personal { args.push("--test-terrain".to_owned()); }
    if request.mode != 2 {
        args.extend(["--world".to_owned(), "VOXEL Lab".to_owned()]);
        if request.mode == 1 {
            args.push("--creative".to_owned());
        }
    }
    let options = Options::parse(args.into_iter())?.ok_or("Missing launch options")?;
    let root = options.resources.clone();
    if let Some(error) = missing_resources(&root) {
        return Err(error.into());
    }
    let json: serde_json::Value =
        serde_json::from_slice(&std::fs::read(root.join("horizon-resources.json"))?)?;
    if json["schema"].as_i64() != Some(7) || json["minecraft"].as_str() != Some("26.3") {
        return Err("Нужны ресурсы Horizon 26.3, схема 7".into());
    }
    horizon_client_input::touch::voxel_delay(request.delay as u64);
    log::info!("VOXEL: Play accepted, opening {:?}", options.world);
    mods::register_components(&root)?;
    mods::register_standalone_models();
    let mut settings = Settings::load(&Game::options_path());
    unclean_start_recovery(&mut settings);
    settings.file.set(
        "startedCleanly",
        horizon_client::options_file::V::Bool(false),
    );
    // VOXEL already has its own first-run screen. Enter the engine title
    // directly; its Options menu still exposes the accessibility controls.
    if request.mode == 2 {
        settings.file.set("onboardAccessibility", horizon_client::options_file::V::Bool(false));
    }
    settings.save(&Game::options_path());
    narrator::start(&settings);
    Behaviours::set_cache_dir(std::env::current_dir()?.join(".horizon-cache"));
    make_loading(options, settings, root, None, started)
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
        if self.game.is_some() {
            return;
        }
        let Some(request) = REQUEST.with_borrow_mut(Option::take) else {
            return;
        };
        match load(request) {
            Ok(mut app) => {
                app.resumed(el);
                if let App::Loading(state) = &app {
                    if let Some(err) = &state.error {
                        (ui().failure)(&err.to_string());
                        return;
                    }
                }
                self.game = Some(app);
                WAKE.with_borrow_mut(|p| *p = None);
                (ui().close)();
            }
            Err(err) => {
                log::error!("VOXEL: {err}");
                (ui().failure)(&err.to_string());
            }
        }
    }
    fn window_event(&mut self, el: &ActiveEventLoop, id: WindowId, event: WindowEvent) {
        if let Some(app) = &mut self.game {
            app.window_event(el, id, event);
        }
    }
    fn device_event(&mut self, el: &ActiveEventLoop, id: DeviceId, event: DeviceEvent) {
        if let Some(app) = &mut self.game {
            app.device_event(el, id, event);
        }
    }
    fn about_to_wait(&mut self, el: &ActiveEventLoop) {
        if let Some(app) = &mut self.game {
            app.about_to_wait(el);
            if let App::Loading(state) = app {
                if let Some(error) = &state.error {
                    let msg = error.to_string();
                    log::error!("VOXEL: {msg}");
                    self.game = None;
                    (ui().present)();
                    (ui().failure)(&msg);
                }
            }
        }
    }
    fn exiting(&mut self, el: &ActiveEventLoop) {
        if let Some(app) = &mut self.game {
            app.exiting(el);
        }
    }
}
