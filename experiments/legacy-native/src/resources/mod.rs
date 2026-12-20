//! Client-side adapter for a caller-selected, licensed legacy resource set.
mod audio;
mod model;
mod source;
use source::Source;
use std::{collections::HashMap, path::Path};

#[derive(Debug, Clone, Copy, PartialEq)]
#[repr(u8)]
pub enum Error {
    Read = 1,
    Path,
    Archive,
    Limit,
    Manifest,
    Version,
    NoModels,
    Decode,
}
type Result<T> = std::result::Result<T, Error>;
pub const TILE: usize = 32;
pub const TILE_BYTES: usize = TILE * TILE * 4;
/// Slot zero is opaque white for the lab's own untextured geometry.
pub const LAYERS: usize = 1 + 6 * 19;

pub struct Pack {
    pub pixels: Vec<u8>,
    pub materials: u32,
    pub sounds: HashMap<(u8, u8), Vec<u8>>,
}

pub fn slot(id: u8, face: usize) -> usize {
    1 + 6 * id as usize + face
}

impl Pack {
    pub fn load(path: &Path) -> Result<Self> {
        let mut source = Source::open(path)?;
        let mut pack = Pack {
            pixels: vec![255; LAYERS * TILE_BYTES],
            materials: 0,
            sounds: HashMap::new(),
        };
        let mut models = model::Models::default();
        for &id in &crate::MATERIALS {
            if let Some(tiles) = models.cube(&mut source, id)? {
                let start = slot(id, 0) * TILE_BYTES;
                pack.pixels[start..start + tiles.len()].copy_from_slice(&tiles);
                pack.materials |= 1 << id;
            }
        }
        if pack.materials == 0 {
            return Err(Error::NoModels);
        }
        pack.sounds = audio::load(&mut source)?;
        Ok(pack)
    }

    pub fn sound(&self, material: u8, action: u8) -> Option<&[u8]> {
        self.sounds
            .get(&(audio::group(material)?, action))
            .map(Vec::as_slice)
    }
}
