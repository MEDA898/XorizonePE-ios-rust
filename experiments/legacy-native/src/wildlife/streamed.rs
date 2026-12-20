//! Generated Horizon worlds only. Each ground animal has a home column and
//! local coordinates, so absolute positions never lose precision in f32.
use super::{Bird, Habitat, Marmot, Pose, World, TAU};
use crate::{
    chunk_window::{generated::Terrain, write_staged, ChunkPos},
    native_session::{BlockAccess, NativeFrameOutput, Position},
};
use serde::{Deserialize, Serialize};
use std::{
    collections::BTreeMap,
    fs,
    io::{self, Read},
    path::{Path, PathBuf},
};

struct Ground<'a> {
    blocks: &'a dyn BlockAccess,
    home: ChunkPos,
    player: Position,
}

impl Habitat for Ground<'_> {
    fn width(&self) -> f32 {
        16.0
    }
    fn player(&self) -> Pose {
        Pose {
            x: (self.player.x - f64::from(self.home.0 * 16)) as f32,
            y: self.player.y as f32,
            z: (self.player.z - f64::from(self.home.1 * 16)) as f32,
            yaw: 0.,
            pitch: 0.,
        }
    }
    fn block(&self, x: i32, y: i32, z: i32) -> Option<u16> {
        self.blocks
            .block(self.home.0 * 16 + x, y, self.home.1 * 16 + z)
            .map(|b| b.parts().0)
    }
}

#[derive(Clone, Copy, Serialize, Deserialize)]
enum Animal {
    Bird(Bird),
    Marmot(Marmot),
}

impl Animal {
    fn feet(self) -> [f32; 3] {
        match self {
            Self::Bird(b) => [b.x, b.height, b.z],
            Self::Marmot(m) => [m.x, m.height, m.z],
        }
    }

    fn valid(self) -> bool {
        let [x, y, z] = self.feet();
        (0.5..15.5).contains(&x)
            && (0.5..15.5).contains(&z)
            && (1.0..=255.0).contains(&y)
            && match self {
                Self::Bird(b) => b.valid(),
                Self::Marmot(m) => m.valid(),
            }
    }

    fn spawn(seed: i64, ground: &Ground<'_>) -> Option<Self> {
        let home = ground.home;
        let hash = Terrain(seed, 0).noise(home.0, home.1, 109);
        if hash % 4 != 0 && home != ChunkPos(0, 0) {
            return None;
        }
        for i in 0..6 {
            let x = 3 + ((hash >> (i * 6)) % 10) as i32;
            let z = 3 + ((hash >> (i * 6 + 4)) % 10) as i32;
            let top = (1..=254)
                .rev()
                .find(|&y| matches!(ground.block(x,y,z), Some(id) if id > 0));
            let Some(top) = top else {
                continue;
            };
            if !matches!(ground.block(x, top, z), Some(2 | 12))
                || ground.block(x, top + 1, z) != Some(0)
            {
                continue;
            }
            let yaw = (hash >> 48) as f32 * TAU / 65536.;
            let (x, z) = (x as f32 + 0.5, z as f32 + 0.5);
            let height = (top + 1) as f32;
            return Some(if hash & 4 == 0 {
                Self::Bird(Bird {
                    height,
                    ..Bird::spawn(x, z, yaw)
                })
            } else {
                Self::Marmot(Marmot {
                    height,
                    ..Marmot::spawn(x, z, yaw)
                })
            });
        }
        None
    }
}

#[derive(Serialize, Deserialize)]
struct Snapshot {
    version: u8,
    id: u64,
    seed: i64,
    x: i32,
    z: i32,
    animal: Animal,
}

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "invalid animal snapshot")
}

pub(crate) struct Residents {
    directory: PathBuf,
    id: u64,
    seed: i64,
    active: BTreeMap<ChunkPos, (Animal, bool)>,
    loaded: Vec<ChunkPos>,
}

impl Residents {
    pub fn open(root: &Path, id: u64, seed: i64) -> Self {
        let directory = root
            .join("HorizonLegacyChunks/1.12.2")
            .join(format!("{id:016x}"));
        Self {
            directory,
            id,
            seed,
            active: BTreeMap::new(),
            loaded: Vec::new(),
        }
    }

    fn file(&self, pos: ChunkPos) -> PathBuf {
        self.directory.join(format!("a.{}.{}.json", pos.0, pos.1))
    }

    fn read(&self, pos: ChunkPos) -> io::Result<Option<Animal>> {
        for dir in self.directory.ancestors().take(3) {
            if !fs::symlink_metadata(dir)?.is_dir() {
                return Err(invalid());
            }
        }
        let path = self.file(pos);
        let meta = match fs::symlink_metadata(&path) {
            Ok(meta) => meta,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(e) => return Err(e),
        };
        if !meta.is_file() || meta.len() > 1024 {
            return Err(invalid());
        }
        let item: Snapshot = serde_json::from_reader(fs::File::open(path)?.take(1025))?;
        if item.version != 1
            || item.id != self.id
            || item.seed != self.seed
            || ChunkPos(item.x, item.z) != pos
            || !item.animal.valid()
        {
            return Err(invalid());
        }
        Ok(Some(item.animal))
    }

    fn flush(&mut self, home: ChunkPos) -> io::Result<()> {
        let Some(&(animal, true)) = self.active.get(&home) else {
            return Ok(());
        };
        if !animal.valid() {
            return Err(invalid());
        }
        self.read(home)?;
        let item = Snapshot {
            version: 1,
            id: self.id,
            seed: self.seed,
            x: home.0,
            z: home.1,
            animal,
        };
        write_staged(
            &self.directory,
            &self.file(home),
            &serde_json::to_vec(&item)?,
        )?;
        self.active.insert(home, (animal, false));
        Ok(())
    }

    pub fn save(&mut self) -> io::Result<()> {
        for pos in self.active.keys().copied().collect::<Vec<_>>() {
            self.flush(pos)?;
        }
        Ok(())
    }

    pub fn follow(
        &mut self,
        blocks: &dyn BlockAccess,
        frame: &NativeFrameOutput,
    ) -> io::Result<()> {
        let mut incoming = BTreeMap::new();
        for &home in &frame.resident {
            if self.loaded.contains(&home) {
                continue;
            }
            let ground = Ground {
                home,
                blocks,
                player: frame.position,
            };
            if let Some(animal) = self
                .read(home)?
                .or_else(|| Animal::spawn(self.seed, &ground))
            {
                incoming.insert(home, (animal, false));
            }
        }
        let outgoing: Vec<_> = self
            .active
            .keys()
            .filter(|p| !frame.resident.contains(p))
            .copied()
            .collect();
        for &pos in &outgoing {
            self.flush(pos)?;
        }
        for pos in outgoing {
            self.active.remove(&pos);
        }
        self.active.append(&mut incoming);
        self.loaded.clone_from(&frame.resident);
        Ok(())
    }

    pub fn tick(&mut self, blocks: &dyn BlockAccess, p: Position, dt: f64) {
        let dt = dt.min(0.1) as f32;
        if dt <= 0.0 {
            return;
        }
        for (&home, (animal, dirty)) in &mut self.active {
            let ground = Ground {
                blocks,
                home,
                player: p,
            };
            let [x, y, z] = animal.feet();
            let player = ground.player();
            if (player.x - x).hypot(player.z - z) > 25.0 {
                continue;
            }
            // If a player placed a solid block at the animal's feet,
            // move up to the first clear cell, never into unloaded terrain.
            let mut height = y;
            while ground
                .block(x.floor() as i32, height.floor() as i32, z.floor() as i32)
                .is_some_and(|id| id != 0)
                && height < 255.
            {
                height = height.floor() + 1.;
            }
            match animal {
                Animal::Bird(b) => {
                    b.height = height;
                    b.advance(&ground, dt);
                }
                Animal::Marmot(m) => {
                    m.height = height;
                    m.advance(&ground, dt);
                }
            }
            *dirty = true;
        }
    }

    pub fn instances(&self, p: Position, dst: &mut [f32]) -> usize {
        let anchor = ChunkPos::from_block(p.x.floor() as i32, p.z.floor() as i32);
        let mut nearby = Vec::new();
        for (&home, &(animal, _)) in &self.active {
            let [x, _, z] = animal.feet();
            let d = (p.x - f64::from(home.0 * 16) - f64::from(x))
                .hypot(p.z - f64::from(home.1 * 16) - f64::from(z));
            if d <= 25. {
                nearby.push((d, home, animal));
            }
        }
        nearby.sort_by(|a, b| a.0.total_cmp(&b.0));
        let mut flock = Vec::new();
        let mut meadow = Vec::new();
        let mut count = 0;
        for (_, home, animal) in nearby {
            let dx = ((home.0 - anchor.0) * 16) as f32;
            let dz = ((home.1 - anchor.1) * 16) as f32;
            match animal {
                Animal::Bird(mut b) if count + 9 <= 64 => {
                    b.x += dx;
                    b.z += dz;
                    flock.push(b);
                    count += 9;
                }
                Animal::Marmot(mut m) if count + 12 <= 64 => {
                    m.x += dx;
                    m.z += dz;
                    meadow.push(m);
                    count += 12;
                }
                _ => break,
            }
        }
        World::render_animals(&flock, &meadow, None, dst)
    }
}
