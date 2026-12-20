//! Native 1.12.2 session boundary. Does not drive the fixed preview world.
use crate::chunk_window::{
    open_private_window, Block, ChunkPos, ChunkWindow, ColumnGenerator, ColumnStore, HEIGHT,
};
use std::{io, path::Path};
pub use crate::play::native::{run_native_frame, NativeEdit, NativeFrame, NativeFrameOutput, NativePlayer};

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Position {
    pub x: f64,
    pub y: f64,
    pub z: f64,
}

impl Position {
    fn column(self) -> io::Result<(i32, i32)> {
        let horizontal = |v: f64| {
            let at = v.floor();
            if !at.is_finite() || !(f64::from(i32::MIN)..=f64::from(i32::MAX)).contains(&at) {
                return Err(io::Error::new(io::ErrorKind::InvalidInput, "position outside chunk coordinates"));
            }
            Ok(at as i32)
        };
        if !self.y.is_finite() || !(0.0..HEIGHT as f64).contains(&self.y) {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "position outside chunk height"));
        }
        Ok((horizontal(self.x)?, horizontal(self.z)?))
    }
}

/// A physics callback must treat None as unavailable/solid, not air.
pub trait BlockAccess {
    fn block(&self, x: i32, y: i32, z: i32) -> Option<Block>;
    fn resident_cells(&self, _pos: ChunkPos) -> Option<&[Block]> { None }
}

impl<S: ColumnStore, G: ColumnGenerator> BlockAccess for ChunkWindow<S, G> {
    fn block(&self, x: i32, y: i32, z: i32) -> Option<Block> {
        ChunkWindow::block(self, x, y, z)
    }
    fn resident_cells(&self, pos: ChunkPos) -> Option<&[Block]> { self.cells(pos) }
}

pub struct NativeWorldSession<S, G> {
    position: Position,
    chunks: ChunkWindow<S, G>,
}

/// Open an isolated native world at a spawn/entry position supplied by the
/// caller. Only changed chunks are durable; player metadata is separate.
pub fn open_native_world<G: ColumnGenerator>(
    app_support: &Path,
    world_id: u64,
    seed: i64,
    radius: u8,
    initial: Position,
    generator: G,
) -> io::Result<NativeWorldSession<impl ColumnStore, G>> {
    let (x, z) = initial.column()?;
    let mut chunks = open_private_window(app_support, world_id, seed, radius, generator)?;
    chunks.follow(x, z)?;
    Ok(NativeWorldSession { position: initial, chunks })
}

impl<S: ColumnStore, G: ColumnGenerator> NativeWorldSession<S, G> {
    pub fn position(&self) -> Position {
        self.position
    }

    pub fn resident_chunks(&self) -> impl Iterator<Item = ChunkPos> + '_ {
        self.chunks.resident_chunks()
    }

    pub fn blocks(&self) -> &dyn BlockAccess {
        &self.chunks
    }

    pub fn put(&mut self, x: i32, y: i32, z: i32, value: Block) -> bool {
        self.chunks.set_block(x, y, z, value)
    }

    /// Commit one ordinary movement step, never a teleport. The caller checks
    /// swept collision against the current window before we move its center.
    /// Radius >= 1 keeps the destination chunk addressable while crossing a
    /// boundary. A refused move or failed load does not publish the position.
    pub fn try_step(
        &mut self,
        candidate: Position,
        can_step: impl FnOnce(Position, Position, &dyn BlockAccess) -> bool,
    ) -> io::Result<bool> {
        if candidate.x.abs()>=29_999_968.0 || candidate.z.abs()>=29_999_968.0 {return Ok(false)}
        let (x, z) = candidate.column()?;
        let old = self.position;
        if (candidate.x - old.x).abs() > 1.0 || (candidate.y - old.y).abs() > 1.0
            || (candidate.z - old.z).abs() > 1.0
        {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "subdivide movement before stepping"));
        }
        if !can_step(old, candidate, self.blocks()) {
            return Ok(false);
        }
        let (old_x, old_z) = old.column()?;
        if ChunkPos::from_block(x, z) != ChunkPos::from_block(old_x, old_z) {
            self.chunks.follow(x, z)?;
        }
        self.position = candidate;
        Ok(true)
    }

    /// Explicitly propagate write failures to the Save caller.
    pub fn save(&mut self) -> io::Result<()> {
        self.chunks.flush()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::chunk_window::Column;
    use std::{fs, path::PathBuf, sync::atomic::{AtomicU64, Ordering}};

    struct Fixture;
    impl ColumnGenerator for Fixture {
        fn generate(&mut self, pos: ChunkPos) -> io::Result<Column> {
            // Fixed fault injection verifies that a failed window transition
            // leaves both the previous position and local edits available.
            if pos.0 == 2 { return Err(io::ErrorKind::InvalidData.into()); }
            Ok(Column::empty())
        }
    }

    struct Temp(PathBuf);
    impl Temp {
        fn new() -> io::Result<Self> {
            static SERIAL: AtomicU64 = AtomicU64::new(0);
            loop {
                let serial = SERIAL.fetch_add(1, Ordering::Relaxed);
                let path = std::env::temp_dir().join(format!("hpe-native-session-{}-{serial}", std::process::id()));
                match fs::create_dir(&path) {
                    Ok(()) => return Ok(Self(path)),
                    Err(err) if err.kind() == io::ErrorKind::AlreadyExists => (),
                    Err(err) => return Err(err),
                }
            }
        }
    }
    impl Drop for Temp {
        fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
    }

    #[test]
    fn native_entry_steps_saves_and_reopens_signed_chunks() -> io::Result<()> {
        let temp = Temp::new()?;
        let start = Position { x: -0.5, y: 64.0, z: -0.5 };
        let next = Position { x: 0.25, ..start };
        let left = Block::new(2049, 15).unwrap();
        let right = Block::new(17, 3).unwrap();
        {
            let mut session = open_native_world(&temp.0, 1, -2, 1, start, Fixture)?;
            assert!(!session.try_step(next, |_, _, _| false)?);
            assert_eq!(session.position(), start);
            assert!(session.put(-1, 200, -1, left));
            assert!(session.try_step(next, |_, to, view| {
                view.block(to.x.floor() as i32, 64, -1) == Some(Block::default())
            })?);
            assert_eq!(session.position(), next);
            assert!(session.put(0, 201, -1, right));
            for x in 1..16 {
                assert!(session.try_step(Position { x: f64::from(x), ..next }, |_, _, _| true)?);
            }
            assert!(session.try_step(Position { x: 16.0, ..next }, |_, _, _| true).is_err());
            assert_eq!(session.position().x, 15.0);
            assert_eq!(session.blocks().block(-1, 200, -1), Some(left));
            session.save()?;
        }
        let reopened = open_native_world(&temp.0, 1, -2, 1, start, Fixture)?;
        assert_eq!(reopened.blocks().block(-1, 200, -1), Some(left));
        assert_eq!(reopened.blocks().block(0, 201, -1), Some(right));
        Ok(())
    }
}

pub mod mesh;
