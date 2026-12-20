//! Connect the legacy pack's numeric ID/metadata table to its cube models.
//! A visual property set that cannot round-trip through metadata is omitted.
use super::{
    model::Models,
    source::{resource, Source},
    Error, MaterialSpec, Pack, Result, TILE_BYTES,
};
use serde::Deserialize;
use std::collections::{BTreeMap, HashMap, HashSet};

#[derive(Deserialize)]
struct Registry {
    schema: u8,
    game_version: String,
    protocol: i32,
    data_version: i32,
    blocks: Vec<Definition>,
}

#[derive(Deserialize)]
struct Definition {
    id: u16,
    name: String,
    default_state_index: usize,
    states: Vec<State>,
    metadata_to_state: [Option<usize>; 16],
}

#[derive(Deserialize)]
struct State {
    properties: BTreeMap<String, String>,
    metadata: u8,
    wire_id: Option<u16>,
}

pub struct Choice {
    pub wire: u16,
    pub title: String,
    pub faces: [u16; 6],
}

pub(super) fn load(
    src: &mut Source,
    models: &mut Models,
    overlay: &mut Option<(Source, Models)>,
    pack: &mut Pack,
) -> Result<()> {
    let Some(raw) = src.read("voxel-legacy-registries.json", 8 * 1024 * 1024)? else {
        return Ok(());
    };
    let reg: Registry = serde_json::from_slice(&raw).map_err(|_| Error::Manifest)?;
    if reg.schema != 1
        || reg.game_version != "1.12.2"
        || reg.protocol != 340
        || reg.data_version != 1343
    {
        return Err(Error::Version);
    }
    if reg.blocks.len() > 4096 {
        return Err(Error::Limit);
    }
    let mut ids = HashSet::new();
    let mut layers = HashMap::<Vec<u8>, u16>::new();
    for block in reg.blocks {
        if block.id > 4095
            || !ids.insert(block.id)
            || block.states.len() > 4096
            || block.default_state_index >= block.states.len()
        {
            return Err(Error::Manifest);
        }
        if block.id == 0 {
            continue;
        }
        let Some(name) = resource(&block.name) else {
            continue;
        };
        for (meta, idx) in block.metadata_to_state.iter().enumerate() {
            let Some(idx) = idx else { continue };
            let row = block.states.get(*idx).ok_or(Error::Manifest)?;
            let wire = (block.id << 4) | meta as u16;
            if row.metadata as usize != meta || row.wire_id != Some(wire) {
                continue;
            }
            if row.properties.len() > 32
                || row
                    .properties
                    .iter()
                    .any(|(k, v)| resource(k).is_none() || resource(v).is_none())
            {
                continue;
            }
            let props = row
                .properties
                .iter()
                .map(|(k, v)| format!("{k}={v}"))
                .collect::<Vec<_>>();
            let title = if props.is_empty() {
                name.to_owned()
            } else {
                format!("{} [{}]", name, props.join(", "))
            };
            if title.len() > 512 {
                continue;
            }
            let variant = row
                .properties
                .get("color")
                .or_else(|| row.properties.get("variant"));
            let named = variant.map(|v| format!("{v}_{name}"));
            let refs = props.iter().map(String::as_str).collect::<Vec<_>>();
            let spec = MaterialSpec {
                // slot_id is never used by the model decoder. The state receives
                // six independent texture indices below.
                slot_id: 0,
                blockstate: named.as_deref().unwrap_or(name),
                properties: &refs,
                fallback_blockstate: named.as_ref().map(|_| name),
                foliage_tint: name == "leaves" || name == "leaves2",
            };
            let plain = models.cube(src, &spec)?;
            let replacement = match overlay.as_mut() {
                Some((merged, cache)) => cache.cube(merged, &spec)?,
                None => None,
            };
            if replacement
                .as_ref()
                .is_some_and(|data| Some(data) != plain.as_ref())
            {
                pack.registry_overlay = true;
            }
            let Some(tiles) = replacement.or(plain) else {
                continue;
            };
            let mut faces = [0; 6];
            for (face, tile) in tiles.chunks_exact(TILE_BYTES).enumerate() {
                faces[face] = if let Some(&slot) = layers.get(tile) {
                    slot
                } else {
                    let slot = pack.pixels.len() / TILE_BYTES;
                    if slot >= 2048 {
                        return Err(Error::Limit);
                    }
                    pack.pixels.extend_from_slice(tile);
                    layers.insert(tile.to_vec(), slot as u16);
                    slot as u16
                }
            }
            pack.catalog.push(Choice { wire, title, faces });
            if pack.catalog.len() > 4096 {
                return Err(Error::Limit);
            }
        }
    }
    if pack.catalog.is_empty() {
        return Err(Error::NoModels);
    }
    pack.catalog.sort_by_key(|v| v.wire);
    Ok(())
}
