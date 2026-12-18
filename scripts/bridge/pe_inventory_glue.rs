// Inlined into the upstream touch Game impl by scripts/integrate.py.
    fn pe_inventory_open(&self) -> bool {
        self.title.is_none()
            && matches!(self.screen, Screen::Inventory | Screen::Creative)
            && !self.dialog_open()
            && self.pad.mod_browser.is_none()
    }

    fn pe_pad_buttons(&self, b: &HudBatch) -> [super::voxel::pe_input::PadKey; 6] {
        let safe = self.touch_safe(b.width, b.height, b.scale);
        super::voxel::pe_input::pad_keys(safe.x, safe.y, safe.w, safe.h)
    }

    fn pe_inventory_touch(&mut self, touch: &Touch) -> Option<Vec<WindowEvent>> {
        use super::voxel::pe_input::{Bounds, Event, Mode, Phase};
        use winit::{dpi::PhysicalPosition, event::{ElementState, MouseButton}};
        if !self.pe_inventory_open() || self.pad.touch_mouse.finger().is_some() { return None; }
        let mode = super::voxel::inventory_mode();
        if mode == Mode::Classic { return None; }
        let b = self.gui_scale()?;
        let at = (touch.location.x as f32 / b.scale, touch.location.y as f32 / b.scale);
        let slot = self.slot_at(&b, at.0, at.1);
        let key = if mode == Mode::Pad {
            self.pe_pad_buttons(&b).into_iter().find(|k| k.contains(at)).map(|k| k.direction)
        } else { None };
        let phase = match touch.phase {
            TouchPhase::Started => Phase::Down, TouchPhase::Moved => Phase::Move,
            TouchPhase::Ended => Phase::Up, TouchPhase::Cancelled => Phase::Cancel,
        };
        let event = super::voxel::INVENTORY_TOUCH.with_borrow_mut(|state|
            state.input(mode, phase, touch.id, at, slot, self.carried.is_some(), key, Bounds {width:b.width,height:b.height}));
        let moved = |(x,y): (f32,f32)| WindowEvent::CursorMoved {
            device_id: touch.device_id,
            position: PhysicalPosition::new(f64::from(x * b.scale), f64::from(y * b.scale)),
        };
        match event {
            Event::Pass => None,
            Event::Swallow => Some(Vec::new()),
            Event::Hover(p) => Some(vec![moved(p)]),
            Event::Click(p,right) => {
                let button = if right {MouseButton::Right} else {MouseButton::Left};
                let input = |state| WindowEvent::MouseInput {device_id:touch.device_id, state, button};
                Some(vec![moved(p),input(ElementState::Pressed),input(ElementState::Released)])
            }
        }
    }

    pub(super) fn pe_draw_inventory_controls(&self, b: &mut HudBatch) {
        use super::voxel::pe_input::{Direction, Mode};
        if !TOUCH_CONTROLS || !self.pe_inventory_open() { return; }
        let mode = super::voxel::inventory_mode();
        if !matches!(mode, Mode::Pad | Mode::Cursor) { return; }
        let atlas = &self.gui.atlas;
        let (x,y) = self.cursor;
        b.fill(atlas, x-4.0, y-1.0, 9.0, 3.0, 0xee0d_0e13);
        b.fill(atlas, x-1.0, y-4.0, 3.0, 9.0, 0xee0d_0e13);
        b.fill(atlas, x-4.0, y, 9.0, 1.0, 0xffe6_e1ff);
        b.fill(atlas, x, y-4.0, 1.0, 9.0, 0xffe6_e1ff);
        if mode != Mode::Pad { return; }
        for key in self.pe_pad_buttons(b) {
            let label = match key.direction {
                Direction::Left => "<", Direction::Right => ">", Direction::Up => "^",
                Direction::Down => "v", Direction::Pick => "A", Direction::Split => "B",
            };
            let area = Area { x:key.x,y:key.y,w:key.size,h:key.size };
            b.fill(atlas, area.x, area.y, area.w, area.h, 0xcc22_2134);
            outline(b,atlas,area,0xc0ad_9cff);
            let tw=HudBatch::text_width(atlas,label);
            b.text(atlas,label,area.x+(area.w-tw)*0.5,area.y+(area.h-8.0)*0.5,INK,true);
        }
    }

