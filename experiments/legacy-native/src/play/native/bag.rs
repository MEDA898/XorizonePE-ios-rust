//! Native inventory for local Horizon building and gathering. A block change
//! and its item transfer succeed together, including full-container failures.
use super::Block;
use std::collections::BTreeMap;

const MAX_TYPES: usize = 4096;
const MAX_COUNT: u16 = 9999;
const LOG: u16 = 17 << 4;
const PLANK: u16 = 5 << 4;

#[derive(Clone, Default)]
pub(crate) struct Bag {
    initialized: bool,
    limited: bool,
    grants: bool,
    starter: bool,
    items: BTreeMap<u16, u16>,
}

impl Bag {
    pub fn restore(&mut self, flags: u8, pairs: &[u16]) -> bool {
        if self.initialized || flags > 7 || pairs.len() > 2 * MAX_TYPES || pairs.len() % 2 != 0 {
            return false;
        }
        let mut next = Self {
            initialized: true,
            limited: flags & 1 != 0,
            grants: flags & 2 != 0,
            starter: flags & 4 != 0,
            ..Self::default()
        };
        for line in pairs.chunks_exact(2) {
            if line[0] < 16
                || !(1..=MAX_COUNT).contains(&line[1])
                || next.items.insert(line[0], line[1]).is_some()
            {
                return false;
            }
        }
        *self = next;
        true
    }

    pub fn snapshot(&self, out: &mut [u16]) -> Option<usize> {
        let size = 1 + 2 * self.items.len();
        if out.len() < size {
            return None;
        }
        out[0] = u16::from(self.starter);
        for (slot, (&wire, &count)) in out[1..size].chunks_exact_mut(2).zip(&self.items) {
            slot.copy_from_slice(&[wire, count]);
        }
        Some(size)
    }

    fn add(&mut self, key: u16, n: u16) -> Option<()> {
        if key < 16 || (self.items.len() == MAX_TYPES && !self.items.contains_key(&key)) {
            return None;
        }
        let count = self.items.entry(key).or_default();
        if *count > MAX_COUNT - n {
            return None;
        }
        *count += n;
        Some(())
    }

    fn remove(&mut self, key: u16, n: u16) -> Option<()> {
        let count = self.items.get_mut(&key)?;
        *count = count.checked_sub(n)?;
        if *count == 0 {
            self.items.remove(&key);
        }
        Some(())
    }

    // The player commits this candidate only after the actual terrain write.
    pub fn after_edit(&self, mine: bool, pos: [i32; 3], value: Block) -> Option<Self> {
        let mut next = self.clone();
        let (id, data) = value.parts();
        let key = (id << 4) | u16::from(data);
        if mine && self.starter && pos[0] == 0 && pos[2] == -3 && id == 54 {
            next.add(LOG, 4)?;
            next.add(4 << 4, 8)?;
            next.add(PLANK, 8)?;
            next.starter = false;
        } else if self.limited {
            if mine {
                next.add(key, 1)?;
            } else {
                next.remove(key, 1)?;
            }
        }
        Some(next)
    }

    pub fn transform(&mut self, action: u8, target: u16) -> bool {
        if !self.limited {
            return false;
        }
        let mut next = self.clone();
        let result = match (action, target) {
            (1, _) if self.grants => next.add(target, 16),
            (2, PLANK) => next.remove(LOG, 1).and_then(|_| next.add(PLANK, 4)),
            (2, t) if t == 24 << 4 => next.remove(12 << 4, 4).and_then(|_| next.add(t, 1)),
            (2, t) if t == 58 << 4 => next.remove(PLANK, 4).and_then(|_| next.add(t, 1)),
            _ => None,
        };
        if result.is_none() {
            return false;
        }
        *self = next;
        true
    }
}
