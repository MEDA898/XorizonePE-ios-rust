// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ludovic Marie and Horizon contributors
// Extracted from the exact pinned Horizon engine crafting.rs; see full MIT notice.

//! Canonical recipe file discovery/merge, extracted without semantic changes from
//! pinned client `crafting::Recipes::sources`; both old Game and isolated probe
//! call the same implementation. No game state, recipe execution or network.
use crate::Result;
use horizon_world::loot::PackOverlay;
use serde_json::Value;
use std::path::Path;

pub fn recipe_id(name: &str) -> String {
    if name.contains(':') {
        name.to_owned()
    } else {
        format!("minecraft:{name}")
    }
}

pub fn sources(root: &Path, overlay: &PackOverlay) -> Result<Vec<(String, Value)>> {
    // Vanilla's recipes by bare name, then content mods' as `<ns>:<name>`.
    let mut sources: Vec<(String, Vec<u8>)> = Vec::new();
    // NeoForge's load conditions: `mod_loaded` asks which mods' data is
    // in this root (`minecraft`, always, and the content mods').
    // `mod_loaded` asks which mods are loaded, not which namespaces
    // they own: a mod that also owns a namespace doesn't make that
    // namespace another mod.
    let mods: Vec<String> = {
        let mut mods = crate::content_namespaces::mod_ids(root);
        if !mods.iter().any(|m| m == "minecraft") {
            mods.push("minecraft".to_owned());
        }
        mods
    };
    for file in &horizon_world::json_folder::read(&root.join("data/minecraft/recipe"))?.files {
        sources.push((file.name.clone(), file.bytes()?.to_vec()));
    }
    for namespace in crate::content_namespaces::namespaces(root) {
        let dir = root.join(format!("data/{namespace}/recipe"));
        if dir.is_dir() {
            for file in &horizon_world::json_folder::read(&dir)?.files {
                sources.push((format!("{namespace}:{}", file.name), file.bytes()?.to_vec()));
            }
        }
    }
    // The world's packs' recipes over the game's own: the top pack's
    // file for each id replaces it (`SimpleJsonResourceReloadListener`
    // sees one resource per id, the resource stack's top).
    for (id, files) in overlay.kind("recipe") {
        let Some((ns, path)) = id.split_once(':') else {
            continue;
        };
        let name = if ns == "minecraft" {
            path.to_owned()
        } else {
            id.to_owned()
        };
        let bytes = PackOverlay::top(files).to_vec();
        match sources.iter_mut().find(|(n, _)| *n == name) {
            Some(slot) => slot.1 = bytes,
            None => sources.push((name, bytes)),
        }
    }
    let filters = crate::recipe_filters::RecipeFilters::load(root, overlay);
    let mut parsed = Vec::with_capacity(sources.len());
    for (name, bytes) in sources {
        // Vanilla's RecipeManager logs a file that does not parse and
        // goes on ("Couldn't parse data file").
        let mut v: Value = match serde_json::from_slice(&bytes) {
            Ok(v) => v,
            Err(e) => {
                log::warn!("Horizon: recipe {name} not loaded: {e}");
                continue;
            }
        };
        // A file whose load conditions don't hold is silently absent,
        // as NeoForge's ICondition leaves it out of the manager.
        if !horizon_world::conditions::conditions_hold(&v, &|id: &str| {
            mods.iter().any(|m| m == id)
        }) {
            continue;
        }
        // The data's recipe filters, over the final set.
        if !filters.apply(&recipe_id(&name), &mut v) {
            continue;
        }
        parsed.push((name, v));
    }
    Ok(parsed)
}
