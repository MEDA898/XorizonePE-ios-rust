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
        self.pad.pe_keys.live_origin = self.pe_capture_undo();
        self.pad.pe_keys.live_undo.clear();
        self.pad.pe_keys.live_drag_undo = None;
        self.pad.pe_keys.live_selected = None;
        self.pad.pe_keys.live_reset = None;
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
        if let Some(origin) = self.pad.pe_keys.live_origin.take() {
            let keys = &self.pad.pe_keys;
            let changed = keys.buttons.iter()
                .filter(|b| origin.custom.iter().find(|saved| saved.id == b.id) != Some(*b))
                .map(|b| b.id.clone()).collect::<std::collections::HashSet<_>>();
            if !changed.is_empty() {
                let path = root.join(super::pe_touch::keys_file());
                match std::fs::read_to_string(&path) {
                    Ok(text) => pe_atomic_write(&path, &super::pe_keys::with_edited_buttons(&text, &keys.buttons, &changed)),
                    Err(e) => log::warn!("Horizon: could not read custom HUD {}: {e}", path.display()),
                }
            }
            let speed = super::pe_touch::percent();
            if speed != origin.sensitivity {
                pe_atomic_write(&root.join("pe-touch.txt"), &format!("{} {speed}", super::pe_touch::live_profile()));
                super::voxel::store_live_sensitivity(speed);
            }
        }
        self.pad.pe_keys.live_undo.clear();
        self.pad.pe_keys.live_drag_undo = None;
        self.pad.pe_keys.live_selected = None;
        self.pad.pe_keys.live_reset = None;
    }

    fn pe_forward_editor_touch(&mut self, layout: &Layout, touch: &Touch, at: (f32,f32)) {
        if let Some((id,_)) = self.pad.pe_keys.live_drag_undo.as_ref()
            && *id != touch.id { return; }
        self.pad.touch.touch(layout,touch.id,touch.phase,at,Instant::now());
        match touch.phase {
            TouchPhase::Started if self.pad.touch.editor_dragging() => {
                self.pad.pe_keys.live_drag_undo = self.pe_capture_undo().map(|before| (touch.id,before));
            }
            TouchPhase::Ended | TouchPhase::Cancelled => {
                let before = self.pad.pe_keys.live_drag_undo.take().map(|(_,before)| before);
                self.pe_record_undo(before);
            }
            _ => {}
        }
    }

    fn pe_capture_undo(&self) -> Option<super::pe_keys::LiveSnapshot<KeyCode>> {
        Some(super::pe_keys::LiveSnapshot {
            native: self.pad.touch.editor_draft()?.clone(),
            custom: self.pad.pe_keys.buttons.clone(),
            sensitivity: super::pe_touch::percent(),
        })
    }

    fn pe_record_undo(&mut self, before: Option<super::pe_keys::LiveSnapshot<KeyCode>>) {
        let (Some(before), Some(after)) = (before, self.pe_capture_undo()) else { return; };
        if before == after { return; }
        let undo = &mut self.pad.pe_keys.live_undo;
        if undo.len() >= 32 { undo.remove(0); }
        undo.push(before);
    }

    fn pe_live_undo(&mut self) {
        self.pad.pe_keys.live_reset = None;
        let Some(before) = self.pad.pe_keys.live_undo.pop() else { return; };
        self.pad.touch.replace_editor_draft(before.native);
        self.pad.pe_keys.buttons = before.custom;
        super::pe_touch::set_speed(before.sensitivity);
    }

    fn pe_live_touch(&mut self, layout: &Layout, touch: &Touch, at: (f32,f32)) -> bool {
        if let Some((id, idx, gx, gy)) = self.pad.pe_keys.live_drag {
            if touch.id != id { return true; }
            match touch.phase {
                TouchPhase::Moved => {
                    if let Some(button) = self.pad.pe_keys.buttons.get_mut(idx) {
                        button.move_to(layout.safe, at.0 - gx, at.1 - gy);
                    }
                }
                TouchPhase::Ended | TouchPhase::Cancelled => {
                    self.pad.pe_keys.live_drag = None;
                    let before = self.pad.pe_keys.live_drag_undo.take().map(|(_,before)| before);
                    self.pe_record_undo(before);
                }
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
        if self.pad.touch.editor_dragging() { return false; }
        if let Some(view) = self.pad.touch.editor() {
            let selection = self.pe_inspector_selection(layout,view);
            if let Some((action,_)) = self.pe_editor_panel(layout,selection.as_ref()).into_iter()
                .find(|(_,rect)| rect.contains(at)) {
                self.pe_editor_action(action,selection.as_ref());
                return true;
            }
        }
        if self.pad.pe_keys.live_reset.is_some() { return true; }
        if let Some((index, button)) = self.pad.pe_keys.buttons.iter().enumerate().rev()
            .find(|(_, button)| button.area(layout.safe).contains(at)) {
            let (cx,cy) = button.area(layout.safe).centre();
            self.pad.touch.clear_editor_selection();
            self.pad.pe_keys.live_selected = Some(index);
            self.pad.pe_keys.live_drag = Some((touch.id, index, at.0-cx, at.1-cy));
            self.pad.pe_keys.live_drag_undo = self.pe_capture_undo().map(|before| (touch.id,before));
            return true;
        }
        self.pad.pe_keys.live_selected = None;
        if layout.control_at(at).is_none() {
            self.pad.touch.clear_editor_selection();
            self.pad.pe_keys.live_look = Some((touch.id, at.0, at.1));
            return true;
        }
        false
    }

    fn pe_inspector_selection(&self, layout: &Layout, view: horizon_client_input::touch::EditorView) -> Option<PeInspector> {
        use super::pe_keys::ResetScope;
        if let Some(i) = self.pad.pe_keys.live_selected {
            let b = self.pad.pe_keys.buttons.get(i)?;
            return Some(PeInspector {
                target: ResetScope::Custom(i), area: b.area(layout.safe), name: b.label.clone(),
                size: b.size, opacity: b.opacity, hidden: b.hidden, resizable: true, hideable: true,
            });
        }
        let control = view.selected?;
        let p = view.placement;
        Some(PeInspector {
            target: ResetScope::Native(control), area: layout.item(control).area,
            name: horizon_client::lang::get(control.label()).to_string(),
            size: p.size, opacity: p.opacity, hidden: p.hidden,
            resizable: control.resizable(), hideable: control.hideable(),
        })
    }

    fn pe_editor_panel(&self, layout: &Layout, selection: Option<&PeInspector>) -> Vec<(PeEditAction, Area)> {
        use PeEditAction::*;
        let safe = layout.safe;
        let width = (safe.w-8.).clamp(0.,292.);
        let y = safe.y + 31.;
        let left = safe.x+(safe.w-width)/2.;
        if self.pad.pe_keys.live_reset.is_some() {
            let y = (y+38.).min((safe.y+safe.h-48.).max(safe.y));
            return pe_editor_row(left,y+26.,width,&[Cancel,Confirm]);
        }
        let mut row = pe_editor_row(left,y,width,&[SenseLess,Sense,SenseMore,Undo,ResetAll,Done]);
        if let Some(selected) = selection {
            if self.pad.pe_keys.live_drag.is_none() && !self.pad.touch.editor_dragging() {
                let box_width = (safe.w-8.).clamp(0.,256.);
                let (cx,_) = selected.area.centre();
                let x = (cx-box_width/2.).clamp(safe.x+4.,safe.x+(safe.w-box_width-4.).max(4.));
                let low = (y+38.).min((safe.y+safe.h-38.).max(safe.y));
                let high = (safe.y+safe.h-27.).max(low);
                let below = selected.area.y+selected.area.h+16.;
                let above = selected.area.y-25.;
                let iy = (if below <= high { below } else { above }).clamp(low,high);
                row.extend(pe_editor_row(x,iy,box_width,&[SizeLess,SizeMore,Fade,Opaque,Hide,ResetSelected]));
            }
        }
        row
    }

    fn pe_editor_action(&mut self, action: PeEditAction, selected: Option<&PeInspector>) {
        use PeEditAction::*;
        use super::pe_keys::ResetScope;
        match action {
            Sense => return,
            Cancel => { self.pad.pe_keys.live_reset = None; return; }
            Confirm => { self.pe_confirm_reset(); return; }
            ResetAll => { self.pad.pe_keys.live_reset = Some(ResetScope::All); return; }
            ResetSelected => { self.pad.pe_keys.live_reset = selected.map(|s| s.target); return; }
            Undo => { self.pe_live_undo(); return; }
            Done => { self.pe_finish_live_editor(); return; }
            _ => {}
        }
        let before = self.pe_capture_undo();
        if matches!(action, SenseLess | SenseMore) {
            let current = super::pe_touch::percent();
            let next = if action == SenseMore { current*1.05 } else { current/1.05 };
            let scale = (next/100.) as f32;
            if next != current && scale > 0. && scale.is_finite() {
                super::pe_touch::set_speed(next);
            }
        } else if let Some(s) = selected {
            if matches!(action, SizeLess | SizeMore) && !s.resizable || action == Hide && !s.hideable {
                return;
            }
            match s.target {
                ResetScope::Custom(i) => {
                    let Some(b) = self.pad.pe_keys.buttons.get_mut(i) else { return; };
                    match action {
                        SizeLess => b.size = (b.size-0.1).max(0.5),
                        SizeMore => b.size = (b.size+0.1).min(2.5),
                        Fade => b.opacity = (b.opacity-0.1).max(0.2),
                        Opaque => b.opacity = (b.opacity+0.1).min(1.0),
                        Hide => b.hidden = !b.hidden,
                        _ => {}
                    }
                }
                ResetScope::Native(_) => {
                    let b = match action {
                        SizeLess => EditorButton::Smaller, SizeMore => EditorButton::Bigger,
                        Fade => EditorButton::Fainter, Opaque => EditorButton::Stronger,
                        Hide => EditorButton::Hide, _ => return,
                    };
                    self.pad.touch.apply_editor_action(b);
                }
                ResetScope::All => return,
            }
        }
        self.pe_record_undo(before);
    }

    fn pe_confirm_reset(&mut self) {
        use super::pe_keys::ResetScope;
        let Some(scope) = self.pad.pe_keys.live_reset.take() else { return; };
        let before = self.pe_capture_undo();
        match scope {
            ResetScope::Native(control) => {
                if self.pad.touch.editor().and_then(|view| view.selected) != Some(control)
                    || self.pad.pe_keys.live_selected.is_some() { return; }
                if let Some(mut native) = self.pad.touch.editor_draft().cloned() {
                    native.set(control, Default::default());
                    self.pad.touch.replace_editor_draft(native);
                }
            }
            ResetScope::Custom(index) => {
                let keys = &mut self.pad.pe_keys;
                if keys.live_selected != Some(index) { return; }
                if let (Some(origin), Some(current)) = (keys.live_origin.as_ref(), keys.buttons.get_mut(index))
                    && let Some(saved) = origin.custom.iter().find(|saved| saved.id == current.id) {
                        *current = saved.clone();
                    }
            }
            ResetScope::All => {
                self.pad.touch.replace_editor_draft(Default::default());
                let keys = &mut self.pad.pe_keys;
                if let Some(origin) = keys.live_origin.as_ref() {
                    keys.buttons.clone_from(&origin.custom);
                }
            }
        }
        self.pe_record_undo(before);
    }

    fn pe_draw_live_editor(&self, batch: &mut HudBatch, layout: &Layout, view: horizon_client_input::touch::EditorView) {
        use super::pe_keys::ResetScope;
        use PeEditAction::*;
        let atlas = &self.gui.atlas;
        let safe = layout.safe;
        let selection = self.pe_inspector_selection(layout,view);
        let dragging = self.pad.pe_keys.live_drag.is_some() || self.pad.touch.editor_dragging();
        let mut overlap = false;
        if let Some(s) = selection.as_ref() {
            let a = s.area;
            for item in &layout.items {
                if s.target != ResetScope::Native(item.control) && !s.hidden && !item.hidden && pe_overlap(a,item.area) {
                    outline(batch,atlas,item.area,0xe0ff_a351);
                    overlap = true;
                }
            }
            for (i,b) in self.pad.pe_keys.buttons.iter().enumerate() {
                let other = b.area(safe);
                if s.target != ResetScope::Custom(i) && !s.hidden && !b.hidden && pe_overlap(a,other) {
                    outline(batch,atlas,other,0xe0ff_a351);
                    overlap = true;
                }
            }
            if dragging {
                let (x,y) = a.centre();
                batch.fill(atlas,x,safe.y,0.65,safe.h,0x8062_d8ff);
                batch.fill(atlas,safe.x,y,safe.w,0.65,0x8062_d8ff);
            }
            outline(batch,atlas,Area { x:a.x-1.,y:a.y-1.,w:a.w+2.,h:a.h+2. },
                if overlap { 0xffff_a351 } else { SELECTED });
        }
        let speed = super::pe_touch::percent();
        let speed_label = if (0.1..100000.0).contains(&speed) { format!("{speed:.1}%") } else { format!("{speed:.2e}%") };
        let rows = self.pe_editor_panel(layout,selection.as_ref());
        if let Some(scope) = self.pad.pe_keys.live_reset {
            if let Some((_,a)) = rows.first() {
                let width = (safe.w-8.).clamp(0.,292.);
                let top = a.y-26.;
                batch.fill(atlas,a.x,top,width,50.,0xf018_202b);
                pe_editor_text(batch,atlas,Area { x:a.x,y:top+1.,w:width,h:12. },
                    if scope == ResetScope::All { "Сбросить всю раскладку?" } else { "Сбросить выбранную кнопку?" }, INK);
                pe_editor_text(batch,atlas,Area { x:a.x,y:top+13.,w:width,h:12. },
                    if scope == ResetScope::All { "Клавиши и сенса не меняются" } else { "Действие можно отменить" }, 0xffa7_c9ed);
            }
        } else if let Some(a) = rows.iter().find_map(|(button,a)| (*button == SizeLess).then_some(*a))
            && let Some(s) = selection.as_ref() {
            let width = (safe.w-8.).clamp(0.,256.);
            let chip = Area { x:a.x,y:a.y-14.,w:width,h:13. };
            batch.fill(atlas,chip.x,chip.y,chip.w,chip.h,0xdd18_202b);
            let status = format!("{} · размер {:.0}% · видимость {:.0}%{}",s.name,s.size*100.,s.opacity*100.,
                if overlap { " · наложение" } else { "" });
            pe_editor_text(batch,atlas,chip,&status,if overlap { 0xffff_c178 } else { INK });
        } else if let Some((_,a)) = rows.first() {
            let hint = if dragging && overlap { "Кнопки перекрываются" } else { "Коснись кнопки или перетащи её" };
            pe_editor_text(batch,atlas,Area { x:safe.x+4.,y:a.y+a.h+2.,w:(safe.w-8.).max(0.),h:12. },
                hint,if dragging && overlap { 0xffff_c178 } else { INK });
        }
        for (action,area) in rows {
            let active = match action {
                Undo => !self.pad.pe_keys.live_undo.is_empty(),
                SizeLess | SizeMore => selection.as_ref().is_some_and(|s| s.resizable),
                Hide => selection.as_ref().is_some_and(|s| s.hideable),
                _ => true,
            };
            let label = match action {
                SenseLess => "-", Sense => &speed_label, SenseMore => "+",
                Undo => "Отменить", ResetAll => "Ещё…", Done => "Готово",
                SizeLess => "Размер -", SizeMore => "Размер +",
                Fade => "Видим. -", Opaque => "Видим. +",
                Hide if selection.as_ref().is_some_and(|s| s.hidden) => "Показать",
                Hide => "Скрыть", ResetSelected => "Сброс…", Cancel => "Назад", Confirm => "Сбросить",
            };
            let face = match action { Done => 0xe632_784f, Confirm => 0xe693_4838, _ => 0xd018_2538 };
            batch.fill(atlas,area.x,area.y,area.w,area.h,face);
            outline(batch,atlas,area,if active { 0xb69b_c2ec } else { 0x4c9b_c2ec });
            pe_editor_text(batch,atlas,area,label,if active { INK } else { 0xff92_a2b8 });
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum PeEditAction {
    SenseLess, Sense, SenseMore, Undo, ResetAll, Done, SizeLess, SizeMore, Fade, Opaque, Hide,
    ResetSelected, Cancel, Confirm,
}

struct PeInspector {
    target: super::pe_keys::ResetScope,
    area: Area,
    name: String,
    size: f32,
    opacity: f32,
    hidden: bool,
    resizable: bool,
    hideable: bool,
}

fn pe_editor_row(x: f32, y: f32, width: f32, actions: &[PeEditAction]) -> Vec<(PeEditAction, Area)> {
    let count = actions.len() as f32;
    let gap = if width >= count*16. { 3. } else { 0. };
    let w = ((width - gap*(count-1.))/count).max(0.);
    actions.iter().copied().enumerate().map(|(i,a)|
        (a,Area { x:x+i as f32*(w+gap), y, w, h:20. })).collect()
}

fn pe_editor_text(batch: &mut HudBatch, atlas: &HudAtlas, a: Area, label: &str, color: u32) {
    let label = fit(atlas,label,(a.w-4.).max(0.));
    let (x,y) = a.centre();
    batch.text(atlas,&label,x - HudBatch::text_width(atlas,&label)/2.,y-4.,color,true);
}

fn pe_overlap(a: Area, b: Area) -> bool {
    let w = ((a.x+a.w).min(b.x+b.w)-a.x.max(b.x)).max(0.);
    let h = ((a.y+a.h).min(b.y+b.h)-a.y.max(b.y)).max(0.);
    w*h > (a.w*a.h).min(b.w*b.h)*0.20
}

fn pe_atomic_write(path: &std::path::Path, value: &str) {
    let tmp = path.with_extension(format!("hpe-{}.tmp", std::process::id()));
    if let Err(e) = std::fs::write(&tmp,value).and_then(|_| std::fs::rename(&tmp,path)) {
        let _ = std::fs::remove_file(&tmp);
        log::warn!("Horizon: could not save touch settings {}: {e}",path.display());
    }
}
