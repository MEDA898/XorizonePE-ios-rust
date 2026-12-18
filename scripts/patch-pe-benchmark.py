#!/usr/bin/env python3
"""Wire the pinned engine's measured forest flight to the iOS host.

Usage: python3 scripts/patch-pe-benchmark.py ENGINE_CHECKOUT
"""
from pathlib import Path
import sys


def replace(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"Unexpected benchmark source around {old!r}")
    return text.replace(old, new)


src = Path(sys.argv[1]) / "crates/horizon-client/src"
driver = src / "benchmark.rs"
game = src / "game.rs"
d = driver.read_text()
g = game.read_text()
d = replace(d, "const LOAD_LIMIT: Duration = Duration::from_secs(600);", """const LOAD_LIMIT: Duration = Duration::from_secs(if cfg!(target_os = "ios") { 75 } else { 600 });""")
d = replace(d, """            match run(&control, setup) {
                Ok(path) => println!("Horizon: benchmark report {}", path.display()),
                Err(e) => eprintln!("Horizon: benchmark failed: {e}"),
            }
            let _ = control.call("quit");""", """            let result_dir = setup.game_dir.clone();
            let result = run(&control, setup);
            if cfg!(target_os = "ios") {
                // In-process host owns shutdown; never exit UIApplication. The
                // directory belongs only to this run (never the usual saves).
                let payload = match result.and_then(|path| std::fs::read(path).map_err(|e| e.to_string())) {
                    Ok(payload) => payload,
                    Err(error) => {
                        eprintln!("Horizon: mobile benchmark failed: {error}");
                        serde_json::json!({"frames": []}).to_string().into_bytes()
                    }
                };
                let draft = result_dir.join(".horizon-pe-benchmark-draft");
                if std::fs::write(&draft, payload).is_ok() {
                    let _ = std::fs::rename(draft, result_dir.join(".horizon-pe-benchmark-result"));
                }
            } else {
                match result {
                    Ok(path) => println!("Horizon: benchmark report {}", path.display()),
                    Err(e) => eprintln!("Horizon: benchmark failed: {e}"),
                }
                let _ = control.call("quit");
            }""")
d = replace(d, """    crate::telemetry::keep_benchmark(&crate::logging::game_home(), &report);""", """    if !cfg!(target_os = "ios") {
        crate::telemetry::keep_benchmark(&crate::logging::game_home(), &report);
    }""")
g = replace(g, """    if game.options.benchmark.is_some() {
        // The same conditions on every machine""", """    if game.options.benchmark.is_some() && !cfg!(target_os = "ios") {
        // The same conditions on every machine""")
g = replace(g, """                vsync: false,
                fps_cap: None,
                offscreen: game.options.offscreen,""", """                vsync: cfg!(target_os = "ios") && game.settings.vsync,
                fps_cap: cfg!(target_os = "ios").then(|| voxel::runtime_fps(game.settings.max_fps as i32) as u32),
                offscreen: game.options.offscreen,""")
g = replace(g, """        None if handoff => {}""", """        None if handoff && game.options.benchmark.is_none() => {}""")
# Write only after both source files validated.
driver.write_text(d)
game.write_text(g)
