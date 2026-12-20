//! Original Horizon world. Optional local legacy resource input. No JVM or network.
pub mod anvil;
pub mod chunk_window;
pub mod native_session;
pub mod seed_input;
mod ffi;
mod play;
mod resource_ffi;
pub mod resources;
mod storage;
mod valley;
mod wildlife;
use wildlife::{Bird, Marmot};

use serde::{Deserialize, Serialize};
pub use storage::Session;
pub const SIDE: usize = 64;
pub const HEIGHT: usize = 256;
const CHUNKS: usize = SIDE / 16;
const CELLS: usize = SIDE * SIDE * HEIGHT;
pub const MATERIALS: [u8; 8] = [1, 2, 3, 4, 5, 12, 17, 18];

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Pose {
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub yaw: f32,
    pub pitch: f32,
}

#[derive(Debug)]
pub struct World {
    seed: i64,
    blocks: Vec<u8>,
    pose: Pose,
    velocity_y: f32,
    guest: Option<(Pose, f32)>,
    flock: [Bird; 3],
    meadow: Option<[Marmot; 2]>,
}

impl World {
    fn empty(seed: i64) -> Self {
        Self {
            seed,
            blocks: vec![0; CELLS],
            pose: Pose {
                x: 32.5,
                y: 1.0,
                z: 32.5,
                yaw: 0.0,
                pitch: -0.55,
            },
            velocity_y: 0.0,
            guest: None,
            meadow: None,
            flock: [
                Bird::spawn(34.5, 28.5, 0.8),
                Bird::spawn(31.5, 28.5, 1.9),
                Bird::spawn(35.5, 35.5, 2.4),
            ],
        }
    }

    /// Original Horizon hills, a sheltered terrace, woodland and a dry wash.
    pub fn generate(seed: i64) -> Self {
        let mut world = Self::empty(seed);
        let sample = |x: usize, z: usize| {
            let mut s = (seed as u64) ^ (x as u64 * 2357) ^ (z as u64 * 104729);
            s ^= s >> 17;
            s = s.wrapping_mul(0x9e3779b97f4a7c15);
            (s >> 56) as usize
        };
        let valley = valley::Valley::new(sample);
        for z in 0..SIDE {
            for x in 0..SIDE {
                // Integer bilinear interpolation keeps terrain repeatable across targets.
                let a = x / 12;
                let b = z / 12;
                let u = x % 12;
                let v = z % 12;
                let row = |b| (12 - u) * sample(a, b) + u * sample(a + 1, b);
                let ridge = ((12 - v) * row(b) + v * row(b + 1)) / (12 * 12 * 20);
                let terrace = 32usize
                    .abs_diff(x)
                    .max(32usize.abs_diff(z))
                    .saturating_sub(6);
                let top = 24 + ridge.clamp(6usize.saturating_sub(terrace), 6 + terrace);
                let top = valley.top(x, z, top);
                for y in 0..=top {
                    let material = if y == top {
                        if top < 27 {
                            12
                        } else {
                            2
                        }
                    } else if y + 3 >= top {
                        3
                    } else {
                        1
                    };
                    world.put(x, y, z, material);
                }
            }
        }
        for z in (4..SIDE - 4).step_by(7) {
            for x in (4..SIDE - 4).step_by(7) {
                if (x.abs_diff(32) <= 9 && z.abs_diff(32) <= 9)
                    || sample(x, z) < 130
                    || !valley.allows_tree(x, z)
                {
                    continue;
                }
                let y = world.surface(x, z);
                for h in y..y + 4 {
                    world.put(x, h, z, 17);
                }
                for h in y + 3..=y + 5 {
                    let r = if h == y + 5 { 1 } else { 2 };
                    for i in x - r..=x + r {
                        for j in z - r..=z + r {
                            if i.abs_diff(x) + j.abs_diff(z) <= r + 1 && world.get(i, h, j) == 0 {
                                world.put(i, h, j, 18);
                            }
                        }
                    }
                }
            }
        }
        for x in 27..=31 {
            for z in 27..=31 {
                if [27, 31].contains(&x) && [27, 31].contains(&z) {
                    for h in 31..=34 {
                        world.put(x, h, z, 4);
                    }
                }
                world.put(x, 35, z, 5);
            }
        }
        valley.build(&mut world);
        world.pose.y = world.surface(32, 32) as f32;
        world.meadow = Some([
            Marmot::spawn(29.5, 36.5, 0.4),
            Marmot::spawn(35.5, 36.5, 4.1),
        ]);
        world
    }

    pub fn pose(&self) -> Pose {
        self.pose
    }
    pub fn seed(&self) -> i64 {
        self.seed
    }
    fn idx(x: usize, y: usize, z: usize) -> usize {
        x + SIDE * (z + SIDE * y)
    }
    fn get(&self, x: usize, y: usize, z: usize) -> u8 {
        self.blocks[Self::idx(x, y, z)]
    }
    fn put(&mut self, x: usize, y: usize, z: usize, id: u8) {
        self.blocks[Self::idx(x, y, z)] = id
    }
    fn surface(&self, x: usize, z: usize) -> usize {
        (0..HEIGHT)
            .rev()
            .find(|&y| self.get(x, y, z) != 0)
            .map_or(0, |y| y + 1)
    }
    pub fn block(&self, x: i32, y: i32, z: i32) -> Option<u8> {
        let (x, y, z) = (x as usize, y as usize, z as usize);
        (x < SIDE && y < HEIGHT && z < SIDE).then(|| self.get(x, y, z))
    }
}
