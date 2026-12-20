//! Coordinate and bounded residency layer for legacy chunks, independent of worldgen and rendering.
mod private;
pub(crate) mod generated;
pub mod terrain_oracle;
pub use private::open_private_window;
pub(crate) use private::write_staged;

use std::{collections::BTreeMap, io};

pub const EDGE: usize = 16;
pub const HEIGHT: usize = 256;
const CELLS: usize = EDGE * EDGE * HEIGHT;

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct ChunkPos(pub i32, pub i32);

impl ChunkPos {
    pub fn from_block(x: i32, z: i32) -> Self {
        Self(x.div_euclid(16), z.div_euclid(16))
    }

    pub fn region(self) -> (Self, [usize; 2]) {
        (
            Self(self.0.div_euclid(32), self.1.div_euclid(32)),
            [self.0.rem_euclid(32) as usize, self.1.rem_euclid(32) as usize],
        )
    }

    fn square(self, radius: i32) -> impl Iterator<Item = Self> {
        (self.1 - radius..=self.1 + radius)
            .flat_map(move |z| (self.0 - radius..=self.0 + radius).map(move |x| Self(x, z)))
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Block(u16);

impl Block {
    pub fn new(id: u16, metadata: u8) -> Option<Self> {
        (id < 4096 && metadata < 16).then(|| Self((id << 4) | u16::from(metadata)))
    }
    pub fn parts(self) -> (u16, u8) {
        (self.0 >> 4, (self.0 & 15) as u8)
    }
}

pub struct Column(Box<[Block]>);

impl Column {
    pub fn empty() -> Self {
        Self(vec![Block::default(); CELLS].into_boxed_slice())
    }
    pub fn from_fn(mut read: impl FnMut(usize, usize, usize) -> Block) -> Self {
        let mut result = Self::empty();
        for y in 0..HEIGHT {
            for z in 0..EDGE {
                for x in 0..EDGE {
                    result.0[x + EDGE * (z + EDGE * y)] = read(x, y, z);
                }
            }
        }
        result
    }
    fn index(x: i32, y: i32, z: i32) -> Option<usize> {
        if !(0..HEIGHT as i32).contains(&y) {
            return None;
        }
        Some(x.rem_euclid(16) as usize + EDGE * (z.rem_euclid(16) as usize + EDGE * y as usize))
    }
    pub fn iter(&self) -> impl Iterator<Item = Block> + '_ {
        self.0.iter().copied()
    }
}

/// A missing column is distinct from a corrupt or unavailable file. Imported save
/// backends must not fabricate a missing column or write back through this API.
pub trait ColumnStore {
    fn load(&mut self, pos: ChunkPos) -> io::Result<Option<Column>>;
    fn save(&mut self, pos: ChunkPos, data: &Column) -> io::Result<()>;
}

pub trait ColumnGenerator {
    fn generate(&mut self, pos: ChunkPos) -> io::Result<Column>;
}

struct Resident {
    data: Column,
    dirty: bool,
}

pub struct ChunkWindow<S, G> {
    radius: i32,
    center: Option<ChunkPos>,
    loaded: BTreeMap<ChunkPos, Resident>,
    source: S,
    generator: G,
}

impl<S: ColumnStore, G: ColumnGenerator> ChunkWindow<S, G> {
    pub fn new(radius: u8, source: S, generator: G) -> io::Result<Self> {
        if radius == 0 || radius > 4 {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "chunk radius must be 1..=4"));
        }
        Ok(Self {
            radius: i32::from(radius), center: None, loaded: BTreeMap::new(), source, generator,
        })
    }

    /// Update from an absolute coordinate once per player chunk transition.
    /// On load or write error retain the old neighborhood and all unsaved edits.
    pub fn follow(&mut self, x: i32, z: i32) -> io::Result<()> {
        let center = ChunkPos::from_block(x, z);
        if self.center == Some(center) { return Ok(()); }
        let mut incoming = BTreeMap::new();
        for pos in center.square(self.radius) {
            if self.loaded.contains_key(&pos) { continue; }
            let data = match self.source.load(pos)? {
                Some(column) => column,
                None => self.generator.generate(pos)?,
            };
            incoming.insert(pos, Resident {data, dirty: false});
        }
        let radius = self.radius;
        let in_window = |pos: ChunkPos| {
            (pos.0 - center.0).abs() <= radius && (pos.1 - center.1).abs() <= radius
        };
        for (&pos, entry) in &mut self.loaded {
            if entry.dirty && !in_window(pos) {
                self.source.save(pos, &entry.data)?;
                entry.dirty = false;
            }
        }
        self.loaded.retain(|&pos, _| in_window(pos));
        self.loaded.append(&mut incoming);
        self.center = Some(center);
        Ok(())
    }

    pub fn resident_chunks(&self) -> impl Iterator<Item = ChunkPos> + '_ {
        self.loaded.keys().copied()
    }

    pub fn block(&self, x: i32, y: i32, z: i32) -> Option<Block> {
        let i = Column::index(x, y, z)?;
        self.loaded.get(&ChunkPos::from_block(x, z)).map(|entry| entry.data.0[i])
    }

    pub(crate) fn cells(&self, pos: ChunkPos) -> Option<&[Block]> {
        self.loaded.get(&pos).map(|entry| entry.data.0.as_ref())
    }

    pub fn set_block(&mut self, x: i32, y: i32, z: i32, block: Block) -> bool {
        let Some(i) = Column::index(x, y, z) else { return false; };
        let Some(entry) = self.loaded.get_mut(&ChunkPos::from_block(x, z)) else { return false; };
        if block == entry.data.0[i] { return true; }
        entry.data.0[i] = block;
        entry.dirty = true;
        true
    }

    pub fn flush(&mut self) -> io::Result<()> {
        for (&pos, entry) in &mut self.loaded {
            if entry.dirty {
                self.source.save(pos, &entry.data)?;
                entry.dirty = false;
            }
        }
        Ok(())
    }


}

#[cfg(test)]
mod tests {
    use super::*;
    #[derive(Default)]
    struct Mock {
        files: BTreeMap<ChunkPos, Box<[Block]>>,
        prevent_write: bool,
    }
    impl ColumnStore for Mock {
        fn load(&mut self, pos: ChunkPos) -> io::Result<Option<Column>> {
            Ok(self.files.get(&pos).map(|blocks| Column(blocks.clone())))
        }
        fn save(&mut self, pos: ChunkPos, data: &Column) -> io::Result<()> {
            if self.prevent_write { return Err(io::ErrorKind::PermissionDenied.into()); }
            self.files.insert(pos, data.0.clone());
            Ok(())
        }
    }
    struct Empty;
    impl ColumnGenerator for Empty {
        fn generate(&mut self, _: ChunkPos) -> io::Result<Column> { Ok(Column::empty()) }
    }
    #[test]
    fn reopens_edits_on_both_sides_of_negative_boundary() {
        let b1 = Block::new(2049, 15).unwrap();
        let b2 = Block::new(17, 3).unwrap();
        let mut world = ChunkWindow::new(1, Mock::default(), Empty).unwrap();
        world.follow(-1, -1).unwrap();
        assert_eq!(ChunkPos::from_block(-1, -1).region(), (ChunkPos(-1, -1), [31, 31]));
        assert_eq!(ChunkPos::from_block(0, -1).region(), (ChunkPos(0, -1), [0, 31]));
        assert!(world.set_block(-1, 200, -1, b1));
        assert!(world.set_block(0, 201, -1, b2));
        world.follow(100, 100).unwrap();
        assert_eq!(world.loaded.len(), 9);
        assert!(world.block(-1, 200, -1).is_none());
        let mut reopened = ChunkWindow::new(1, world.source, Empty).unwrap();
        reopened.follow(0, -1).unwrap();
        assert_eq!(reopened.block(-1, 200, -1), Some(b1));
        assert_eq!(reopened.block(0, 201, -1), Some(b2));
    }

    #[test]
    fn retains_old_window_and_unsaved_edit_on_write_error() {
        let source = Mock {prevent_write: true, ..Mock::default()};
        let mut world = ChunkWindow::new(1, source, Empty).unwrap();
        world.follow(0, 0).unwrap();
        let b = Block::new(3, 0).unwrap();
        assert!(world.set_block(0, 1, 0, b));
        assert!(world.follow(-100, -100).is_err());
        assert_eq!(world.center, Some(ChunkPos(0, 0)));
        assert_eq!(world.block(0, 1, 0), Some(b));
        assert!(world.loaded[&ChunkPos(0, 0)].dirty);
    }
}
