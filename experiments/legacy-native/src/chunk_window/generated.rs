//! Original Horizon single-player terrain. A column only depends on its
//! absolute coordinates, seed and generator version. No imported world.
use crate::chunk_window::{Block, ChunkPos, Column, ColumnGenerator};
use std::io;

#[derive(Clone, Copy)]
pub(crate) struct Terrain(pub i64, pub u8);

// Zero selects the immutable Preview 33 terrain. World metadata freezes
// these flags before a single column can be generated or saved.
const FLAT: u8 = 1;
const BUILDINGS: u8 = 2;
const CAVES: u8 = 4;
const BONUS: u8 = 8;
const REVISION_TWO: u8 = 16;

const LIMIT: i32 = 29_999_968;

impl Terrain {
    pub(crate) fn configured(seed: i64, flags: u8) -> Option<Self> {
        let valid = flags == 0
            || (flags & REVISION_TWO != 0
                && flags <= 31
                && flags & (FLAT | CAVES) != (FLAT | CAVES));
        valid.then_some(Terrain(seed, flags))
    }

    fn floor_and_gap(self, x: i32, z: i32) -> (i32, i32) {
        if self.1 != 0 && self.1 & CAVES == 0 {
            return (0, 0);
        }
        (
            30 + self.field(x, z, 21, 4) / 10,
            (12 - (self.field(x, z, 25, 5) - 115).abs()) / 2,
        )
    }
    fn cut(self, x: i32, z: i32, y: i32, top: i32, gap: (i32, i32)) -> bool {
        y > gap.0 && y <= gap.0 + gap.1 && (y + 4 < top || x.abs().max(z.abs()) > 15)
    }
    fn support(self, x: i32, z: i32) -> i32 {
        let top = self.height(x, z);
        if self.1 == 0 {
            return top;
        }
        let gap = self.floor_and_gap(x, z);
        if self.cut(x, z, top, top, gap) {
            gap.0
        } else {
            top
        }
    }

    pub(crate) fn noise(self, x: i32, z: i32, salt: u64) -> u64 {
        let mut n = (self.0 as u64)
            ^ (x as u64).wrapping_mul(0x9e3779b97f4a7c15)
            ^ (z as u64).wrapping_mul(0x2545f4914f6cdd1d)
            ^ salt;
        n ^= n >> 30;
        n = n.wrapping_mul(0xbf58476d1ce4e5b9);
        n ^= n >> 27;
        n.wrapping_mul(0x94d049bb133111eb) ^ (n >> 31)
    }

    fn field(self, x: i32, z: i32, scale: i32, salt: u64) -> i32 {
        let (a, b) = (x.div_euclid(scale), z.div_euclid(scale));
        let (u, v) = (x.rem_euclid(scale), z.rem_euclid(scale));
        let n = |i, j| (self.noise(i, j, salt) >> 56) as i32;
        let row = |j| (scale - u) * n(a, j) + u * n(a + 1, j);
        ((scale - v) * row(b) + v * row(b + 1)) / (scale * scale)
    }

    pub fn height(self, x: i32, z: i32) -> i32 {
        if self.1 & FLAT != 0 {
            return 3;
        }
        let spawn = 61 + self.field(0, 0, 48, 1) / 32;
        let natural = 49 + self.field(x, z, 48, 1) / 10 + self.field(x, z, 13, 2) / 28;
        let ramp = (x.abs().max(z.abs()) - 7).max(0);
        if self.1 == 0 {
            return natural.clamp(spawn - ramp, spawn + ramp);
        }
        // Independent Horizon landscape. Blend rolling highlands and dunes,
        // using the same absolute field on each side of a signed chunk edge.
        let hills = self.field(x, z, 112, 8);
        let high = (hills - 136).max(0);
        let ridge = 120 - (self.field(x, z, 31, 9) - 120).abs();
        let uplift = (high * ridge.max(0)) / 470;
        let dune = (75 - self.field(x, z, 72, 3)).max(0) * self.field(x, z, 9, 10) / 3000;
        (natural + uplift + dune).clamp(spawn - ramp, spawn + ramp)
    }

    // Climate labels are diagnostics for this generator, not Java biome IDs.
    pub fn climate(self, x: i32, z: i32) -> u8 {
        if self.1 & FLAT != 0 {
            return 2;
        }
        match self.field(x, z, 72, 3) {
            0..=66 => 1,
            67..=158 => 2,
            _ => 3,
        }
    }
}

impl ColumnGenerator for Terrain {
    fn generate(&mut self, pos: ChunkPos) -> io::Result<Column> {
        if pos.0.unsigned_abs() > (LIMIT / 16) as u32 + 5
            || pos.1.unsigned_abs() > (LIMIT / 16) as u32 + 5
        {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "outside world border",
            ));
        }
        let (x0, z0) = (pos.0 * 16, pos.1 * 16);
        let mut c = Column::empty();
        let mut put = |x: i32, y: i32, z: i32, id: u16| {
            if (x0..x0 + 16).contains(&x) && (z0..z0 + 16).contains(&z) && (0..256).contains(&y) {
                let i = (x - x0) as usize + 16 * (z - z0) as usize + 256 * y as usize;
                c.0[i] = Block::new(id, 0).unwrap();
            }
        };
        for z in z0..z0 + 16 {
            for x in x0..x0 + 16 {
                let top = self.height(x, z);
                let dry = self.climate(x, z) == 1;
                // A continuous underground channel can emerge in a hillside.
                let gap = self.floor_and_gap(x, z);
                let deep = 7 + self.field(x, z, 27, 11) / 18;
                let depth = (19 - (self.field(x, z, 17, 12) - 138).abs()).max(0) / 3;
                for y in 0..=top {
                    if self.cut(x, z, y, top, gap)
                        || (self.1 & CAVES != 0 && y > deep && y <= deep + depth)
                    {
                        continue;
                    }
                    if y == 0 && self.1 != 0 {
                        put(x, y, z, 7);
                        continue;
                    }
                    let id = if y == top {
                        if dry {
                            12
                        } else {
                            2
                        }
                    } else if y + 3 >= top {
                        if dry {
                            12
                        } else {
                            3
                        }
                    } else {
                        1
                    };
                    put(x, y, z, id);
                }
            }
        }
        if self.1 & BONUS != 0 {
            put(0, self.height(0, -3) + 1, -3, 54);
        }
        if self.1 & FLAT == 0 {
            // Evaluate canopy anchors on both sides of the seam. Generating
            // neighboring columns in reverse order must not change the result.
            for gz in (z0 - 2).div_euclid(8)..=(z0 + 17).div_euclid(8) {
                for gx in (x0 - 2).div_euclid(8)..=(x0 + 17).div_euclid(8) {
                    let n = self.noise(gx, gz, 6);
                    let (x, z) = (
                        gx * 8 + ((n >> 8) & 7) as i32,
                        gz * 8 + ((n >> 13) & 7) as i32,
                    );
                    if x.abs().max(z.abs()) < 12 || n % 4 >= u64::from(self.climate(x, z) - 1) {
                        continue;
                    }
                    let h = self.height(x, z);
                    if self.1 != 0
                        && (self.support(x, z) != h
                            || (-2..=2)
                                .any(|dx| (-2..=2).any(|dz| self.height(x + dx, z + dz) > h + 2)))
                    {
                        continue;
                    }
                    for y in h + 1..=h + 4 {
                        put(x, y, z, 17)
                    }
                    for dx in -2i32..=2 {
                        for dz in -2i32..=2 {
                            if dx.abs() + dz.abs() > 3 {
                                continue;
                            }
                            for dy in 4..=6 {
                                if dy == 4 && dx == 0 && dz == 0
                                    || dy == 6 && dx.abs() + dz.abs() > 1
                                {
                                    continue;
                                }
                                put(x + dx, h + dy, z + dz, 18)
                            }
                        }
                    }
                }
            }
        }
        if self.1 != 0 && self.1 & BUILDINGS == 0 {
            return Ok(c);
        }
        // Occasional roofed lookout on a leveled stone footing.
        for gz in (z0 - 3).div_euclid(64)..=(z0 + 18).div_euclid(64) {
            for gx in (x0 - 3).div_euclid(64)..=(x0 + 18).div_euclid(64) {
                let n = self.noise(gx, gz, 7);
                if n % 3 == 0 {
                    continue;
                }
                let (x, z) = (
                    gx * 64 + 18 + (n % 28) as i32,
                    gz * 64 + 18 + ((n >> 8) % 28) as i32,
                );
                let h = self.height(x, z);
                for dx in -3i32..=3 {
                    for dz in -3i32..=3 {
                        let top = self.height(x + dx, z + dz);
                        for y in self.support(x + dx, z + dz).min(h)..=h {
                            put(x + dx, y, z + dz, 4)
                        }
                        let clear_to = if self.1 == 0 {
                            top.max(h + 3)
                        } else {
                            (top + 7).max(h + 5)
                        };
                        for y in h + 1..=clear_to {
                            put(
                                x + dx,
                                y,
                                z + dz,
                                if dx.abs() == 2 && dz.abs() == 2 && y <= h + 3 {
                                    17
                                } else {
                                    0
                                },
                            )
                        }
                        put(x + dx, h + 4, z + dz, 5)
                    }
                }
            }
        }
        Ok(c)
    }
}
