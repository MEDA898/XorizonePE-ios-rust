//! Narrow, bounded Anvil region I/O. External regions are read-only.
use crate::{Pose, World, CHUNKS, HEIGHT, MATERIALS};
use fastnbt::{ByteArray, DeOpts, IntArray};
use flate2::{
    read::{GzDecoder, ZlibDecoder},
    write::ZlibEncoder,
    Compression,
};
use serde::{Deserialize, Serialize};
use std::io::{self, Read, Seek, SeekFrom, Write};

pub const VERSION: i32 = 1343;
const SECTOR: usize = 4096;
const MAX_NBT: usize = 1024 * 1024;
pub(crate) fn invalid(msg: impl std::fmt::Display) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, msg.to_string())
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "PascalCase")]
struct Section {
    #[serde(rename = "Y")]
    y: i8,
    blocks: ByteArray,
    data: ByteArray,
    #[serde(skip_serializing_if = "Option::is_none")]
    add: Option<ByteArray>,
    block_light: ByteArray,
    sky_light: ByteArray,
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "PascalCase")]
struct Level {
    #[serde(rename = "xPos")]
    x: i32,
    #[serde(rename = "zPos")]
    z: i32,
    sections: Vec<Section>,
    biomes: ByteArray,
    height_map: IntArray,
    terrain_populated: i8,
    light_populated: i8,
    last_update: i64,
    inhabited_time: i64,
    // These are populated only by the lab. Read-only inspection tolerates other entities.
    #[serde(skip_deserializing)]
    entities: Vec<i8>,
    #[serde(skip_deserializing)]
    tile_entities: Vec<i8>,
    #[serde(skip_serializing_if = "Option::is_none")]
    horizon_lab: Option<Stamp>,
}

#[derive(Serialize, Deserialize, PartialEq, Clone, Copy)]
struct Stamp {
    schema: i32,
    id: i64,
    seed: i64,
    pose: Pose,
    birds: [crate::Bird; 3],
    #[serde(default, skip_serializing_if = "Option::is_none")]
    meadow: Option<[crate::Marmot; 2]>,
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "PascalCase")]
pub struct Chunk {
    data_version: i32,
    level: Level,
}

impl Chunk {
    /// Local X and Z, absolute Y. Metadata and the optional upper four ID bits
    /// are packed low nibble first in each pair of cells.
    pub fn block(&self, x: usize, y: usize, z: usize) -> Option<(u16, u8)> {
        if x >= 16 || z >= 16 || y >= HEIGHT {
            return None;
        }
        let Some(section) = self.level.sections.iter().find(|s| s.y as usize == y / 16) else {
            return Some((0, 0));
        };
        let i = x + 16 * (z + 16 * (y % 16));
        let nibble = |a: &ByteArray| ((a[i / 2] as u8) >> ((i % 2) * 4)) & 15;
        let high = section.add.as_ref().map_or(0, nibble);
        Some((
            u16::from(section.blocks[i] as u8) | (u16::from(high) << 8),
            nibble(&section.data),
        ))
    }

    fn decode(bytes: &[u8], x: i32, z: i32) -> io::Result<Self> {
        let chunk: Self = fastnbt::from_bytes_with_opts(bytes, DeOpts::new().max_seq_len(65536))
            .map_err(invalid)?;
        let level = &chunk.level;
        if chunk.data_version != VERSION
            || (level.x, level.z) != (x, z)
            || level.biomes.len() != 256
            || level.height_map.len() != 256
            || level.sections.len() > 16
        {
            return Err(invalid("wrong version, coordinates or column lengths"));
        }
        let mut seen = [false; 16];
        for s in &level.sections {
            let y = s.y as usize;
            if y >= 16
                || seen[y]
                || s.blocks.len() != 4096
                || s.data.len() != 2048
                || s.sky_light.len() != 2048
                || s.block_light.len() != 2048
                || s.add.as_ref().is_some_and(|a| a.len() != 2048)
            {
                return Err(invalid("malformed section"));
            }
            seen[y] = true;
        }
        Ok(chunk)
    }

    fn from_world(w: &World, id: u64, cx: usize, cz: usize) -> Self {
        let mut height = vec![0; 256];
        for i in 0..256 {
            height[i] = w.surface(cx * 16 + i % 16, cz * 16 + i / 16) as i32;
        }
        let mut sections = Vec::new();
        for sy in 0..16 {
            if height.iter().all(|&h| h <= sy * 16) {
                break;
            }
            let mut blocks = vec![0; 4096];
            let mut sky = vec![0; 2048];
            for i in 0..4096 {
                let col = i % 256;
                let y = sy * 16 + (i / 256) as i32;
                blocks[i] = w.get(cx * 16 + i % 16, y as usize, cz * 16 + col / 16) as i8;
                if y >= height[col] {
                    sky[i / 2] |= (15u8 << ((i % 2) * 4)) as i8;
                }
            }
            if blocks.iter().any(|&v| v != 0) {
                sections.push(Section {
                    y: sy as i8,
                    blocks: ByteArray::new(blocks),
                    data: ByteArray::new(vec![0; 2048]),
                    add: None,
                    block_light: ByteArray::new(vec![0; 2048]),
                    sky_light: ByteArray::new(sky),
                });
            }
        }
        Self {
            data_version: VERSION,
            level: Level {
                x: cx as i32,
                z: cz as i32,
                sections,
                height_map: IntArray::new(height),
                biomes: ByteArray::new(vec![1; 256]),
                terrain_populated: 1,
                light_populated: 0,
                last_update: 0,
                inhabited_time: 0,
                entities: Vec::new(),
                tile_entities: Vec::new(),
                horizon_lab: Some(Stamp {
                    schema: 2,
                    id: id as i64,
                    seed: w.seed,
                    pose: w.pose,
                    birds: w.flock,
                    meadow: w.meadow,
                }),
            },
        }
    }
}

fn read_record<R: Read + Seek>(source: &mut R, x: i32, z: i32) -> io::Result<Vec<u8>> {
    let index = x.rem_euclid(32) + z.rem_euclid(32) * 32;
    source.seek(SeekFrom::Start(index as u64 * 4))?;
    let mut entry = [0; 4];
    source.read_exact(&mut entry)?;
    let address = u32::from_be_bytes(entry);
    let start = (address >> 8) as u64;
    let count = (address & 255) as u64;
    if start < 2 || count == 0 || (start + count) * SECTOR as u64 > source.seek(SeekFrom::End(0))? {
        return Err(invalid("missing or out-of-range sector"));
    }
    source.seek(SeekFrom::Start(start * SECTOR as u64))?;
    let mut header = [0; 5];
    source.read_exact(&mut header)?;
    let size = u32::from_be_bytes(header[..4].try_into().unwrap()) as u64;
    if size < 2 || size + 4 > count * SECTOR as u64 {
        return Err(invalid("bad record size"));
    }
    let input = source.take(size - 1);
    let decoder: Box<dyn Read + '_> = match header[4] {
        1 => Box::new(GzDecoder::new(input)),
        2 => Box::new(ZlibDecoder::new(input)),
        _ => return Err(invalid("unsupported compression")),
    };
    let mut output = Vec::new();
    decoder.take(MAX_NBT as u64 + 1).read_to_end(&mut output)?;
    if output.len() > MAX_NBT {
        return Err(invalid("NBT record exceeds lab limit"));
    }
    Ok(output)
}

/// Caller supplies the matching region stream and the absolute chunk coordinates.
pub fn read_chunk<R: Read + Seek>(source: &mut R, x: i32, z: i32) -> io::Result<Chunk> {
    Chunk::decode(&read_record(source, x, z)?, x, z)
}

/// A read-only adapter for caller-selected 1.12.2 Anvil regions. It uses
/// absolute chunk coordinates, preserving numeric block IDs and metadata.
pub struct ReadOnlyColumns(std::path::PathBuf);

impl ReadOnlyColumns {
    pub fn new(region_directory: &std::path::Path) -> io::Result<Self> {
        if !region_directory.is_absolute()
            || !std::fs::symlink_metadata(region_directory)?.is_dir()
        {
            return Err(invalid("expected an absolute region directory"));
        }
        Ok(Self(region_directory.to_owned()))
    }
}

impl crate::chunk_window::ColumnStore for ReadOnlyColumns {
    fn load(
        &mut self,
        pos: crate::chunk_window::ChunkPos,
    ) -> io::Result<Option<crate::chunk_window::Column>> {
        use crate::chunk_window::{Block, Column};
        if !std::fs::symlink_metadata(&self.0)?.is_dir() {
            return Err(invalid("region directory changed"));
        }
        let (region, [x, z]) = pos.region();
        let path = self.0.join(format!("r.{}.{}.mca", region.0, region.1));
        let meta = match std::fs::symlink_metadata(&path) {
            Ok(meta) => meta,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(error) => return Err(error),
        };
        if !meta.is_file() || meta.len() < 8192 || meta.len() % SECTOR as u64 != 0
            || meta.len() > 256 * 1024 * 1024
        {
            return Err(invalid("invalid region"));
        }
        let mut file = std::fs::File::open(path)?;
        file.seek(SeekFrom::Start(((x + z * 32) * 4) as u64))?;
        let mut location = [0; 4];
        file.read_exact(&mut location)?;
        if location == [0; 4] {
            return Ok(None);
        }
        let chunk = read_chunk(&mut file, pos.0, pos.1)?;
        Ok(Some(Column::from_fn(|x, y, z| {
            let (id, metadata) = chunk.block(x, y, z).expect("known chunk coordinates");
            Block::new(id, metadata).expect("validated section nibbles")
        })))
    }

    fn save(
        &mut self,
        _: crate::chunk_window::ChunkPos,
        _: &crate::chunk_window::Column,
    ) -> io::Result<()> {
        Err(io::Error::new(io::ErrorKind::PermissionDenied, "imported Anvil is read-only"))
    }
}

/// Read one contiguous 4x4 window of a caller-selected 1343 region. The
/// region name supplies the coordinate base. The private writer never sees
/// the input path, foreign tags or the preview-only material.
pub(crate) struct Preview {
    pub world: World,
    pub first: [i32; 2],
    pub substitutions: u32,
}

pub(crate) const UNMAPPED: u8 = 31;

pub(crate) fn preview(path: &std::path::Path) -> io::Result<Preview> {
    use std::fs::{self, File};
    if !path.is_absolute() || !fs::symlink_metadata(path)?.is_file() {
        return Err(invalid("expected an absolute regular file"));
    }
    let name = path
        .file_name()
        .and_then(|s| s.to_str())
        .ok_or_else(|| invalid("region name"))?;
    let parse = |s: &str| {
        s.parse::<i32>()
            .ok()
            .and_then(|v| v.checked_mul(32))
            .ok_or_else(|| invalid("region coordinate"))
    };
    let parts: Vec<_> = name.split('.').collect();
    if parts.len() != 4 || parts[0] != "r" || parts[3] != "mca" {
        return Err(invalid("expected r.x.z.mca"));
    }
    let base = [parse(parts[1])?, parse(parts[2])?];
    let mut file = File::open(path)?;
    let size = file.metadata()?.len();
    if size < 8192 || size % SECTOR as u64 != 0 || size > 256 * 1024 * 1024 {
        return Err(invalid("region size"));
    }
    let mut table = [0; SECTOR];
    file.read_exact(&mut table)?;
    let mut allocated = [false; 1024];
    let mut ranges = Vec::new();
    for (i, entry) in table.chunks_exact(4).enumerate() {
        let address = u32::from_be_bytes(entry.try_into().unwrap());
        if address == 0 {
            continue;
        }
        let start = (address >> 8) as u64;
        let end = start + (address & 255) as u64;
        if start < 2 || start == end || end * SECTOR as u64 > size {
            return Err(invalid("region address"));
        }
        allocated[i] = true;
        ranges.push((start, end));
    }
    ranges.sort_unstable();
    if ranges.windows(2).any(|pair| pair[0].1 > pair[1].0) {
        return Err(invalid("overlapping region sectors"));
    }
    let windows = (0..=32 - CHUNKS).flat_map(|z| (0..=32 - CHUNKS).map(move |x| (x, z)));
    let (left, top) = windows
        .filter(|&(x, z)| {
            (0..CHUNKS).all(|dz| (0..CHUNKS).all(|dx| allocated[(z + dz) * 32 + x + dx]))
        })
        .min_by_key(|(x, z)| x.abs_diff(14) + z.abs_diff(14))
        .ok_or_else(|| invalid("no complete 4x4 window"))?;
    let first = [base[0] + left as i32, base[1] + top as i32];
    let mut world = World::empty(0);
    let mut substitutions = 0;
    for z in 0..CHUNKS {
        for x in 0..CHUNKS {
            let chunk = read_chunk(&mut file, first[0] + x as i32, first[1] + z as i32)?;
            for section in &chunk.level.sections {
                for i in 0..4096 {
                    let y = section.y as usize * 16 + i / 256;
                    let (id, data) = chunk
                        .block(i % 16, y, i / 16 % 16)
                        .ok_or_else(|| invalid("invalid cell"))?;
                    if id == 0 {
                        continue;
                    }
                    // Preserve the distinction between unknown solids and
                    // texture-mapped blocks. Never silently reinterpret Add.
                    let value = if id <= u8::MAX as u16
                        && MATERIALS.contains(&(id as u8))
                        && (data == 0 || (id == 18 && data & 3 == 0))
                    {
                        id as u8
                    } else {
                        substitutions += 1;
                        UNMAPPED
                    };
                    world.put(x * 16 + i % 16, y, z * 16 + i / 16 % 16, value);
                }
            }
        }
    }
    let (x, z, h) = (0..crate::SIDE)
        .flat_map(|z| (0..crate::SIDE).map(move |x| (x, z)))
        .filter_map(|(x, z)| {
            let h = world.surface(x, z);
            (h > 0 && h + 2 <= HEIGHT).then_some((x, z, h))
        })
        .min_by_key(|(x, z, _)| x.abs_diff(32) + z.abs_diff(32))
        .ok_or_else(|| invalid("no walkable surface"))?;
    world.pose.x = x as f32 + 0.5;
    world.pose.z = z as f32 + 0.5;
    world.pose.y = h as f32;
    if !world.valid_pose() {
        return Err(invalid("preview spawn"));
    }
    Ok(Preview {
        world,
        first,
        substitutions,
    })
}

pub(crate) fn encode(w: &World, id: u64) -> io::Result<Vec<u8>> {
    let mut out = vec![0u8; 2 * SECTOR];
    for z in 0..CHUNKS {
        for x in 0..CHUNKS {
            let raw = fastnbt::to_bytes(&Chunk::from_world(w, id, x, z)).map_err(invalid)?;
            let mut encoder = ZlibEncoder::new(Vec::new(), Compression::fast());
            encoder.write_all(&raw)?;
            let data = encoder.finish()?;
            let count = (data.len() + 5).div_ceil(SECTOR);
            if count > 255 {
                return Err(invalid("record too large"));
            }
            let start = out.len() / SECTOR;
            let offset = (x + 32 * z) * 4;
            out[offset..offset + 4]
                .copy_from_slice(&(((start as u32) << 8) | count as u32).to_be_bytes());
            out.extend_from_slice(&((data.len() + 1) as u32).to_be_bytes());
            out.push(2);
            out.extend_from_slice(&data);
            out.resize((start + count) * SECTOR, 0);
        }
    }
    Ok(out)
}

pub(crate) fn decode(bytes: &[u8], id: u64, seed: i64) -> io::Result<World> {
    if bytes.len() < 2 * SECTOR || bytes.len() % SECTOR != 0 {
        return Err(invalid("incomplete region"));
    }
    for i in 0..1024 {
        if (i % 32 >= CHUNKS || i / 32 >= CHUNKS) && bytes[i * 4..i * 4 + 4] != [0; 4] {
            return Err(invalid("foreign chunks in lab region"));
        }
    }
    let mut c = io::Cursor::new(bytes);
    let mut w = World::empty(seed);
    for z in 0..CHUNKS {
        for x in 0..CHUNKS {
            let raw = read_record(&mut c, x as i32, z as i32)?;
            let chunk = Chunk::decode(&raw, x as i32, z as i32)?;
            let stamp = chunk
                .level
                .horizon_lab
                .ok_or_else(|| invalid("foreign world"))?;
            if x == 0 && z == 0 {
                w.pose = stamp.pose;
                w.flock = stamp.birds;
                w.meadow = stamp.meadow;
                if !w.meadow.iter().flatten().all(|m| m.valid()) {
                    return Err(invalid("invalid grazing animal"));
                }
                if !w.flock.iter().all(|b| b.valid()) {
                    return Err(invalid("invalid wildlife"));
                }
            }
            if stamp
                != (Stamp {
                    schema: 2,
                    id: id as i64,
                    seed,
                    pose: w.pose,
                    birds: w.flock,
                    meadow: w.meadow,
                })
            {
                return Err(invalid("mixed or unsupported world"));
            }
            for s in &chunk.level.sections {
                for (i, &id) in s.blocks.iter().enumerate() {
                    if id != 0 && !MATERIALS.contains(&(id as u8)) {
                        return Err(invalid("unsupported block"));
                    }
                    w.put(
                        x * 16 + i % 16,
                        s.y as usize * 16 + i / 256,
                        z * 16 + i / 16 % 16,
                        id as u8,
                    );
                }
            }
            // Never allow saving a foreign or extended chunk as a simpler lab record.
            if fastnbt::to_bytes(&Chunk::from_world(&w, id, x, z)).map_err(invalid)? != raw {
                return Err(invalid("modified lab schema or foreign tags"));
            }
        }
    }
    if !w.valid_pose() {
        return Err(invalid("invalid player position"));
    }
    Ok(w)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn metadata_add_negative_coordinates_and_invalid_sections() {
        let mut data = Chunk::from_world(&World::generate(2), 5, 0, 0);
        data.level.x = -1;
        data.level.z = -33;
        let s = &mut data.level.sections[0];
        s.blocks[0] = -1;
        s.blocks[1] = -128;
        s.data[0] = 0x71;
        let mut add = vec![0; 2048];
        add[0] = 0x32;
        s.add = Some(ByteArray::new(add));
        let bytes = fastnbt::to_bytes(&data).unwrap();
        let mut r = fastanvil::Region::create(io::Cursor::new(Vec::new())).unwrap();
        r.write_chunk(31, 31, &bytes).unwrap();
        let mut stream = r.into_inner().unwrap();
        let decoded = read_chunk(&mut stream, -1, -33).unwrap();
        assert_eq!(decoded.block(0, 0, 0), Some((0x2ff, 1)));
        assert_eq!(decoded.block(1, 0, 0), Some((0x380, 7)));
        assert_eq!(decoded.block(1, 255, 1), Some((0, 0)));
        assert_eq!(decoded.block(1, 256, 1), None);
        assert!(read_chunk(&mut stream, 31, 31).is_err());
        data.data_version = 5023;
        assert!(Chunk::decode(&fastnbt::to_bytes(&data).unwrap(), -1, -33).is_err());
        data.data_version = VERSION;
        data.level.sections[1].y = 0;
        assert!(Chunk::decode(&fastnbt::to_bytes(&data).unwrap(), -1, -33).is_err());
        data.level.sections[1].y = 1;
        data.level.sections[0].data = ByteArray::new(vec![0; 2047]);
        assert!(Chunk::decode(&fastnbt::to_bytes(&data).unwrap(), -1, -33).is_err());
    }
    #[test]
    fn record_and_inflation_limits() {
        let mut r = fastanvil::Region::create(io::Cursor::new(Vec::new())).unwrap();
        r.write_chunk(0, 0, &vec![0; MAX_NBT + 1]).unwrap();
        let mut input = r.into_inner().unwrap();
        let err = read_record(&mut input, 0, 0).unwrap_err();
        assert!(err.to_string().contains("exceeds"));
        input.get_mut()[8192..8196].copy_from_slice(&u32::MAX.to_be_bytes());
        assert!(read_record(&mut input, 0, 0).is_err());
    }
}
