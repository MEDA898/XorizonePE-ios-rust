//! Meshes the live column window without assuming world coordinates fit a vertex.
use super::BlockAccess;
use crate::chunk_window::{ChunkPos, EDGE, HEIGHT};

const MAX_WORDS: usize = 1 << 20;
const FACES: [([i32; 3], [u32; 4], u32); 6] = [
    ([1, 0, 0], [1, 3, 7, 5], 85),
    ([-1, 0, 0], [4, 6, 2, 0], 69),
    ([0, 1, 0], [7, 3, 2, 6], 100),
    ([0, -1, 0], [1, 5, 4, 0], 55),
    ([0, 0, 1], [5, 7, 6, 4], 93),
    ([0, 0, -1], [0, 2, 3, 1], 76),
];

#[derive(Clone, Copy, Debug)]
pub struct Material {
    /// Atlas slot, not the pre-flattening numerical block ID.
    pub slot: Option<u8>,
    pub opaque: bool,
}

#[derive(Debug, PartialEq, Eq)]
pub enum MeshError { Coordinate, Budget }

pub struct ChunkMesh {
    pub origin: [i32; 2],
    /// Local X, Z and Y, then RGB8 and atlas layer in the high byte.
    pub words: Vec<u32>,
}

/// Mesh a resident column using adjacent resident columns for occlusion.
/// Callers keep a stable resident list for a frame, and rebuild an affected
/// edge whenever a neighboring column is inserted, removed or edited.
pub fn mesh_chunk(
    world: &dyn BlockAccess,
    ChunkPos(cx, cz): ChunkPos,
    resolve: impl Fn(u16, u8) -> Material,
) -> Result<ChunkMesh, MeshError> {
    mesh_with_states(world,ChunkPos(cx,cz),resolve,|_,_,_|None)
}

pub fn mesh_with_states(
    world:&dyn BlockAccess,
    ChunkPos(cx,cz):ChunkPos,
    resolve:impl Fn(u16,u8)->Material,
    state_layer:impl Fn(u16,u8,usize)->Option<u16>,
)->Result<ChunkMesh,MeshError>{
    let edge = EDGE as i32;
    let ox = cx.checked_mul(edge).ok_or(MeshError::Coordinate)?;
    let oz = cz.checked_mul(edge).ok_or(MeshError::Coordinate)?;
    let mut mesh = ChunkMesh { origin: [ox, oz], words: Vec::new() };
    // Once per column, borrow the already validated block slice. Interior
    // faces avoid seven tree lookups per solid voxel. Cross-border neighbors
    // still come from the actual resident window.
    let cells = world.resident_cells(ChunkPos(cx,cz));
    let read = |wx: i32, y: i32, wz: i32| {
        if let Some(column) = cells {
            let (x, z) = (wx - ox, wz - oz);
            if (0..edge).contains(&x) && (0..edge).contains(&z) {
                if !(0..HEIGHT as i32).contains(&y) { return None; }
                return column.get((x + edge * (z + edge * y)) as usize).copied();
            }
        }
        world.block(wx, y, wz)
    };
    for z in 0..edge {
        for x in 0..edge {
            let wx = ox.checked_add(x).ok_or(MeshError::Coordinate)?;
            let wz = oz.checked_add(z).ok_or(MeshError::Coordinate)?;
            for y in 0..HEIGHT as i32 {
                let Some(block) = read(wx, y, wz) else { continue };
                let (id, meta) = block.parts();
                if id == 0 { continue; }
                let material = resolve(id, meta);
                for (face, (step, corners, shade)) in FACES.iter().copied().enumerate() {
                    let neighbor = wx.checked_add(step[0])
                        .zip(wz.checked_add(step[2]))
                        .and_then(|(nx, nz)| read(nx, y + step[1], nz))
                        .map(|b| b.parts());
                    if neighbor.is_some_and(|(nid, nmeta)| {
                        nid != 0 && ((id, meta) == (nid, nmeta) || resolve(nid, nmeta).opaque)
                    }) { continue; }
                    if mesh.words.len() > MAX_WORDS - 12 { return Err(MeshError::Budget); }
                    let layer = material.slot.filter(|&s| {
                        crate::resources::slot(s, face) < crate::resources::LAYERS
                    }).map_or(0, |s| crate::resources::slot(s, face) as u32);
                    let layer=state_layer(id,meta,face).map_or(layer,u32::from);
                    let gray = if layer == 0 { 155 } else { 255 };
                    let rgb = if layer == 0 && id == 54 {
                        // Warm copper for the starter chest if no full cube is supplied.
                        (221*shade/100) | ((137*shade/100)<<8) | ((46*shade/100)<<16)
                    } else { (gray * shade / 100) * 0x010101 };
                    let appearance = rgb | (layer << 24);
                    for i in [0, 1, 2, 0, 2, 3] {
                        let corner = corners[i];
                        let pos = (x as u32 + (corner & 1))
                            | ((z as u32 + ((corner >> 2) & 1)) << 8)
                            | ((y as u32 + ((corner >> 1) & 1)) << 16);
                        mesh.words.extend([pos | ((layer>>8)<<25), appearance]);
                    }
                }
            }
        }
    }
    Ok(mesh)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::chunk_window::Block;
    struct Seam;
    impl BlockAccess for Seam {
        fn block(&self, x: i32, y: i32, z: i32) -> Option<Block> {
            Block::new(if matches!(x, -1 | 0) && y == 70 && z == 256 { 5 } else { 0 }, 0)
        }
    }
    #[test]
    fn uses_actual_neighbor_across_signed_boundary_and_local_vertices() {
        for (x, expected) in [(-1, -16), (0, 0)] {
            let mesh = mesh_chunk(&Seam, ChunkPos(x, 16), |_| Material {slot:Some(5),opaque:true}).unwrap();
            assert_eq!(mesh.origin, [expected, 256]);
            assert_eq!(mesh.words.len(), 5 * 12);
            assert!(mesh.words.chunks_exact(2).all(|p| p[0] & 255 <= 16 && (p[0] >> 8) & 255 <= 16));
        }
    }
}
