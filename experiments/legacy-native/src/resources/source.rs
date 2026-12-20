//! Selective local reads. Nothing is ever extracted, evaluated or written.
use super::{Error, Result};
use std::{
    collections::HashSet,
    fs::{self, File},
    io::{self, Read, Seek, SeekFrom},
    path::{Path, PathBuf},
};
use zip::ZipArchive;

const WRAPPER: &str = "resources-1.12.2";
const MANIFEST: &str = "voxel-legacy-resources.json";

enum Storage {
    Folder(PathBuf),
    Archive(Box<ZipArchive<File>>),
}

pub(super) struct Source {
    storage: Storage,
    prefix: String,
    remaining: usize,
    overlay: Option<Box<Source>>,
}

fn valid_name(name: &str) -> bool {
    name.len() <= 512
        && !name.contains(['\\', ':', '\0'])
        && name
            .trim_end_matches('/')
            .split('/')
            .all(|p| !matches!(p, "" | "." | ".."))
}

fn is_material_path(name: &str) -> bool {
    let Some(relative) = name.strip_prefix("assets/minecraft/") else { return false; };
    [("blockstates/", ".json"), ("models/", ".json"), ("textures/", ".png")]
        .into_iter()
        .any(|(prefix, suffix)| relative.strip_prefix(prefix)
            .and_then(|part| part.strip_suffix(suffix))
            .is_some_and(|id| resource(id) == Some(id)))
}

pub(super) fn resource(name: &str) -> Option<&str> {
    let s = name.strip_prefix("minecraft:").unwrap_or(name);
    (s.len() <= 200
        && valid_name(s)
        && !s.ends_with('/')
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"._-/".contains(&b)))
    .then_some(s)
}

fn regular(root: &Path, name: &str) -> Result<Option<PathBuf>> {
    let mut path = root.to_owned();
    let mut parts = name.split('/').peekable();
    while let Some(p) = parts.next() {
        path.push(p);
        match fs::symlink_metadata(&path) {
            Ok(meta)
                if (parts.peek().is_some() && meta.is_dir())
                    || (parts.peek().is_none() && meta.is_file()) => {}
            Ok(_) => return Err(Error::Path),
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(_) => return Err(Error::Read),
        }
    }
    Ok(Some(path))
}

// Limit metadata before allowing the ZIP reader to allocate a directory.
// The adapter accepts classic, single-volume ZIPs only.
fn archive(mut file: File) -> Result<Storage> {
    let length = file.metadata().map_err(|_| Error::Read)?.len();
    if !(22..=768 * 1024 * 1024).contains(&length) {
        return Err(Error::Limit);
    }
    let tail = length.min(65557);
    file.seek(SeekFrom::End(-(tail as i64)))
        .map_err(|_| Error::Read)?;
    let mut buf = vec![0; tail as usize];
    file.read_exact(&mut buf).map_err(|_| Error::Read)?;
    let offset = (0..=buf.len() - 22)
        .rev()
        .find(|&i| {
            buf[i..i + 4] == [80, 75, 5, 6]
                && i + 22 + u16::from_le_bytes([buf[i + 20], buf[i + 21]]) as usize == buf.len()
        })
        .ok_or(Error::Archive)?;
    let end = &buf[offset..];
    let entries = u16::from_le_bytes([end[10], end[11]]) as usize;
    let size = u32::from_le_bytes(end[12..16].try_into().unwrap());
    if end[4..8] != [0; 4]
        || end[8..10] != end[10..12]
        || entries > 64000
        || size > 32 * 1024 * 1024
    {
        return Err(Error::Limit);
    }
    file.rewind().map_err(|_| Error::Read)?;
    let zip = ZipArchive::new(file).map_err(|_| Error::Archive)?;
    if zip.len() != entries {
        return Err(Error::Archive);
    }
    let mut names = HashSet::new();
    for name in zip.file_names() {
        if !valid_name(name) || !names.insert(name.to_ascii_lowercase()) {
            return Err(Error::Path);
        }
    }
    Ok(Storage::Archive(Box::new(zip)))
}

impl Source {
    pub(super) fn open(path: &Path) -> Result<Self> {
        if !path.is_absolute() {
            return Err(Error::Path);
        }
        let meta = fs::symlink_metadata(path).map_err(|_| Error::Read)?;
        let storage = if meta.is_dir() {
            Storage::Folder(path.to_owned())
        } else if meta.is_file() {
            archive(File::open(path).map_err(|_| Error::Read)?)?
        } else {
            return Err(Error::Path);
        };
        let exists = |name: &str| -> Result<bool> {
            match &storage {
                Storage::Folder(root) => Ok(regular(root, name)?.is_some()),
                Storage::Archive(zip) => Ok(zip.index_for_name(name).is_some()),
            }
        };
        let prefix = match (exists(MANIFEST)?, exists(&format!("{WRAPPER}/{MANIFEST}"))?) {
            (true, false) => String::new(),
            (false, true) => format!("{WRAPPER}/"),
            _ => return Err(Error::Manifest),
        };
        let mut source = Self {
            storage,
            prefix,
            remaining: 32 * 1024 * 1024,
            overlay: None,
        };
        let raw = source.read(MANIFEST, 64 * 1024)?.ok_or(Error::Manifest)?;
        #[derive(serde::Deserialize)]
        struct Manifest {
            #[serde(
                alias = "gameVersion",
                alias = "minecraft_version",
                alias = "minecraftVersion"
            )]
            game_version: Option<String>,
            version: Option<serde_json::Value>,
            #[serde(alias = "dataVersion")]
            data_version: i32,
        }
        let meta: Manifest = serde_json::from_slice(&raw).map_err(|_| Error::Manifest)?;
        let v = meta
            .game_version
            .as_deref()
            .or_else(|| meta.version.as_ref()?.as_str());
        if v != Some("1.12.2") || meta.data_version != crate::anvil::VERSION {
            return Err(Error::Version);
        }
        Ok(source)
    }

    pub(super) fn open_texture_overlay(path: &Path) -> Result<Self> {
        if !path.is_absolute() {
            return Err(Error::Path);
        }
        let meta = fs::symlink_metadata(path).map_err(|_| Error::Read)?;
        if !meta.is_file() { return Err(Error::Path); }
        if meta.len() > 128 * 1024 * 1024 { return Err(Error::Limit); }
        let storage = archive(File::open(path).map_err(|_| Error::Read)?)?;
        let Storage::Archive(zip) = &storage else { return Err(Error::Archive); };
        if !zip.file_names().any(is_material_path) { return Err(Error::NoModels); }
        let mut source = Self {
            storage, prefix: String::new(), remaining: 16 * 1024 * 1024, overlay: None,
        };
        let raw = source.read_entry("pack.mcmeta", 64 * 1024)?.ok_or(Error::Manifest)?;
        let raw = raw.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(&raw);
        let meta: serde_json::Value = serde_json::from_slice(raw).map_err(|_| Error::Manifest)?;
        if meta.pointer("/pack/pack_format").and_then(serde_json::Value::as_u64) != Some(3) {
            return Err(Error::Version);
        }
        Ok(source)
    }

    pub(super) fn set_overlay(&mut self, overlay: Source) {
        self.overlay = Some(Box::new(overlay));
    }

    pub(super) fn read(&mut self, relative: &str, limit: usize) -> Result<Option<Vec<u8>>> {
        if is_material_path(relative) {
            if let Some(overlay) = self.overlay.as_mut() {
                if let Some(data) = overlay.read_entry(relative, limit)? {
                    return Ok(Some(data));
                }
            }
        }
        self.read_entry(relative, limit)
    }

    fn read_entry(&mut self, relative: &str, limit: usize) -> Result<Option<Vec<u8>>> {
        if !valid_name(relative) {
            return Err(Error::Path);
        }
        let name = format!("{}{relative}", self.prefix);
        let (input, size): (Box<dyn Read + '_>, u64) = match &mut self.storage {
            Storage::Folder(root) => {
                let Some(path) = regular(root, &name)? else {
                    return Ok(None);
                };
                let file = File::open(path).map_err(|_| Error::Read)?;
                let size = file.metadata().map_err(|_| Error::Read)?.len();
                (Box::new(file), size)
            }
            Storage::Archive(zip) => {
                let Some(idx) = zip.index_for_name(&name) else {
                    return Ok(None);
                };
                let file = zip.by_index(idx).map_err(|_| Error::Archive)?;
                if !file.is_file() || file.is_symlink() {
                    return Err(Error::Path);
                }
                let size = file.size();
                (Box::new(file), size)
            }
        };
        if size > limit.min(self.remaining) as u64 {
            return Err(Error::Limit);
        }
        let mut data = Vec::with_capacity(size as usize);
        input
            .take(size + 1)
            .read_to_end(&mut data)
            .map_err(|_| Error::Read)?;
        if data.len() != size as usize {
            return Err(Error::Read);
        }
        self.remaining -= data.len();
        Ok(Some(data))
    }

    pub(super) fn json(&mut self, relative: &str) -> Result<Option<serde_json::Value>> {
        let cap = if relative == "assets/minecraft/sounds.json" {
            2 * 1024 * 1024
        } else {
            256 * 1024
        };
        Ok(self
            .read(relative, cap)?
            .and_then(|raw| serde_json::from_slice(&raw).ok()))
    }
}
