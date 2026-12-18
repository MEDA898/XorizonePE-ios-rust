use horizon_core::position::{BlockPos, ChunkPos};
use horizon_world::{
    DATA_VERSION,
    chunk::{BlockState, ChunkData, PalettedContainer},
    compression::Compression,
    nbt::{JavaString, Limits, NamedTag, Tag},
    region::{ChunkRecord, RegionFile},
    registry::{BlockRegistry, BlockStateId},
};
use std::io;

fn object<const N: usize>(entries: [(&str, Tag); N]) -> Tag {
    Tag::Compound(entries.into_iter().map(|(key, value)| (key.into(), value)).collect())
}

fn block(name: &str) -> BlockState {
    BlockState { name: name.into(), properties: Default::default() }
}

#[test]
fn original_chunk_survives_block_edit_and_region_reload() -> io::Result<()> {
    // All values are original fixtures; read no game files or downloaded assets.
    let registry = BlockRegistry::from_facts_json(
        br#"{"states":[["air",true,false,"Air","minecraft:air"],["lab_stone",false,false,"Lab Stone","voxel:lab_stone"]],"defaults":{"minecraft:air":0,"voxel:lab_stone":1}}"#.as_slice(),
    )?;
    assert_eq!(registry.default_state("voxel:lab_stone"), Some(BlockStateId(1)));
    let air = block("minecraft:air");
    let stone = block("voxel:lab_stone");
    let palette = PalettedContainer::uniform(air.to_nbt(), 4096, 4)?;
    let root = NamedTag {
        name: JavaString::from(""),
        tag: object([
            ("DataVersion", Tag::Int(DATA_VERSION)),
            ("xPos", Tag::Int(0)),
            ("zPos", Tag::Int(0)),
            ("sections", Tag::List(vec![object([("Y", Tag::Byte(4)), ("block_states", palette.to_nbt())])])),
        ]),
    };
    let mut chunk = ChunkData::new(root)?;
    let changed = BlockPos::new(1, 64, 1);
    let unchanged = BlockPos::new(2, 64, 1);
    assert_eq!(chunk.set_block_data(changed, stone.clone())?, air);
    let record = ChunkRecord::from_nbt(&chunk.into_nbt(), Compression::Zlib, 0, Limits::default())?;

    struct Scratch(std::path::PathBuf);
    impl Drop for Scratch {
        fn drop(&mut self) { let _ = std::fs::remove_dir_all(&self.0); }
    }
    let unique = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos();
    let scratch = Scratch(std::env::temp_dir().join(format!("voxel-chunk-{}-{unique}", std::process::id())));
    std::fs::create_dir(&scratch.0)?;
    let path = scratch.0.join("r.0.0.mca");
    let pos = ChunkPos::new(0, 0);
    {
        let mut region = RegionFile::open_writable(&path, true)?;
        region.write(pos, &record)?;
        region.sync()?;
    }
    let written = RegionFile::open(&path)?.read(pos)?.expect("saved chunk");
    let restored = ChunkData::new(written.nbt(Limits::default())?)?;
    assert_eq!(restored.block(changed)?, Some(stone));
    assert_eq!(restored.block(unchanged)?, Some(air));
    Ok(())
}
