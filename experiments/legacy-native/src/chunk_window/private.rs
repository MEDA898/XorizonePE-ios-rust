//! Private Horizon 1.12.2 chunk snapshots; never writes Minecraft region files.
use super::{Block, ChunkPos, ChunkWindow, Column, ColumnGenerator, ColumnStore, CELLS};
use std::{
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    path::{Path, PathBuf},
    sync::atomic::{AtomicU64, Ordering},
};

const MAGIC: [u8; 8] = *b"HPE12CH1";
const HEADER_SIZE: usize = 32;
const FILE_SIZE: usize = HEADER_SIZE + CELLS * 2;
static STAGE_COUNTER: AtomicU64 = AtomicU64::new(0);

fn invalid(message: &'static str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message)
}

fn check_directory(path: &Path) -> io::Result<()> {
    if !fs::symlink_metadata(path)?.is_dir() {
        return Err(invalid("expected a private directory, not a symlink"));
    }
    Ok(())
}

fn private_directory(path: &Path) -> io::Result<()> {
    match fs::create_dir(path) {
        Ok(()) => (),
        Err(error) if error.kind() == io::ErrorKind::AlreadyExists => (),
        Err(error) => return Err(error),
    }
    check_directory(path)
}

struct PrivateChunks {
    namespace: PathBuf,
    world_id: u64,
    seed: i64,
}

/// Engine entry point for a native Horizon 1.12.2 world. The caller owns a
/// single writer per world; use a stable, launcher-issued world ID and seed.
/// No old save or vanilla path is accepted by the writer.
pub fn open_private_window<G: ColumnGenerator>(
    app_support: &Path,
    world_id: u64,
    seed: i64,
    radius: u8,
    generator: G,
) -> io::Result<ChunkWindow<impl ColumnStore, G>> {
    if !app_support.is_absolute() || radius == 0 || radius > 4 {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "expected absolute app support and radius 1..=4"));
    }
    check_directory(app_support)?;
    let mut namespace = app_support.to_owned();
    for segment in ["HorizonLegacyChunks", "1.12.2", &format!("{world_id:016x}")] {
        namespace.push(segment);
        private_directory(&namespace)?;
    }
    ChunkWindow::new(radius, PrivateChunks { namespace, world_id, seed }, generator)
}

impl PrivateChunks {
    fn path(&self, pos: ChunkPos) -> PathBuf {
        self.namespace.join(format!("c.{}.{}.hpc", pos.0, pos.1))
    }

    fn header(&self, pos: ChunkPos) -> [u8; HEADER_SIZE] {
        let mut out = [0; HEADER_SIZE];
        out[..8].copy_from_slice(&MAGIC);
        out[8..16].copy_from_slice(&self.world_id.to_le_bytes());
        out[16..24].copy_from_slice(&self.seed.to_le_bytes());
        out[24..28].copy_from_slice(&pos.0.to_le_bytes());
        out[28..32].copy_from_slice(&pos.1.to_le_bytes());
        out
    }

    fn check_namespace(&self) -> io::Result<()> {
        for dir in self.namespace.ancestors().take(3) {
            check_directory(dir)?;
        }
        Ok(())
    }

    fn read_snapshot(&self, path: &Path, pos: ChunkPos) -> io::Result<Option<Column>> {
        let metadata = match fs::symlink_metadata(path) {
            Ok(metadata) => metadata,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(error) => return Err(error),
        };
        if !metadata.is_file() || metadata.len() != FILE_SIZE as u64 {
            return Err(invalid("malformed private chunk"));
        }
        let mut reader = File::open(path)?;
        let mut header = [0; HEADER_SIZE];
        reader.read_exact(&mut header)?;
        if header != self.header(pos) {
            return Err(invalid("private chunk has wrong format, world, seed or coordinates"));
        }
        let mut bytes = vec![0; CELLS * 2];
        reader.read_exact(&mut bytes)?;
        if reader.read(&mut [0])? != 0 {
            return Err(invalid("private chunk grew while reading"));
        }
        let cells = bytes.chunks_exact(2)
            .map(|pair| Block(u16::from_le_bytes([pair[0], pair[1]])))
            .collect::<Vec<_>>().into_boxed_slice();
        Ok(Some(Column(cells)))
    }
}

impl ColumnStore for PrivateChunks {
    fn load(&mut self, pos: ChunkPos) -> io::Result<Option<Column>> {
        self.check_namespace()?;
        self.read_snapshot(&self.path(pos), pos)
    }

    fn save(&mut self, pos: ChunkPos, data: &Column) -> io::Result<()> {
        self.check_namespace()?;
        let path = self.path(pos);
        // Do not replace malformed/foreign files, or follow a destination link.
        self.read_snapshot(&path, pos)?;
        let mut bytes = Vec::with_capacity(FILE_SIZE);
        bytes.extend(self.header(pos));
        for block in data.iter() {
            bytes.extend(block.0.to_le_bytes());
        }
        write_staged(&self.namespace, &path, &bytes)
    }
}

pub(crate) fn write_staged(namespace: &Path, path: &Path, bytes: &[u8]) -> io::Result<()> {
    // Open a unique staging file inside the target directory (same volume).
    // Dead process staging files are ignored on read and never overwritten.
    let (stage, mut file) = loop {
        let serial = STAGE_COUNTER.fetch_add(1, Ordering::Relaxed);
        let name = format!(".stage-{}-{serial}", std::process::id());
        let stage = namespace.join(name);
        match OpenOptions::new().create_new(true).write(true).open(&stage) {
            Ok(file) => break (stage, file),
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(error) => return Err(error),
        }
    };
    let result = (|| {
        file.write_all(bytes)?;
        file.sync_all()?;
        drop(file);
        fs::rename(&stage, path)?;
        #[cfg(unix)]
        File::open(namespace)?.sync_all()?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(stage);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Empty;
    impl ColumnGenerator for Empty {
        fn generate(&mut self, _: ChunkPos) -> io::Result<Column> { Ok(Column::empty()) }
    }

    struct Temp(PathBuf);
    impl Temp {
        fn new() -> Self {
            loop {
                let serial = STAGE_COUNTER.fetch_add(1, Ordering::Relaxed);
                let path = std::env::temp_dir().join(format!("hpe-private-test-{}-{serial}", std::process::id()));
                match fs::create_dir(&path) {
                    Ok(()) => return Self(path),
                    Err(error) if error.kind() == io::ErrorKind::AlreadyExists => continue,
                    Err(error) => panic!("test directory: {error}"),
                }
            }
        }
    }
    impl Drop for Temp {
        fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
    }

    #[test]
    fn reopens_two_signed_chunks_and_keeps_vanilla_file_untouched() -> io::Result<()> {
        let temp_root = Temp::new();
        let other = temp_root.0.join("r.-1.-1.mca");
        fs::write(&other, b"untouched vanilla")?;
        let blocks = [
            (-1, 200, -1, Block::new(2049, 15).unwrap()),
            (0, 201, -1, Block::new(17, 3).unwrap()),
        ];
        {
            let mut active = open_private_window(&temp_root.0, 42, -7, 1, Empty)?;
            active.follow(-1, -1)?;
            for (x,y,z,block) in blocks { assert!(active.set_block(x,y,z,block)); }
            active.follow(100, 100)?; // flush eviction
        }
        {
            let mut reopen = open_private_window(&temp_root.0, 42, -7, 1, Empty)?;
            reopen.follow(0, -1)?;
            for (x,y,z,block) in blocks { assert_eq!(reopen.block(x,y,z), Some(block)); }
            assert!(reopen.set_block(-1, 200, -1, Block::default()));
            reopen.flush()?; // replace existing snapshot
        }
        let mut reopen = open_private_window(&temp_root.0, 42, -7, 1, Empty)?;
        reopen.follow(-1, -1)?;
        assert_eq!(reopen.block(-1, 200, -1), Some(Block::default()));
        assert_eq!(fs::read(other)?, b"untouched vanilla");
        let mut wrong_seed = open_private_window(&temp_root.0, 42, -8, 1, Empty)?;
        assert_eq!(wrong_seed.follow(0, -1).unwrap_err().kind(), io::ErrorKind::InvalidData);
        Ok(())
    }
}
