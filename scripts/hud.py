"""Wire the shared iOS editor into the pinned game after the phone input patches."""
from pathlib import Path
import shutil


def install_hud(src, patch):
    bridge = Path(__file__).parent / 'bridge'
    shutil.copyfile(bridge/'pe_keys.rs', src/'game/pe_keys.rs')
    game = src/'game.rs'
    touch = src/'game/touch.rs'
    screens = src/'game/screens.rs'
    patch(game, 'mod pe_touch;', 'mod pe_touch;\nmod pe_keys;')
    patch(src/'game/pad.rs', 'pub(super) struct Pads {', '''pub(super) struct Pads {
    pub(super) pe_keys: super::pe_keys::Keys<KeyCode>,''')
    patch(game, '        self.trace_window_event(origin, &event);', '''        self.trace_window_event(origin, &event);
        if let WindowEvent::KeyboardInput { event, .. } = &event
            && let PhysicalKey::Code(key) = event.physical_key
        {
            if self.pad.pe_keys.physical_event(key, event.state == ElementState::Pressed) {
                return;
            }
            if self.pad.pe_keys.editor && event.state == ElementState::Pressed {
                return;
            }
        }''')
    patch(game, '            self.physical_keys.clear();\n            self.physical_buttons.clear();\n            self.drag_button = None;',
          '''            self.pe_release_keys(true);
            self.physical_keys.clear();
            self.physical_buttons.clear();
            self.drag_button = None;''')
    patch(screens, '    if additions {\n        // addCustomDialogButtons:', '''    if cfg!(target_os = "ios") {
        v[0].2 = 98.0;
        v.push((x0 + 110.0, y0 + 50.0, 98.0, "pe.hud", 31, true));
    }
    if additions {
        // addCustomDialogButtons:''')
    patch(screens, '                (14, Some((label, _))) => label.clone(),', '''                (31, _) => Text::literal("Управление"),
                (14, Some((label, _))) => label.clone(),''')
    patch(screens, '            1 => self.open_options(false),', '''            31 => self.pe_open_editor(),
            1 => self.open_options(false),''')
    patch(touch, '        self.pad.touch_loaded = true;', '''        self.pad.touch_loaded = true;
        let file = horizon_client::logging::player_dir().join(super::pe_touch::keys_file());
        self.pad.pe_keys.buttons = super::pe_keys::parse(
            &std::fs::read_to_string(file).unwrap_or_default(), horizon_client::keybinds::key_code);''')
    patch(touch, '        self.touch_load();', '''        self.touch_load();
        if self.pad.pe_keys.editor {
            // The pause-menu press opened the overlay before UIKit sent its release.
            if self.pad.touch_mouse.finger() == Some(touch.id)
                && matches!(touch.phase, TouchPhase::Ended | TouchPhase::Cancelled) {
                return self.pad.touch_mouse.translate(WindowEvent::Touch(touch));
            }
            return Vec::new();
        }
        if self.pad.pe_keys.owns(touch.id.into()) {
            if matches!(touch.phase, TouchPhase::Ended | TouchPhase::Cancelled)
                && let Some(key) = self.pad.pe_keys.end(touch.id.into())
            {
                self.pe_keyboard(key, false);
            }
            return Vec::new();
        }''')
    patch(touch, '            if touch.phase == TouchPhase::Started\n                && !self.pad.touch.editing()', '''            if touch.phase == TouchPhase::Started && !self.pad.touch.editing() {
                if self.pe_key_start(touch.id, layout.safe, at) { return Vec::new(); }
                if layout.button_at(at) == Some(TouchButton::Edit) {
                    if self.pad_back().is_ok() { self.pe_open_editor(); }
                    return Vec::new();
                }
            }
            if touch.phase == TouchPhase::Started
                && !self.pad.touch.editing()''')
    patch(touch, '        self.mods_poll();', '''        self.mods_poll();
        self.touch_load();
        self.pe_poll_editor();
        if !self.touch_playing() || !self.focused || self.screen_over_playing()
            || !super::voxel::shows_touch_hud() || self.pending_save.is_some() {
            self.pe_release_keys(!self.focused);
        }''')
    patch(touch, '            .filter(|_| self.touch_playing())',
          '            .filter(|_| self.touch_playing() && self.focused && !self.screen_over_playing() && self.pending_save.is_none())')
    source = touch.read_text()
    start = source.index("            // KeyboardHandler.keyPress: F3 is a debug key first")
    end = source.index("        for held in frame.held {", start)
    patch(touch, source[start:end], """            let id = super::pe_keys::DEBUG_ID;
            if debug {
                if self.pad.pe_keys.start(id, KeyCode::F3, self.physical_keys.contains(&KeyCode::F3)) {
                    self.pe_keyboard(KeyCode::F3, true);
                }
            } else if let Some(key) = self.pad.pe_keys.end(id) {
                self.pe_keyboard(key, false);
            }
        }
""")
    patch(touch, '                Control::Hotbar => {}\n            }\n        }', '''                Control::Hotbar => {}
            }
        }
        self.pe_draw_keys(batch, safe);''')
    patch(touch, '''                    disc(batch, atlas, origin, r, faded(FACE, k));''', '''                    if super::pe_touch::bedrock() {
                        for ((x,y),radius,alpha) in [(origin,r,k*0.55),(knob,r*0.48,k)] {
                            let a = Area { x:x-radius, y:y-radius, w:2.*radius, h:2.*radius };
                            pe_face(batch, atlas, a, alpha, false);
                        }
                        continue;
                    }
                    disc(batch, atlas, origin, r, faded(FACE, k));''')
    patch(touch, '''    let (face, ink) = if pressed {
        (FACE_PRESSED, INK_PRESSED)
    } else {
        (FACE, INK)
    };
    batch.fill(atlas, a.x, a.y, a.w, a.h, faded(face, k));
    outline(batch, atlas, a, faded(EDGE, k));
    draw_icon(batch, atlas, super::pe_touch::glyph(button), a, faded(ink, k));''',
          '''    let ink = pe_face(batch, atlas, a, k, pressed);
    draw_icon(batch, atlas, super::pe_touch::glyph(button), a, ink);''')
    with touch.open('a') as out:
        out.write('\n' + (bridge/'pe_hud_glue.rs').read_text())
