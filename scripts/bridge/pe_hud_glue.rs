// Included in game/touch.rs; reuse its coordinate space and dispatch methods.
impl Game<'_> {
    pub(super) fn pe_open_editor(&mut self) {
        if self.screen != Screen::Paused
            || self.pad.pe_keys.editor
            || super::voxel::benchmark_running()
        {
            return;
        }
        self.pe_release_keys(false);
        self.pad.touch.release_all();
        self.pad.touch_state = PadState::default();
        self.pad.pe_keys.editor = super::voxel::hud_editor(1) > 0.;
    }

    fn pe_poll_editor(&mut self) {
        if !self.pad.pe_keys.editor {
            return;
        }
        let status = super::voxel::hud_editor(if self.screen == Screen::Paused { 0 } else { 2 });
        if status > 0. {
            super::pe_touch::set_speed(status);
            return;
        }
        self.pad.pe_keys.editor = false;
        // On Cancel restore the speed from before the preview. On Apply reload
        // both documents even when the selected preset name did not change.
        let root = horizon_client::logging::player_dir();
        super::pe_touch::configure(
            &std::fs::read_to_string(root.join("pe-touch.txt")).unwrap_or_default(),
        );
        if status == 0. {
            self.pad.touch_loaded = false;
            self.pad.touch.settings = TouchSettings::default();
            self.touch_load();
        }
    }

    pub(super) fn pe_release_keys(&mut self, lost_focus: bool) {
        self.pad.touch_debug = false;
        for key in self.pad.pe_keys.clear(lost_focus) {
            self.pe_keyboard(key, false);
        }
    }

    fn pe_keyboard(&mut self, key: KeyCode, down: bool) {
        use horizon_client::debug_keys::KeyAction;
        if down {
            self.physical_keys.insert(key);
        } else {
            self.physical_keys.remove(&key);
        }
        let consumed = self.debug_key(
            key,
            if down {
                KeyAction::Press
            } else {
                KeyAction::Release
            },
        );
        if down && consumed {
            return;
        }
        self.native_key_event(key, down, false);
        if down
            && horizon_client::keybinds::key_name(key)
                .is_some_and(|n| self.settings.keys.get("key.smoothCamera") == n)
        {
            self.smooth_camera_action();
        }
        if let Err(e) = self.mapped_key_event(key, down, false) {
            log::warn!("HUD key {key:?}: {e}");
        }
        // The PE preview has no desktop mod keyboard hook. Use the same
        // designator/session gate as the existing, independent wheel tile.
        #[cfg(feature = "pe-orbital-preview")]
        if down
            && key == KeyCode::KeyR
            && self.can_open_orbital_wheel()
            && let Some(session) = self.mods.orbital.session.as_mut()
        {
            session.runtime_mut().push_event(
                "orbital",
                orbital_runtime::InputEvent::KeyDown("wheel".into()),
            );
        }
    }

    fn pe_key_start(&mut self, id: u64, safe: Area, at: (f32, f32)) -> bool {
        if !self.focused || !super::voxel::shows_touch_hud() || self.screen_over_playing() {
            return false;
        }
        let Some(key) = self
            .pad
            .pe_keys
            .buttons
            .iter()
            .rev()
            .find(|b| !b.hidden && b.area(safe).contains(at))
            .map(|b| b.key)
        else {
            return false;
        };
        if self
            .pad
            .pe_keys
            .start(id.into(), key, self.physical_keys.contains(&key))
        {
            self.pe_keyboard(key, true);
        }
        self.last_input = Instant::now();
        true
    }

    fn pe_draw_keys(&self, batch: &mut HudBatch, safe: Area) {
        let atlas = &self.gui.atlas;
        for b in self.pad.pe_keys.buttons.iter().filter(|b| !b.hidden || self.pad.pe_keys.editor) {
            let a = b.area(safe);
            let pressed = self.pad.pe_keys.held(b.key);
            let ink = pe_face(batch, atlas, a, if b.hidden { 0.35 } else { b.opacity }, pressed);
            if b.hidden { outline(batch, atlas, a, HIDDEN_EDGE); }
            let text = fit(atlas, &b.label, a.w - 2.);
            let width = HudBatch::text_width(atlas, &text);
            let (x, y) = a.centre();
            batch.text(atlas, &text, x - width / 2., y - 4., ink, false);
        }
    }
}

fn pe_face(batch: &mut HudBatch, atlas: &HudAtlas, a: Area, k: f32, pressed: bool) -> u32 {
    let (face, edge, ink) = if super::pe_touch::bedrock() {
        (
            if pressed { 0xfff6f6f6 } else { 0xd0bcbcbc },
            0xff121212,
            0xff101010,
        )
    } else if pressed {
        (FACE_PRESSED, EDGE, INK_PRESSED)
    } else {
        (FACE, EDGE, INK)
    };
    batch.fill(atlas, a.x, a.y, a.w, a.h, faded(face, k));
    if super::pe_touch::bedrock() {
        batch.fill(
            atlas,
            a.x + 1.,
            a.y + 1.,
            a.w - 2.,
            1.,
            faded(0x99ffffff, k),
        );
        batch.fill(
            atlas,
            a.x + 1.,
            a.y + a.h - 3.,
            a.w - 2.,
            2.,
            faded(0x99000000, k),
        );
    }
    outline(batch, atlas, a, faded(edge, k));
    faded(ink, k)
}
