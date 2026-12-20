//! Client-side adapter for a caller-selected, licensed legacy resource set.
mod audio;
mod title;
mod model;
mod registry;
pub use registry::Choice;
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

/// Caller-provided blockstate identity, independent of atlas slot number.
pub struct MaterialSpec<'a> {
    pub slot_id: u8,
    pub blockstate: &'a str,
    pub properties: &'a [&'a str],
    pub fallback_blockstate: Option<&'a str>,
    pub foliage_tint: bool,
}

/// Checks the archive envelope, root manifest and presence of candidate assets.
pub fn validate_texture_overlay(path: &Path) -> Result<()> {
    Source::open_texture_overlay(path).map(|_| ())
}

pub struct Pack {
    pub title: [Option<title::Art>; 11],
    /// Bits for block slots whose pixels were actually replaced.
    pub overlay_materials: u32,
    pub registry_overlay:bool,
    pub catalog:Vec<Choice>,
    pub pixels: Vec<u8>,
    pub materials: u32,
    pub sounds: HashMap<(u8, u8), Vec<u8>>,
}

pub fn slot(id: u8, face: usize) -> usize {
    1 + 6 * id as usize + face
}

impl Pack {
    pub fn load(path: &Path) -> Result<Self> {
        let materials: Vec<_> = crate::MATERIALS.iter().copied().map(model::default_spec).collect();
        Self::load_with_materials(path, &materials)
    }

    pub fn load_with_texture_overlay(path: &Path, overlay: Option<&Path>) -> Result<Self> {
        let materials: Vec<_> = crate::MATERIALS.iter().copied().map(model::default_spec).collect();
        Self::load_with_materials_and_overlay(path, &materials, overlay)
    }

    /// The current six-face fixed atlas is an ABI constraint, not a game registry.
    pub fn load_with_materials(path: &Path, materials: &[MaterialSpec<'_>]) -> Result<Self> {
        Self::load_with_materials_and_overlay(path, materials, None)
    }

    fn load_with_materials_and_overlay(
        path: &Path, materials: &[MaterialSpec<'_>], overlay: Option<&Path>,
    ) -> Result<Self> {
        let mut seen = 0u32;
        for spec in materials {
            let bit = 1u32.checked_shl(u32::from(spec.slot_id)).ok_or(Error::Limit)?;
            if spec.slot_id == 0 || slot(spec.slot_id, 5) >= LAYERS || seen & bit != 0 {
                return Err(Error::Limit);
            }
            if source::resource(spec.blockstate).is_none()
                || spec.fallback_blockstate.is_some_and(|s| source::resource(s).is_none())
            {
                return Err(Error::Path);
            }
            seen |= bit;
        }
        let mut source = Source::open(path)?;
        let mut overlaid = if let Some(path_overlay) = overlay {
            let overlay = Source::open_texture_overlay(path_overlay)?;
            let mut merged = Source::open(path)?;
            merged.set_overlay(overlay);
            Some((merged, model::Models::default()))
        } else {
            None
        };
        let mut pack = Pack {
            title: std::array::from_fn(|_| None),
            overlay_materials: 0,
            registry_overlay:false,
            catalog:Vec::new(),
            pixels: vec![255; LAYERS * TILE_BYTES],
            materials: 0,
            sounds: HashMap::new(),
        };
        let mut models = model::Models::default();
        for spec in materials {
            let id = spec.slot_id;
            let base_tiles = models.cube(&mut source, spec)?;
            let overlay_tiles = match overlaid.as_mut() {
                Some((merged, merged_models)) => merged_models.cube(merged, spec)?,
                None => None,
            };
            if overlay_tiles.as_ref().is_some_and(|tiles| Some(tiles) != base_tiles.as_ref()) {
                pack.overlay_materials |= 1 << id;
            }
            if let Some(tiles) = overlay_tiles.or(base_tiles) {
                let start = slot(id, 0) * TILE_BYTES;
                pack.pixels[start..start + tiles.len()].copy_from_slice(&tiles);
                pack.materials |= 1 << id;
            }
        }
        registry::load(&mut source,&mut models,&mut overlaid,&mut pack)?;
        if pack.materials == 0 && pack.catalog.is_empty() {
            return Err(Error::NoModels);
        }
        pack.sounds = audio::load(&mut source)?;
        pack.title = title::load(&mut source);
        Ok(pack)
    }

    pub fn sound(&self, material: u8, action: u8) -> Option<&[u8]> {
        self.sounds
            .get(&(audio::group(material)?, action))
            .map(Vec::as_slice)
    }
}

#[cfg(test)]
mod overlay_tests {
    use super::*;
    use std::{fs, io::Write, time::{SystemTime, UNIX_EPOCH}};
    use zip::{write::SimpleFileOptions, ZipWriter};

    fn rgba(r: u8) -> Vec<u8> {
        let mut out = Vec::new();
        {
            let mut enc = png::Encoder::new(&mut out, 1, 1);
            enc.set_color(png::ColorType::Rgba);
            enc.write_header().unwrap().write_image_data(&[r, 12, 24, 255]).unwrap();
        }
        out
    }

    fn zip(path: &Path, format: u8, image: Option<Vec<u8>>) {
        let mut writer = ZipWriter::new(fs::File::create(path).unwrap());
        writer.start_file("pack.mcmeta", SimpleFileOptions::default()).unwrap();
        let data = serde_json::json!({"pack":{"pack_format":format,"description":"fixture"}});
        writer.write_all(data.to_string().as_bytes()).unwrap();
        for (name, data) in [
            ("assets/minecraft/textures/blocks/unreferenced.png", rgba(77)),
            ("assets/minecraft/textures/blocks/stone.png", image.unwrap_or_default()),
        ] {
            if !data.is_empty() {
                writer.start_file(name, SimpleFileOptions::default()).unwrap();
                writer.write_all(&data).unwrap();
            }
        }
        writer.finish().unwrap();
    }

    #[test]
    fn overlay_changes_pixels_and_keeps_base_when_unsupported() {
        let root = std::env::temp_dir().join(format!(
            "hpe-overlay-{}-{}", std::process::id(),
            SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos()
        ));
        let base = root.join("base");
        fs::create_dir_all(&base).unwrap();
        struct Cleanup(std::path::PathBuf);
        impl Drop for Cleanup {
            fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
        }
        let _cleanup = Cleanup(root.clone());
        let put = |name: &str, bytes: &[u8]| {
            let path = base.join(name);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, bytes).unwrap();
        };
        put("voxel-legacy-resources.json",
            br#"{"game_version":"1.12.2","data_version":1343}"#);
        put("assets/minecraft/blockstates/stone.json",
            br#"{"variants":{"variant=stone":{"model":"stone"}}}"#);
        let mut faces = serde_json::Map::new();
        for face in ["east", "west", "up", "down", "south", "north"] {
            faces.insert(face.into(), serde_json::json!({"texture":"#all"}));
        }
        let cube = serde_json::json!({"textures":{"all":"blocks/stone"},"elements":[
            {"from":[0,0,0],"to":[16,16,16],"faces":faces}
        ]});
        put("assets/minecraft/models/block/stone.json", cube.to_string().as_bytes());
        put("assets/minecraft/textures/blocks/stone.png", &rgba(40));

        let pack = root.join("pack.zip");
        let inspect = |overlay| Pack::load_with_texture_overlay(&base, overlay);
        let i = slot(1, 0) * TILE_BYTES;
        assert_eq!(inspect(None).unwrap().pixels[i], 40);

        zip(&pack, 3, Some(rgba(99)));
        assert!(validate_texture_overlay(&pack).is_ok());
        let selected = inspect(Some(&pack)).unwrap();
        assert_eq!((selected.pixels[i], selected.overlay_materials), (99, 1 << 1));

        for input in [None, Some(b"not a PNG".to_vec())] {
            zip(&pack, 3, input);
            let pack = inspect(Some(&pack)).unwrap();
            assert_eq!((pack.pixels[i], pack.overlay_materials), (40, 0));
        }

        zip(&pack, 4, Some(rgba(99)));
        assert!(matches!(inspect(Some(&pack)), Err(Error::Version)));
    }
}
