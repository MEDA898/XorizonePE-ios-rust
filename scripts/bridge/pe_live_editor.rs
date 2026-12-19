impl Game<'_> {
    pub(super) fn pe_open_editor(&mut self) {
        if self.screen == Screen::Paused && !super::voxel::benchmark_running() {
            self.pause_focus = None;
            self.screen = Screen::Playing;
            self.capture(true);
            self.pe_begin_live_editor();
        }
    }

    fn pe_begin_live_editor(&mut self) {
        if self.pad.pe_keys.editor || super::voxel::benchmark_running() {
            return;
        }
        self.touch_load();
        self.pe_release_keys(true);
        let held: Vec<_> = self.physical_keys.iter().copied().collect();
        for key in held {
            self.pe_keyboard(key, false);
        }
        self.pad.touch_state = PadState::default();
        self.pad.touch.begin_edit();
        self.pad.pe_keys.editor = true;
    }

    pub(super) fn pe_finish_live_editor(&mut self) {
        if !self.pad.pe_keys.editor {
            return;
        }
        self.pad.pe_keys.editor = false;
        self.pad.touch.finish_edit();
        self.pad.touch.release_all();
        self.pad.touch_state = PadState::default();
        self.pad.pe_keys.live_drag = None;
        self.pad.pe_keys.live_look = None;
        if let Some(settings) = self.pad.touch.take_saved() {
            pe_atomic_write(&touch_settings_path(), &settings.to_text());
        }
        let root = horizon_client::logging::player_dir();
        let moves = std::mem::take(&mut self.pad.pe_keys.live_moves);
        if !moves.is_empty() {
            let path = root.join(super::pe_touch::keys_file());
            match std::fs::read_to_string(&path) {
                Ok(text) => pe_atomic_write(&path, &super::pe_keys::with_moved_positions(&text, &moves)),
                Err(e) => log::warn!("Horizon: could not read custom HUD {}: {e}", path.display()),
            }
        }
        if std::mem::take(&mut self.pad.pe_keys.live_speed_dirty) {
            let speed = super::pe_touch::percent();
            pe_atomic_write(&root.join("pe-touch.txt"), &format!("{} {speed}", super::pe_touch::live_profile()));
            super::voxel::store_live_sensitivity(speed);
        }
    }

    fn pe_live_touch(&mut self, layout: &Layout, touch: &Touch, at: (f32,f32)) -> bool {
        if let Some((id, idx, gx, gy)) = self.pad.pe_keys.live_drag {
            if touch.id != id { return true; }
            match touch.phase {
                TouchPhase::Moved => {
                    if let Some(button) = self.pad.pe_keys.buttons.get_mut(idx)
                        && let Some(p) = button.move_to(layout.safe, at.0 - gx, at.1 - gy) {
                        self.pad.pe_keys.live_moves.insert(button.id.clone(), p);
                    }
                }
                TouchPhase::Ended | TouchPhase::Cancelled => self.pad.pe_keys.live_drag = None,
                _ => {}
            }
            return true;
        }
        if let Some((id, x, y)) = self.pad.pe_keys.live_look {
            if touch.id != id { return true; }
            match touch.phase {
                TouchPhase::Moved => {
                    self.pad.pe_keys.live_look = Some((id, at.0, at.1));
                    self.look_turn(
                        super::pe_touch::speed(f64::from(at.0-x) * LOOK_SPEED),
                        super::pe_touch::speed(f64::from(at.1-y) * LOOK_SPEED),
                    );
                }
                TouchPhase::Ended | TouchPhase::Cancelled => self.pad.pe_keys.live_look = None,
                _ => {}
            }
            return true;
        }
        if touch.phase != TouchPhase::Started { return false; }
        let [minus, value, plus] = pe_sense_bar(layout);
        if minus.contains(at) || plus.contains(at) {
            let current = super::pe_touch::percent();
            let next = if plus.contains(at) { current * 1.05 } else { current / 1.05 };
            let scale = (next / 100.) as f32;
            if next != current && scale > 0. && scale.is_finite() {
                super::pe_touch::set_speed(next);
                self.pad.pe_keys.live_speed_dirty = true;
            }
            return true;
        }
        if value.contains(at) { return true; }
        if EditorButton::toolbar(layout).iter().any(|(_, rect)| rect.contains(at)) { return false; }
        if let Some((index, button)) = self.pad.pe_keys.buttons.iter().enumerate().rev()
            .find(|(_, button)| button.area(layout.safe).contains(at)) {
            let (cx,cy) = button.area(layout.safe).centre();
            self.pad.pe_keys.live_drag = Some((touch.id, index, at.0-cx, at.1-cy));
            return true;
        }
        if layout.control_at(at).is_none() {
            self.pad.pe_keys.live_look = Some((touch.id, at.0, at.1));
            return true;
        }
        false
    }

    fn pe_draw_sense_bar(&self, batch: &mut HudBatch, layout: &Layout) {
        let atlas = &self.gui.atlas;
        let p = super::pe_touch::percent();
        let value = if (0.1..100000.0).contains(&p) { format!("{p:.1}%") } else { format!("{p:.2e}%") };
        for (area, label) in pe_sense_bar(layout).into_iter().zip(["−", value.as_str(), "+"]) {
            batch.fill(atlas, area.x, area.y, area.w, area.h, 0xd020_2020);
            outline(batch, atlas, area, EDGE);
            let label = fit(atlas, label, (area.w - 4.0).max(0.0));
            let (x,y) = area.centre();
            batch.text(atlas, &label, x - HudBatch::text_width(atlas, &label)/2., y - 4., INK, true);
        }
    }
}

fn pe_sense_bar(layout: &Layout) -> [Area;3] {
    let safe = layout.safe;
    let bottom = EditorButton::toolbar(layout).iter().map(|(_,a)| a.y + a.h).fold(safe.y,f32::max);
    let w = (safe.w-8.).clamp(0.,148.);
    let side = w/4.;
    let x = safe.x+(safe.w-w)/2.;
    let y = bottom+18.;
    [Area{x,y,w:side,h:18.}, Area{x:x+side,y,w:2.*side,h:18.}, Area{x:x+3.*side,y,w:side,h:18.}]
}

fn pe_atomic_write(path: &std::path::Path, value: &str) {
    let tmp = path.with_extension(format!("hpe-{}.tmp", std::process::id()));
    if let Err(e) = std::fs::write(&tmp,value).and_then(|_| std::fs::rename(&tmp,path)) {
        let _ = std::fs::remove_file(&tmp);
        log::warn!("Horizon: could not save touch settings {}: {e}",path.display());
    }
}
