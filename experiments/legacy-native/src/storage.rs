//! One private lab world per ID. The immutable level header is published with
//! the first region. All later edits and the camera commit in ONE atomic rename.
use crate::{
    anvil::{self, invalid},
    World,
};
use flate2::{read::GzDecoder, write::GzEncoder, Compression};
use serde::{Deserialize, Serialize};
use std::{
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    path::{Path, PathBuf},
    sync::atomic::{AtomicU64, Ordering},
};

const MAX_REGION: usize = 8 * 1024 * 1024;
static SERIAL: AtomicU64 = AtomicU64::new(0);

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "PascalCase")]
struct Root {
    data: Header,
}
#[derive(Serialize, Deserialize)]
#[serde(rename_all = "PascalCase")]
struct Header {
    #[serde(rename = "version")]
    version: i32,
    data_version: i32,
    level_name: String,
    random_seed: i64,
    spawn_x: i32,
    spawn_y: i32,
    spawn_z: i32,
    #[serde(rename = "generatorName")]
    generator: String,
    game_type: i32,
    initialized: i8,
    horizon_lab: i32,
    horizon_id: i64,
}

fn directory(path: &Path, create: bool) -> io::Result<()> {
    if create {
        match fs::create_dir(path) {
            Err(e) if e.kind() != io::ErrorKind::AlreadyExists => return Err(e),
            _ => {}
        }
    }
    if !fs::symlink_metadata(path)?.is_dir() {
        return Err(invalid("expected private directory"));
    }
    Ok(())
}
fn destination(root: &Path, id: u64, create: bool) -> io::Result<PathBuf> {
    if !root.is_absolute() {
        return Err(invalid("expected absolute application support path"));
    }
    directory(root, false)?;
    let mut path = root.to_path_buf();
    for component in ["HorizonLegacyLab", "1.12.2", "worlds"] {
        path.push(component);
        directory(&path, create)?;
    }
    path.push(format!("{id:016x}"));
    Ok(path)
}
fn read(path: &Path, max: usize) -> io::Result<Vec<u8>> {
    let meta = fs::symlink_metadata(path)?;
    if !meta.is_file() || meta.len() > max as u64 {
        return Err(invalid("invalid world file"));
    }
    let mut data = Vec::new();
    File::open(path)?
        .take(max as u64 + 1)
        .read_to_end(&mut data)?;
    if data.len() > max {
        return Err(invalid("world file grew"));
    }
    Ok(data)
}
fn unique() -> String {
    format!(
        ".stage-{}-{}",
        std::process::id(),
        SERIAL.fetch_add(1, Ordering::Relaxed)
    )
}
fn write_new(path: &Path, data: &[u8]) -> io::Result<()> {
    let mut file = OpenOptions::new().create_new(true).write(true).open(path)?;
    let result = file.write_all(data).and_then(|_| file.sync_all());
    if result.is_err() {
        let _ = fs::remove_file(path);
    }
    result
}
fn read_header(dir: &Path, id: u64) -> io::Result<Header> {
    directory(dir, false)?;
    directory(&dir.join("region"), false)?;
    let compressed = read(&dir.join("level.dat"), 65536)?;
    let mut raw = Vec::new();
    GzDecoder::new(compressed.as_slice())
        .take(65537)
        .read_to_end(&mut raw)?;
    if raw.len() > 65536 {
        return Err(invalid("level header too large"));
    }
    let root: Root = fastnbt::from_bytes(&raw).map_err(invalid)?;
    let h = root.data;
    if h.version != 19133
        || h.data_version != anvil::VERSION
        || h.horizon_lab != 1
        || h.horizon_id != id as i64
        || h.generator != "hpe_lab"
    {
        return Err(invalid("incompatible world header"));
    }
    Ok(h)
}

/// One serial owner, private Application Support root supplied by the host.
pub struct Session {
    root: Option<PathBuf>,
    id: u64,
    saved: Vec<u8>,
    pub world: World,
}
impl Session {
    pub fn create(root: &Path, id: u64, seed: i64) -> io::Result<Self> {
        Self::create_named(root, id, seed, "")
    }

    pub fn title(root: &Path, id: u64) -> io::Result<String> {
        let dir = destination(root, id, false)?;
        Ok(read_header(&dir, id)?.level_name)
    }

    pub fn create_named(root: &Path, id: u64, seed: i64, title: &str) -> io::Result<Self> {
        let title = title.trim();
        if title.chars().count() > 48 || title.chars().any(char::is_control) {
            return Err(invalid("invalid world title"));
        }
        let dir = destination(root, id, true)?;
        if dir.try_exists()? {
            return Err(io::Error::from(io::ErrorKind::AlreadyExists));
        }
        let world = World::generate(seed);
        let saved = anvil::encode(&world, id)?;
        let header = Root {
            data: Header {
                version: 19133,
                data_version: anvil::VERSION,
                level_name: if title.is_empty() {
                    format!("Horizon {id:016x}")
                } else {
                    title.to_owned()
                },
                random_seed: seed,
                spawn_x: 32,
                spawn_y: world.pose().y as i32,
                spawn_z: 32,
                generator: "hpe_lab".into(),
                game_type: 1,
                initialized: 1,
                horizon_lab: 1,
                horizon_id: id as i64,
            },
        };
        let mut gz = GzEncoder::new(Vec::new(), Compression::fast());
        gz.write_all(&fastnbt::to_bytes(&header).map_err(invalid)?)?;
        let level = gz.finish()?;
        let stage = dir.with_file_name(unique());
        fs::create_dir(&stage)?;
        let publish = (|| {
            fs::create_dir(stage.join("region"))?;
            write_new(&stage.join("level.dat"), &level)?;
            write_new(&stage.join("region/r.0.0.mca"), &saved)?;
            if fs::symlink_metadata(&dir).is_ok() {
                return Err(io::Error::from(io::ErrorKind::AlreadyExists));
            }
            fs::rename(&stage, &dir)
        })();
        if let Err(e) = publish {
            let _ = fs::remove_dir_all(&stage);
            return Err(e);
        }
        Ok(Self {
            root: Some(root.to_owned()),
            id,
            saved,
            world,
        })
    }

    pub fn open(root: &Path, id: u64) -> io::Result<Self> {
        let dir = destination(root, id, false)?;
        let h = read_header(&dir, id)?;
        let saved = read(&dir.join("region/r.0.0.mca"), MAX_REGION)?;
        let world = anvil::decode(&saved, id, h.random_seed)?;
        Ok(Self {
            root: Some(root.to_owned()),
            id,
            saved,
            world,
        })
    }

    pub(crate) fn preview(world: World) -> Self {
        Self {
            root: None,
            id: 0,
            saved: Vec::new(),
            world,
        }
    }

    pub(crate) fn is_preview(&self) -> bool {
        self.root.is_none()
    }

    pub fn save(&mut self) -> io::Result<()> {
        let root = self
            .root
            .as_deref()
            .ok_or_else(|| io::Error::new(io::ErrorKind::PermissionDenied, "read-only region"))?;
        let dir = destination(root, self.id, false)?;
        if read_header(&dir, self.id)?.random_seed != self.world.seed() {
            return Err(invalid("world changed"));
        }
        let path = dir.join("region/r.0.0.mca");
        if read(&path, MAX_REGION)? != self.saved {
            return Err(invalid("stale session or external edit"));
        }
        let bytes = anvil::encode(&self.world, self.id)?;
        if bytes.len() > MAX_REGION {
            return Err(invalid("lab capacity exceeded"));
        }
        if bytes == self.saved {
            return Ok(());
        }
        let stage = path.with_file_name(unique());
        write_new(&stage, &bytes)?;
        if let Err(e) = fs::rename(&stage, &path) {
            let _ = fs::remove_file(stage);
            return Err(e);
        }
        self.saved = bytes;
        Ok(())
    }
}
