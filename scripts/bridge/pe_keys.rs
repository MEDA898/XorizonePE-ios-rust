//! A touch keeps its target until release/cancel, even outside its rectangle.
//! Physical keyboard and HUD sources share a single logical key transition.
use horizon_client_input::touch::Area;
use std::collections::{HashMap, HashSet};
use std::hash::Hash;

pub(super) struct Button<K> {
    pub id: String,
    pub key: K,
    pub label: String,
    x: f32,
    y: f32,
    size: f32,
    pub opacity: f32,
}

impl<K> Button<K> {
    pub fn move_to(&mut self, safe: Area, cx: f32, cy: f32) -> Option<(f32, f32)> {
        if safe.w <= 0. || safe.h <= 0. || !cx.is_finite() || !cy.is_finite() { return None; }
        self.x = ((cx - safe.x) / safe.w).clamp(0., 1.);
        self.y = ((cy - safe.y) / safe.h).clamp(0., 1.);
        Some((self.x, self.y))
    }

    pub fn area(&self, safe: Area) -> Area {
        let side = (30.0 * self.size).min(safe.w).min(safe.h);
        let origin =
            |extent: f32, pos: f32| (extent * pos - side / 2.).clamp(0., (extent - side).max(0.));
        Area {
            x: safe.x + origin(safe.w, self.x),
            y: safe.y + origin(safe.h, self.y),
            w: side,
            h: side,
        }
    }
}

pub(super) fn parse<K>(text: &str, lookup: impl Fn(&str) -> Option<K>) -> Vec<Button<K>> {
    text.lines()
        .filter_map(|line| {
            let fields: Vec<_> = line.split('\t').collect();
            let [id, token, title, x, y, size, opacity, "0"] = fields.as_slice() else {
                return None;
            };
            let allowed = (token.len() == 1 && token.as_bytes()[0].is_ascii_alphanumeric())
                || matches!(*token, "left" | "right" | "up" | "down" | "left.control")
                || token
                    .strip_prefix('f')
                    .and_then(|s| s.parse::<u8>().ok())
                    .is_some_and(|n| (1..=12).contains(&n));
            if !allowed {
                return None;
            }
            let number = |s: &str| s.parse::<f32>().ok().filter(|v| v.is_finite());
            let label = if title.is_empty() {
                match *token {
                    "up" => "↑".into(),
                    "down" => "↓".into(),
                    "left" => "←".into(),
                    "right" => "→".into(),
                    "left.control" => "Ctrl".into(),
                    _ => token.to_uppercase(),
                }
            } else {
                title.chars().take(5).collect()
            };
            Some(Button {
                id: (*id).into(),
                key: lookup(&format!("key.keyboard.{token}"))?,
                label,
                x: number(x)?.clamp(0., 1.),
                y: number(y)?.clamp(0., 1.),
                size: number(size)?.clamp(0.5, 2.5),
                opacity: number(opacity)?.clamp(0.2, 1.),
            })
        })
        .collect()
}

pub(super) fn with_moved_positions(text: &str, moves: &HashMap<String, (f32, f32)>) -> String {
    text.split_inclusive('\n').map(|line| {
        let data = line.strip_suffix('\n').unwrap_or(line);
        let body = data.strip_suffix('\r').unwrap_or(data);
        let fields: Vec<_> = body.split('\t').collect();
        if let [id,key,label,_,_,size,opacity,hidden] = fields.as_slice()
            && let Some(&(x,y)) = moves.get(*id)
        {
            format!("{id}\t{key}\t{label}\t{x}\t{y}\t{size}\t{opacity}\t{hidden}{}", &line[body.len()..])
        } else {
            line.to_owned()
        }
    }).collect()
}

// Native touch identifiers occupy only the lower 64 bits.
pub(super) const DEBUG_ID: u128 = 1 << 64;

pub(super) struct Keys<K> {
    pub buttons: Vec<Button<K>>,
    fingers: HashMap<u128, K>,
    physical: HashSet<K>,
    pub editor: bool,
    pub live_drag: Option<(u64, usize, f32, f32)>,
    pub live_look: Option<(u64, f32, f32)>,
    pub live_moves: HashMap<String, (f32, f32)>,
    pub live_speed_dirty: bool,
}

impl<K> Default for Keys<K> {
    fn default() -> Self {
        Self {
            buttons: vec![],
            fingers: HashMap::new(),
            physical: HashSet::new(),
            editor: false,
            live_drag: None,
            live_look: None,
            live_moves: HashMap::new(),
            live_speed_dirty: false,
        }
    }
}

impl<K: Copy + Hash + Eq> Keys<K> {
    pub fn held(&self, key: K) -> bool {
        self.fingers.values().any(|k| *k == key)
    }
    pub fn owns(&self, id: u128) -> bool {
        self.fingers.contains_key(&id)
    }
    pub fn start(&mut self, id: u128, key: K, already_down: bool) -> bool {
        if self.owns(id) {
            return false;
        }
        let first = !self.held(key);
        if first && already_down {
            self.physical.insert(key);
        }
        self.fingers.insert(id, key);
        first && !already_down
    }
    pub fn physical_event(&mut self, key: K, down: bool) -> bool {
        if !self.held(key) {
            return false;
        }
        if down {
            self.physical.insert(key);
        } else {
            self.physical.remove(&key);
        }
        true
    }
    pub fn end(&mut self, id: u128) -> Option<K> {
        let key = self.fingers.remove(&id)?;
        (!self.held(key) && !self.physical.remove(&key)).then_some(key)
    }
    pub fn clear(&mut self, focus_lost: bool) -> Vec<K> {
        let mut keys: HashSet<_> = self.fingers.drain().map(|(_, k)| k).collect();
        if !focus_lost {
            keys.retain(|k| !self.physical.contains(k));
        }
        self.physical.clear();
        keys.into_iter().collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn move_only_changes_coordinates() {
        let input = "id-1\tr\tЛазер\t0.5\t0.8\t1\t0.8\t0\r\n# untouched\nid-2\tf5\tКам\t0.3\t0.6\t1\t0.78\t1";
        let moved = HashMap::from([("id-1".to_owned(), (0., 1.))]);
        let expected = "id-1\tr\tЛазер\t0\t1\t1\t0.8\t0\r\n# untouched\nid-2\tf5\tКам\t0.3\t0.6\t1\t0.78\t1";
        assert_eq!(with_moved_positions(input, &moved), expected);
    }
    #[test]
    fn two_fingers_and_physical_release_in_either_order() {
        let mut k = Keys::default();
        assert!(k.start(1, 'R', false));
        assert!(!k.start(2, 'R', true));
        assert_eq!(k.end(1), None);
        assert_eq!(k.end(2), Some('R'));
        assert!(k.start(3, 'R', false));
        assert!(k.physical_event('R', true));
        assert_eq!(k.end(3), None);
        assert!(!k.physical_event('R', false));
        assert!(!k.start(4, 'R', true));
        assert!(k.physical_event('R', false));
        assert_eq!(k.end(4), Some('R'));
    }
    #[test]
    fn stock_f3_and_custom_f3_release_once() {
        let mut k = Keys::default();
        assert!(k.start(DEBUG_ID, 3, false));
        assert!(!k.start(u64::MAX.into(), 3, true));
        assert!(k.end(DEBUG_ID).is_none());
        assert_eq!(k.end(u64::MAX.into()), Some(3));
    }
    #[test]
    fn pause_focus_loss_and_late_cancel() {
        let mut k = Keys::default();
        assert!(k.start(1, 'A', false));
        assert!(k.start(2, 'B', false));
        assert!(!k.start(3, 'A', true));
        assert_eq!(k.clear(false).len(), 2);
        assert_eq!(k.end(2), None);
        assert!(!k.start(4, 'A', true));
        assert_eq!(k.clear(true), ['A']);
        assert!(k.clear(true).is_empty());
    }
}
