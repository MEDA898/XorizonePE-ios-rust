//! Optional default Overworld biome-columns adapter. No block generation.
use std::os::raw::c_int;

pub const BIOME_CELLS: usize = 16 * 16;
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum BiomeError {
    OutsideWorld,
    AllocationFailed,
    GenerationFailed,
}

extern "C" {
    fn hpe_legacy_biomes_1_12(
        seed_bits: u64, chunk_x: i32, chunk_z: i32, output: *mut c_int, len: usize,
    ) -> c_int;
}

/// Java numeric biome IDs, in Anvil order: `z * 16 + x`.
/// Accepts the caller's signed seed, including negative values.
pub fn default_overworld_biomes(
    seed: i64, chunk_x: i32, chunk_z: i32,
) -> Result<[u8; BIOME_CELLS], BiomeError> {
    let mut ids = [0; BIOME_CELLS];
    // SAFETY: the C adapter writes exactly this valid stack array only on
    // success, does not retain the pointer, and does not share state.
    let result = unsafe {
        hpe_legacy_biomes_1_12(seed as u64, chunk_x, chunk_z, ids.as_mut_ptr(), ids.len())
    };
    match result {
        0 => {
            let mut out = [0; BIOME_CELLS];
            for (dst, src) in out.iter_mut().zip(ids) {
                *dst = u8::try_from(src).map_err(|_| BiomeError::GenerationFailed)?;
            }
            Ok(out)
        }
        1 => Err(BiomeError::OutsideWorld),
        2 => Err(BiomeError::AllocationFailed),
        _ => Err(BiomeError::GenerationFailed),
    }
}
