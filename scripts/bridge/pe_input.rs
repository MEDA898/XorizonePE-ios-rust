#![allow(dead_code)]
// The touch policy is independent of UIKit and winit so it can be exercised
// with synthetic touches before the actual game is built.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Mode {
    #[default]
    Classic,
    TwoTaps,
    Cursor,
    Pad,
}
impl Mode {
    pub fn from_code(code: i32) -> Self {
        match code {
            1 => Self::TwoTaps, 2 => Self::Cursor, 3 => Self::Pad, _ => Self::Classic,
        }
    }
}

pub type Point = (f32, f32);
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase { Down, Move, Up, Cancel }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Direction { Left, Right, Up, Down, Pick, Split }
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Event { Pass, Swallow, Hover(Point), Click(Point, bool) }

#[derive(Clone, Copy, Debug)]
pub struct Bounds { pub width: f32, pub height: f32 }
impl Bounds {
    pub fn clamp(self, p: Point) -> Point {
        let w = self.width.max(1.0) - 1.0;
        let h = self.height.max(1.0) - 1.0;
        (p.0.clamp(0.0, w), p.1.clamp(0.0, h))
    }
}
#[derive(Clone, Copy, Debug)]
pub struct PadKey { pub direction: Direction, pub x: f32, pub y: f32, pub size: f32 }
impl PadKey {
    pub fn contains(self, at: Point) -> bool {
        at.0 >= self.x && at.0 < self.x + self.size && at.1 >= self.y && at.1 < self.y + self.size
    }
}
pub fn pad_keys(x: f32, y: f32, w: f32, h: f32) -> [PadKey; 6] {
    use Direction::*;
    let n: f32 = if w < 260.0 { 14.0 } else { 18.0 };
    let cell = n + 2.0;
    let left = x + 5.0;
    let right = (x + w - n * 2.0 - 8.0).max(left);
    let foot = (y + h - cell * 2.0 - 7.0).max(y);
    let key = |direction, x, y| PadKey { direction, x, y, size:n };
    [
        key(Up, left + cell, foot), key(Left, left, foot + cell),
        key(Down, left + cell, foot + cell), key(Right, left + cell*2.0, foot + cell),
        key(Pick, right + cell, foot + cell), key(Split, right, foot + cell),
    ]
}

#[derive(Clone, Copy)]
struct Held {
    id: u64,
    start: Point,
    last: Point,
    slot: Option<usize>,
    button: Option<Direction>,
    moved: bool,
}
#[derive(Default)]
pub struct InventoryTouch {
    hover_slot: Option<usize>,
    held: Option<Held>,
    cursor: Option<Point>,
}
impl InventoryTouch {
    pub fn clear(&mut self) { *self = Self::default(); }

    // Only the first finger owns a gesture. A second finger can never drop an item.
    #[allow(clippy::too_many_arguments)]
    pub fn input(
        &mut self, mode: Mode, phase: Phase, id: u64, at: Point, slot: Option<usize>,
        carried: bool, pad: Option<Direction>, bounds: Bounds,
    ) -> Event {
        if mode == Mode::Classic { return Event::Pass; }
        if phase != Phase::Down && self.held.is_none() {
            return if mode == Mode::TwoTaps { Event::Pass } else { Event::Swallow };
        }
        let stored = self.cursor.unwrap_or((bounds.width * 0.5, bounds.height * 0.5));
        match phase {
            Phase::Down => {
                if self.held.is_some() { return Event::Swallow; }
                if mode == Mode::TwoTaps && (slot.is_none() || carried) {
                    self.hover_slot = None;
                    return Event::Pass;
                }
                // Outside the pad buttons a user may tap a tab or a recipe directly.
                if mode == Mode::Pad && pad.is_none() && slot.is_none() {
                    return Event::Pass;
                }
                self.held = Some(Held { id, start: at, last: at, slot, button: pad, moved:false });
                if mode == Mode::TwoTaps {
                    Event::Hover(at)
                } else {
                    self.cursor = Some(bounds.clamp(stored));
                    Event::Hover(self.cursor.unwrap())
                }
            }
            Phase::Move => {
                let Some(touch) = self.held.as_mut().filter(|h| h.id == id) else {
                    return Event::Swallow;
                };
                if (at.0 - touch.start.0).abs() + (at.1 - touch.start.1).abs() > 5.0 {
                    touch.moved = true;
                }
                let delta = (at.0 - touch.last.0, at.1 - touch.last.1);
                touch.last = at;
                if mode == Mode::Cursor && touch.moved {
                    let p = bounds.clamp((stored.0 + delta.0, stored.1 + delta.1));
                    self.cursor = Some(p);
                    Event::Hover(p)
                } else { Event::Swallow }
            }
            Phase::Cancel => {
                if self.held.is_some_and(|h| h.id == id) {
                    self.held = None;
                    self.hover_slot = None;
                }
                Event::Swallow
            }
            Phase::Up => {
                let Some(held) = self.held.filter(|h| h.id == id) else { return Event::Swallow };
                self.held = None;
                let drift = (at.0-held.start.0).abs()+(at.1-held.start.1).abs();
                if held.moved || drift > 5.0 {
                    if mode == Mode::TwoTaps { self.hover_slot = None; }
                    return Event::Swallow;
                }
                match mode {
                    Mode::Classic => Event::Pass,
                    Mode::TwoTaps if slot.is_some() && slot == held.slot => {
                        if self.hover_slot == slot {
                            self.hover_slot = None;
                            Event::Click(at, false)
                        } else {
                            self.hover_slot = slot;
                            Event::Hover(at)
                        }
                    }
                    Mode::TwoTaps => { self.hover_slot = None; Event::Swallow }
                    Mode::Cursor => Event::Click(bounds.clamp(stored), false),
                    Mode::Pad => match held.button.filter(|b| Some(*b) == pad) {
                        Some(Direction::Pick) => Event::Click(bounds.clamp(stored), false),
                        Some(Direction::Split) => Event::Click(bounds.clamp(stored), true),
                        Some(d) => {
                            let (x,y) = match d {
                                Direction::Left => (-16.,0.), Direction::Right => (16.,0.),
                                Direction::Up => (0.,-16.), Direction::Down => (0.,16.),
                                _ => (0.,0.),
                            };
                            let p = bounds.clamp((stored.0+x, stored.1+y));
                            self.cursor = Some(p);
                            Event::Hover(p)
                        }
                        None => Event::Swallow,
                    },
                }
            }
        }
    }
}

pub fn gyro_delta(yaw: f64, pitch: f64) -> (f64,f64) {
    fn clean(v:f64) -> f64 {
        if v.is_finite() && v.abs() >= 0.012 { v.clamp(-5.0, 5.0) } else { 0.0 }
    }
    (clean(yaw),clean(pitch))
}

#[cfg(test)]
mod tests {
    use super::*;
    const W: Bounds = Bounds {width:320.,height:240.};
    const P: Point=(150.,105.);
    #[test] fn classic_is_original_handler() {
        let mut s=InventoryTouch::default();
        assert_eq!(s.input(Mode::Classic,Phase::Down,1,P,Some(3),false,None,W), Event::Pass);
    }
    #[test] fn two_taps_preview_then_pick_same_slot_only() {
        let mut s=InventoryTouch::default();
        for (slot, click) in [(3,false),(4,false),(4,true)] {
            assert_eq!(s.input(Mode::TwoTaps,Phase::Down,8,P,Some(slot),false,None,W),Event::Hover(P));
            let out=s.input(Mode::TwoTaps,Phase::Up,8,P,Some(slot),false,None,W);
            assert_eq!(out,if click {Event::Click(P,false)} else {Event::Hover(P)});
        }
        assert_eq!(s.input(Mode::TwoTaps,Phase::Down,9,P,Some(6),true,None,W),Event::Pass);
    }
    #[test] fn cursor_drag_moves_without_picking_then_tap_clicks() {
        let mut s=InventoryTouch::default();
        assert_eq!(s.input(Mode::Cursor,Phase::Down,4,P,None,false,None,W),Event::Hover((160.,120.)));
        assert_eq!(s.input(Mode::Cursor,Phase::Move,4,(165.,103.),None,false,None,W),Event::Hover((175.,118.)));
        assert_eq!(s.input(Mode::Cursor,Phase::Up,4,(165.,103.),None,false,None,W),Event::Swallow);
        s.input(Mode::Cursor,Phase::Down,4,P,None,false,None,W);
        assert_eq!(s.input(Mode::Cursor,Phase::Up,4,P,None,false,None,W),Event::Click((175.,118.),false));
    }
    #[test] fn virtual_pad_has_direction_and_two_mouse_buttons() {
        let mut s=InventoryTouch::default();
        for (pad, expect) in [(Direction::Left,Event::Hover((144.,120.))),
                               (Direction::Pick,Event::Click((144.,120.),false)),
                               (Direction::Split,Event::Click((144.,120.),true))] {
            s.input(Mode::Pad,Phase::Down,4,P,None,false,Some(pad),W);
            assert_eq!(s.input(Mode::Pad,Phase::Up,4,P,None,false,Some(pad),W),expect);
        }
    }
    #[test] fn cancelled_and_second_fingers_do_not_click() {
        let mut s=InventoryTouch::default();
        s.input(Mode::TwoTaps,Phase::Down,4,P,Some(1),false,None,W);
        assert_eq!(s.input(Mode::TwoTaps,Phase::Up,5,P,Some(1),false,None,W),Event::Swallow);
        s.input(Mode::TwoTaps,Phase::Cancel,4,P,Some(1),false,None,W);
        s.input(Mode::TwoTaps,Phase::Down,6,P,Some(1),false,None,W);
        assert_eq!(s.input(Mode::TwoTaps,Phase::Up,6,P,Some(1),false,None,W),Event::Hover(P));
    }
    #[test] fn gyro_sanitizes_sensor_jitter() {
        assert_eq!(gyro_delta(f64::NAN,0.002),(0.,0.));
        assert_eq!(gyro_delta(0.12,-29.),(0.12,-5.));
    }
}
