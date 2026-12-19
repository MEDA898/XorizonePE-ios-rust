"""Install the native live editor on top of Horizon's pinned touch editor."""
from pathlib import Path


def install_live_hud(src, patch):
    g = src/'game.rs'
    t = src/'game/touch.rs'
    c = src.parent.parent/'horizon-client-input/src/touch/controls.rs'
    patch(c, '    pub fn editing(&self) -> bool {', '''    pub fn begin_edit(&mut self) {
        if self.editor.is_none() {
            self.release_all();
            self.editor = Some(Editor { draft: self.settings.clone(), selected: None, drag: None });
        }
    }

    pub fn finish_edit(&mut self) {
        if self.editor.is_some() {
            self.editor_button(EditorButton::Done);
        }
    }

    pub fn editing(&self) -> bool {''')
    patch(g, '''            if self.pad.pe_keys.editor && event.state == ElementState::Pressed {
                return;
            }''', '''            if self.pad.pe_keys.editor {
                if key == KeyCode::Escape && event.state == ElementState::Pressed && !event.repeat {
                    self.pe_finish_live_editor();
                }
                return;
            }''')
    patch(g, '            self.pe_release_keys(true);\n            self.physical_keys.clear();',
             '            self.pe_finish_live_editor();\n            self.pe_release_keys(true);\n            self.physical_keys.clear();')
    patch(t, '''        if self.pad.pe_keys.editor {
            // The pause-menu press opened the overlay before UIKit sent its release.
            if self.pad.touch_mouse.finger() == Some(touch.id)
                && matches!(touch.phase, TouchPhase::Ended | TouchPhase::Cancelled) {
                return self.pad.touch_mouse.translate(WindowEvent::Touch(touch));
            }
            return Vec::new();
        }''', '''        if self.pad.pe_keys.editor {
            // Finish a virtual mouse press which originally selected the pause menu item.
            if self.pad.touch_mouse.finger() == Some(touch.id)
                && matches!(touch.phase, TouchPhase::Ended | TouchPhase::Cancelled) {
                return self.pad.touch_mouse.translate(WindowEvent::Touch(touch));
            }
            if !self.touch_playing() || !self.focused || self.screen_over_playing() {
                self.pe_finish_live_editor();
                return Vec::new();
            }
            if let Some((layout, scale)) = self.touch_layout() {
                let at = (touch.location.x as f32 / scale, touch.location.y as f32 / scale);
                if !self.pe_live_touch(&layout, &touch, at) {
                    self.pad.touch.touch(&layout, touch.id, touch.phase, at, Instant::now());
                }
                if !self.pad.touch.editing() { self.pe_finish_live_editor(); }
            }
            return Vec::new();
        }''')
    patch(t, '''                if self.pe_key_start(touch.id, layout.safe, at) { return Vec::new(); }
                if layout.button_at(at) == Some(TouchButton::Edit) {
                    if self.pad_back().is_ok() { self.pe_open_editor(); }
                    return Vec::new();
                }''', '''                if layout.button_at(at) == Some(TouchButton::Edit) {
                    self.pe_begin_live_editor();
                    return Vec::new();
                }
                if self.pe_key_start(touch.id, layout.safe, at) { return Vec::new(); }''')
    patch(t, '        self.pe_poll_editor();', '''        if self.pad.pe_keys.editor {
            if !self.touch_playing() || !self.focused || self.screen_over_playing()
                || self.pending_save.is_some() || !super::voxel::shows_touch_hud() {
                self.pe_finish_live_editor();
            }
            self.pad.touch_state = PadState::default();
            return;
        }''')
    patch(t, '        let mut bottom = layout.safe.y;\n        for (button, a) in EditorButton::toolbar(layout) {',
             '        self.pe_draw_keys(batch, layout.safe);\n        let mut bottom = layout.safe.y;\n        for (button, a) in EditorButton::toolbar(layout) {')
    patch(t, '        let caption = match view.selected {', '        self.pe_draw_sense_bar(batch, layout);\n        let caption = match view.selected {')
    old = t.read_text()
    start = old.index('    pub(super) fn pe_open_editor(')
    end = old.index('    pub(super) fn pe_release_keys(', start)
    patch(t, old[start:end], '')
    with t.open('a') as f:
        f.write('\n' + (Path(__file__).parent/'bridge/pe_live_editor.rs').read_text())
