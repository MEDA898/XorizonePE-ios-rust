#!/usr/bin/env python3
"""Wire the deterministic mobile flight into the pinned engine's render loop."""
from pathlib import Path
import sys


def replace(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"Unexpected benchmark source around {old!r}")
    return text.replace(old, new)


src = Path(sys.argv[1]) / "crates/horizon-client/src"
game = src / "game.rs"
touch = src / "game/touch.rs"
g = game.read_text()
t = touch.read_text()
g = replace(
    g,
    '''    if game.options.benchmark.is_some() {
        // The same conditions''',
    '''    if cfg!(target_os = "ios") && game.options.benchmark.is_some() {
        game.ui.hide_gui = true;
        game.options.no_pause = true;
    }
    if game.options.benchmark.is_some() && !cfg!(target_os = "ios") {
        // The same conditions''',
)
g = replace(
    g,
    '''    if let Some(scenario) = game.options.benchmark.clone() {''',
    '''    // iOS drives the benchmark before rendering, without the desktop
    // worker's queue, strict full-radius streaming gate, or quit command.
    if !cfg!(target_os = "ios") && let Some(scenario) = game.options.benchmark.clone() {''',
)
g = replace(
    g,
    '''                    self.advance_flight();
                    self.tick_world_icon();''',
    '''                    self.advance_flight();
                    if cfg!(target_os = "ios") { voxel::benchmark_motion(self); }
                    self.tick_world_icon();''',
)
g = replace(
    g,
    '''                    if rendered {
                        self.frame_stats.record(elapsed.as_secs_f32() * 1000.0);''',
    '''                    if rendered {
                        if cfg!(target_os = "ios") { voxel::benchmark_rendered(self); }
                        self.frame_stats.record(elapsed.as_secs_f32() * 1000.0);''',
)
t = replace(
    t,
    '''    fn touch_close_button(&self, batch: &HudBatch) -> Option<Area> {''',
    '''    fn touch_close_button(&self, batch: &HudBatch) -> Option<Area> {
        if cfg!(target_os = "ios") && super::voxel::benchmark_running() { return None; }''',
)
# Write only after both source files validated.
game.write_text(g)
touch.write_text(t)
