//! Anvil terrain oracle: replay caller-authorized, existing Java 1.12.2
//! columns. This is not a procedural generator and cannot fill missing chunks.
use super::{ChunkPos, Column, ColumnGenerator, ColumnStore};
use crate::anvil::{ReadOnlyColumns, VERSION};
use fastnbt::DeOpts;
use flate2::read::GzDecoder;
use serde::Deserialize;
use std::{
    fs::{self, File},
    io::{self, Read},
    path::Path,
};

const MAX_LEVEL_DAT: usize = 1024 * 1024;

#[derive(Deserialize)]
struct Metadata {
    #[serde(rename = "Data")]
    data: WorldData,
}

#[derive(Deserialize)]
struct WorldData {
    #[serde(rename = "DataVersion")]
    version: i32,
    #[serde(rename = "RandomSeed")]
    seed: i64,
    #[serde(rename = "generatorName")]
    generator_name: String,
    #[serde(rename = "generatorVersion")]
    generator_version: i32,
    #[serde(rename = "generatorOptions", default)]
    generator_options: String,
}

fn invalid(message: impl std::fmt::Display) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message.to_string())
}

fn check_level(path: &Path, expected_seed: i64) -> io::Result<()> {
    let meta = fs::symlink_metadata(path)?;
    if !meta.is_file() || meta.len() == 0 || meta.len() > MAX_LEVEL_DAT as u64 {
        return Err(invalid("expected a bounded regular level.dat"));
    }
    let file = File::open(path)?;
    let mut decoded = Vec::new();
    GzDecoder::new(file.take(MAX_LEVEL_DAT as u64))
        .take((MAX_LEVEL_DAT + 1) as u64)
        .read_to_end(&mut decoded)?;
    if decoded.len() > MAX_LEVEL_DAT {
        return Err(invalid("level.dat exceeds the decompression limit"));
    }
    let Metadata { data } =
        fastnbt::from_bytes_with_opts(&decoded, DeOpts::new().max_seq_len(4096)).map_err(invalid)?;
    if data.version != VERSION {
        return Err(invalid("terrain snapshot is not from Java 1.12.2 (DataVersion 1343)"));
    }
    if data.seed != expected_seed {
        return Err(invalid("terrain snapshot seed does not match the requested world"));
    }
    if data.generator_name != "default"
        || data.generator_version != 1
        || !data.generator_options.is_empty()
    {
        return Err(invalid("terrain snapshot is not a default Overworld"));
    }
    Ok(())
}

pub struct AnvilTerrainOracle(ReadOnlyColumns);

impl AnvilTerrainOracle {
    /// Source must be an absolute, stable, caller-authorized copy containing
    /// level.dat and the Overworld region directory. Never point at a live
    /// save being written, or at the private output namespace.
    ///
    /// Metadata is a compatibility check, not proof the source is unedited
    /// vanilla terrain. A missing chunk is a hard error, not air or demo land.
    pub fn open(world: &Path, expected_seed: i64) -> io::Result<Self> {
        if !world.is_absolute() || world.canonicalize()? != world || !fs::symlink_metadata(world)?.is_dir() {
            return Err(invalid("expected a canonical, absolute world directory"));
        }
        check_level(&world.join("level.dat"), expected_seed)?;
        Ok(Self(ReadOnlyColumns::new(&world.join("region"))?))
    }
}

impl ColumnGenerator for AnvilTerrainOracle {
    fn generate(&mut self, pos: ChunkPos) -> io::Result<Column> {
        self.0.load(pos)?.ok_or_else(|| {
            io::Error::new(io::ErrorKind::NotFound,
                format!("terrain snapshot has no column at ({}, {})", pos.0, pos.1))
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{anvil, World};
    use flate2::{write::GzEncoder, Compression};
    use std::{io::Write, path::PathBuf, sync::atomic::{AtomicU64, Ordering}};

    struct Scratch(PathBuf);
    impl Drop for Scratch {
        fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
    }

    fn fixture() -> Scratch {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let path = std::env::temp_dir().canonicalize().unwrap().join(format!(
            "hpe-terrain-oracle-test-{}-{}", std::process::id(), NEXT.fetch_add(1, Ordering::Relaxed)));
        fs::create_dir(&path).unwrap();
        let scratch = Scratch(path);
        fs::create_dir(scratch.0.join("region")).unwrap();
        scratch
    }

    fn metadata(dir: &Path, version: i32, seed: i64, generator: &str) {
        use fastnbt::Value::{Compound, Int, Long, String as TagString};
        let world = Compound(std::collections::HashMap::from([
            ("Data".to_owned(), Compound(std::collections::HashMap::from([
                ("DataVersion".to_owned(), Int(version)),
                ("RandomSeed".to_owned(), Long(seed)),
                ("generatorName".to_owned(), TagString(generator.to_owned())),
                ("generatorVersion".to_owned(), Int(1)),
            ]))),
        ]));
        let raw = fastnbt::to_bytes(&world).unwrap();
        let mut gz = GzEncoder::new(File::create(dir.join("level.dat")).unwrap(), Compression::fast());
        gz.write_all(&raw).unwrap();
        gz.finish().unwrap();
    }

    #[test]
    fn replays_exact_readonly_column_and_refuses_unavailable_terrain() {
        let w = fixture();
        let seed = -9_123_456_789;
        metadata(&w.0, VERSION, seed, "default");
        assert!(AnvilTerrainOracle::open(&w.0, seed + 1).is_err());
        let mut oracle = AnvilTerrainOracle::open(&w.0, seed).unwrap();
        assert_eq!(oracle.generate(ChunkPos(-1, 0)).err().unwrap().kind(), io::ErrorKind::NotFound);

        // A synthetic Anvil fixture exercises the live decoder. It does NOT
        // stand in for a golden Java-generated world or claim seed parity.
        let mut source = World::empty(seed);
        source.put(0, 40, 0, 17);
        source.put(15, 73, 15, 18);
        let original = anvil::encode(&source, 42).unwrap();
        let path = w.0.join("region/r.0.0.mca");
        fs::write(&path, &original).unwrap();
        let expected = ReadOnlyColumns::new(&w.0.join("region")).unwrap()
            .load(ChunkPos(0, 0)).unwrap().unwrap();
        let replayed = oracle.generate(ChunkPos(0, 0)).unwrap();
        assert_eq!(replayed.iter().map(|b| b.parts()).collect::<Vec<_>>(),
                   expected.iter().map(|b| b.parts()).collect::<Vec<_>>());
        let occupied = replayed.iter().enumerate().filter_map(|(i, b)| {
            (b.parts().0 != 0).then_some((i, b.parts()))
        }).collect::<Vec<_>>();
        assert_eq!(occupied, vec![(16 * 16 * 40, (17, 0)),
                                  (15 + 16 * (15 + 16 * 73), (18, 0))]);
        assert_eq!(fs::read(path).unwrap(), original);
    }

    #[test]
    fn rejects_other_versions_and_flat_worlds() {
        let w = fixture();
        metadata(&w.0, VERSION + 1, 23, "default");
        assert!(AnvilTerrainOracle::open(&w.0, 23).is_err());
        metadata(&w.0, VERSION, 23, "flat");
        assert!(AnvilTerrainOracle::open(&w.0, 23).is_err());
    }
}
