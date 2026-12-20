//! Original passive-land-mob pilot for the separate Java 1.12.2 mode.
//! Entity names are compatibility identifiers. Spawn frequencies, supported
//! biomes, pack size and conservative minimum light are PE pilot rules,
//! not a reproduction of Java's original RNG, creature cap, or biome table.
//! Call only during authoritative population of a newly materialized chunk;
//! store even an empty population, and never regenerate loaded populations.

const SCHEMA: u8 = 1;
const MAX_GROUP: usize = 4;
const RECORD: usize = 19;
const TRIALS: u64 = 10;

/// Trial frequency and light are explicit integration inputs, not vanilla constants.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SheepPolicy {
    pub min_light: u8,
    /// Attempt this chunk once per N deterministic candidates. Zero disables.
    pub one_in_chunks: u8,
}

#[repr(u8)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Animal { Sheep = 1, Pig = 2, Chicken = 3, Cow = 4 }

impl Animal {
    pub fn resource_id(self) -> &'static str {
        match self {
            Self::Sheep => "minecraft:sheep",
            Self::Pig => "minecraft:pig",
            Self::Chicken => "minecraft:chicken",
            Self::Cow => "minecraft:cow",
        }
    }

    fn from_byte(tag: u8) -> Option<Self> {
        match tag {
            1 => Some(Self::Sheep), 2 => Some(Self::Pig),
            3 => Some(Self::Chicken), 4 => Some(Self::Cow), _ => None,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Biome { Plains, Forest, Unsupported }

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Site {
    pub feet_y: u16,
    pub biome: Biome,
    pub light: u8,
    pub grass_support: bool,
    pub two_clear_blocks: bool,
    pub occupied: bool,
}

impl Site {
    fn eligible(self, min_light: u8) -> bool {
        self.biome == Biome::Plains
            && (1..=254).contains(&self.feet_y)
            && (min_light..=15).contains(&self.light)
            && self.grass_support && self.two_clear_blocks && !self.occupied
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct AnimalRecord {
    pub id: u64,
    pub species: Animal,
    pub x: i32,
    pub feet_y: u16,
    pub z: i32,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Population(Vec<AnimalRecord>);

impl Population {
    pub fn animals(&self) -> &[AnimalRecord] { &self.0 }

    /// The caller loads the stored population first. Keep an empty encoded
    /// value to distinguish a populated-and-empty chunk from an unseen chunk.
    /// This is a private PE format, not a Java Anvil Entity tag codec.
    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(2 + RECORD * self.0.len());
        out.extend([SCHEMA, self.0.len() as u8]);
        for a in &self.0 {
            out.extend(a.id.to_le_bytes());
            out.push(a.species as u8);
            out.extend(a.x.to_le_bytes());
            out.extend(a.feet_y.to_le_bytes());
            out.extend(a.z.to_le_bytes());
        }
        out
    }

    pub fn decode(bytes: &[u8], chunk_x: i32, chunk_z: i32) -> Option<Self> {
        let (&schema, body) = bytes.split_first()?;
        let (&count, body) = body.split_first()?;
        let count = usize::from(count);
        if schema != SCHEMA || count > MAX_GROUP || body.len() != count * RECORD {
            return None;
        }
        let mut out = Vec::<AnimalRecord>::with_capacity(count);
        for row in body.chunks_exact(RECORD) {
            let item = AnimalRecord {
                id: u64::from_le_bytes(row[..8].try_into().ok()?),
                species: Animal::from_byte(row[8])?,
                x: i32::from_le_bytes(row[9..13].try_into().ok()?),
                feet_y: u16::from_le_bytes(row[13..15].try_into().ok()?),
                z: i32::from_le_bytes(row[15..19].try_into().ok()?),
            };
            if item.id == 0 || !(1..=254).contains(&item.feet_y)
                || item.x.div_euclid(16) != chunk_x || item.z.div_euclid(16) != chunk_z
                || out.iter().any(|a| a.id == item.id || (a.x, a.z) == (item.x, item.z)) {
                return None;
            }
            out.push(item);
        }
        Some(Self(out))
    }
}

/// Pure independent pilot. Missing or incompletely sampled columns must
/// return None, never default to grass/daylight. Callers must defer creating
/// a population marker until terrain and light for the whole chunk are ready.
pub fn seed_chunk(seed: u64, chunk_x: i32, chunk_z: i32, policy: SheepPolicy,
                  mut site: impl FnMut(i32, i32) -> Option<Site>) -> Option<Population> {
    let (Some(base_x), Some(base_z)) = (chunk_x.checked_mul(16), chunk_z.checked_mul(16)) else {
        return None;
    };
    let stream = mix(seed ^ mix(chunk_x as i64 as u64) ^ mix(chunk_z as i64 as u64).rotate_left(29));
    if policy.min_light > 15 { return None; }
    if policy.one_in_chunks == 0 || stream % u64::from(policy.one_in_chunks) != 0 {
        return Some(Population::default());
    }
    let choice = Animal::Sheep;
    let mut group = Vec::<AnimalRecord>::new();
    for trial in 0..TRIALS {
        let roll = mix(stream.wrapping_add(trial.wrapping_mul(0x9e37_79b9_7f4a_7c15)));
        let x = base_x + (roll & 15) as i32;
        let z = base_z + ((roll >> 4) & 15) as i32;
        let column = site(x, z)?;
        if !column.eligible(policy.min_light) { continue; }
        let id = mix(roll ^ 0x4c41_4e44_4d4f_4253);
        if id == 0 || group.iter().any(|a| a.id == id || (a.x, a.z) == (x, z)) { continue; }
        group.push(AnimalRecord { id, species: choice, x, feet_y: site.feet_y, z });
        if group.len() == MAX_GROUP { break; }
    }
    Some(Population(group))
}

fn mix(mut value: u64) -> u64 {
    value = (value ^ (value >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    value = (value ^ (value >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    value ^ (value >> 31)
}

#[cfg(test)]
mod tests {
    use super::*;
    const POLICY: SheepPolicy = SheepPolicy { min_light:9, one_in_chunks:1 };
    const GRASS: Site = Site { feet_y: 64, biome: Biome::Plains, light: 15,
        grass_support: true, two_clear_blocks: true, occupied: false };

    #[test]
    fn fertile_chunk_is_deterministic_and_persistent() {
        let (seed, a) = (0..256).find_map(|seed| {
            let p = seed_chunk(seed, -2, 1, POLICY, |_, _| Some(GRASS)).unwrap();
            (!p.animals().is_empty()).then_some((seed, p))
        }).expect("at least one seeded animal group");
        assert_eq!(a, seed_chunk(seed, -2, 1, POLICY, |_, _| Some(GRASS)).unwrap());
        assert_eq!(Population::decode(&a.encode(), -2, 1), Some(a.clone()));
        assert!(Population::decode(&a.encode(), -1, 1).is_none());
        assert!(Population::decode(&a.encode()[..5], -2, 1).is_none());
        assert_eq!(Population::decode(&Population::default().encode(), -2, 1), Some(Population::default()));
        assert!(a.animals().iter().all(|m| m.species == a.animals()[0].species));
    }

    #[test]
    fn light_substrate_biome_clearance_and_space_gate() {
        for seed in 0..128 {
            for bad in [
                Site { light: 8, ..GRASS }, Site { light: 16, ..GRASS },
                Site { biome: Biome::Unsupported, ..GRASS },
                Site { grass_support: false, ..GRASS },
                Site { two_clear_blocks: false, ..GRASS }, Site { occupied: true, ..GRASS },
                Site { feet_y: 255, ..GRASS },
            ] {
                assert!(seed_chunk(seed, 0, 0, POLICY, |_, _| Some(bad)).unwrap().animals().is_empty());
            }
            assert!(seed_chunk(seed, 0, 0, POLICY, |_, _| None).is_none());
        }
    }

    #[test]
    fn rejects_invalid_chunk_coordinates_and_schema() {
        assert!(seed_chunk(3, i32::MAX, i32::MIN, POLICY, |_, _| unreachable!()).is_none());
        assert!(Population::decode(&[2, 0], 0, 0).is_none());
        assert!(Population::decode(&[1, 5], 0, 0).is_none());
    }
}
