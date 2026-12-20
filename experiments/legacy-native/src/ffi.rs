//! Opaque single-owner C bridge. The host serializes every operation, and
//! copies mesh data into Metal before another call or dropping the handle.
mod native;

use crate::{Session, World, HEIGHT, SIDE};
use std::{
    ffi::{c_char, CStr},
    path::Path,
    ptr,
};

pub struct Handle {
    session: Session,
    vertices: Vec<u32>,
    chunk_vertices: Vec<u32>,
    generation: u64,
    texture_mask: u32,
    changed: u8,
}

/// Two 32-bit words per vertex: X | Z << 8 | Y << 16, then RGB8 and a texture slice in the high byte.
/// The buffer is rebuilt only on edits. Internal and invisible faces are culled.
fn build_mesh(world: &World, mask: u32, out: &mut Vec<u32>) -> bool {
    build_mesh_region(world, mask, out, [0, 0], SIDE)
}

const CHUNK_SIDE: usize = 16;

fn build_mesh_region(world: &World, mask: u32, out: &mut Vec<u32>,
    [start_x, start_z]: [usize; 2], edge: usize) -> bool {
    out.clear();
    let end_x = (start_x + edge).min(SIDE);
    let end_z = (start_z + edge).min(SIDE);
    let mut heights = vec![0; SIDE * SIDE];
    for z in start_z..end_z {
        for x in start_x..end_x {
            heights[x + SIDE * z] = world.surface(x, z).min(HEIGHT);
        }
    }
    let faces = [
        ([1, 0, 0], [1, 3, 7, 5], 85),
        ([-1, 0, 0], [4, 6, 2, 0], 69),
        ([0, 1, 0], [7, 3, 2, 6], 100),
        ([0, -1, 0], [1, 5, 4, 0], 55),
        ([0, 0, 1], [5, 7, 6, 4], 93),
        ([0, 0, -1], [0, 2, 3, 1], 76),
    ];
    for z in start_z..end_z {
        for x in start_x..end_x {
            for y in 0..heights[x + SIDE * z] {
                let id = world.get(x, y, z);
                if id == 0 {
                    continue;
                }
                for (face, (offset, corners, shade)) in faces.into_iter().enumerate() {
                    let [dx, dy, dz] = offset;
                    let neighbor = world.block(x as i32 + dx, y as i32 + dy, z as i32 + dz);
                    let behind_leaves = neighbor == Some(18) && mask & (1 << 18) != 0 && id != 18;
                    if neighbor != Some(0) && !(dy == 1 && neighbor.is_none()) && !behind_leaves {
                        continue;
                    }
                    let color: [u32; 3] = match id {
                        2 if dy == 1 => [123, 182, 93],
                        2 | 3 => [154, 105, 73],
                        4 => [97, 107, 128],
                        5 => [211, 159, 98],
                        12 => [235, 204, 131],
                        17 => [119, 80, 54],
                        18 => [48, 139, 92],
                        crate::anvil::UNMAPPED => [147, 129, 159],
                        _ => [148, 152, 163],
                    };
                    let variation = 100 - ((x * 13 + y * 7 + z * 11) % 8) as u32;
                    let shade = if y + 3 < heights[x + SIDE * z] {
                        shade * 2 / 3
                    } else {
                        shade
                    };
                    let [r, g, b] = color.map(|c| c * shade * variation / 10000);
                    let packed = if id <= 18 && mask & (1u32 << id) != 0 {
                        let layer = crate::resources::slot(id, face) as u32;
                        let light = 255 * shade * variation / 10000;
                        light * 0x010101 | (layer << 24)
                    } else {
                        r | (g << 8) | (b << 16)
                    };
                    if out.len() + 12 > 4 * 1024 * 1024 {
                        out.clear();
                        return false;
                    }
                    for i in [0, 1, 2, 0, 2, 3] {
                        let corner: usize = corners[i];
                        let pos = (x - start_x + (corner & 1))
                            | ((z - start_z + ((corner >> 2) & 1)) << 8)
                            | ((y + ((corner >> 1) & 1)) << 16);
                        out.extend([pos as u32, packed]);
                    }
                }
            }
        }
    }
    !out.is_empty()
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_open(
    root: *const c_char,
    id: u64,
    seed: i64,
    create: u8,
) -> *mut Handle {
    hpelab_open_named(root, id, seed, create, c"".as_ptr())
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_world_title(
    root: *const c_char,
    id: u64,
    buf: *mut u8,
    size: usize,
) -> usize {
    if root.is_null() || buf.is_null() {
        return 0;
    }
    let Ok(path) = CStr::from_ptr(root).to_str() else {
        return 0;
    };
    let Ok(name) = Session::title(Path::new(path), id) else {
        return 0;
    };
    if name.len() > size || name.chars().any(char::is_control) {
        return 0;
    }
    ptr::copy_nonoverlapping(name.as_ptr(), buf, name.len());
    name.len()
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_open_named(
    root: *const c_char,
    id: u64,
    seed: i64,
    create: u8,
    title: *const c_char,
) -> *mut Handle {
    if root.is_null() || title.is_null() || create > 1 {
        return ptr::null_mut();
    }
    let Ok(path) = CStr::from_ptr(root).to_str() else {
        return ptr::null_mut();
    };
    let root = Path::new(path);
    let result = if create == 1 {
        let Ok(title) = CStr::from_ptr(title).to_str() else {
            return ptr::null_mut();
        };
        Session::create_named(root, id, seed, title)
    } else {
        Session::open(root, id)
    };
    let Ok(session) = result else {
        return ptr::null_mut();
    };
    new_handle(session)
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_preview_region(
    path: *const c_char,
    details: *mut i32,
    count: usize,
) -> *mut Handle {
    if path.is_null() || details.is_null() || count != 3 {
        return ptr::null_mut();
    }
    let Ok(path) = CStr::from_ptr(path).to_str() else {
        return ptr::null_mut();
    };
    let Ok(Ok(preview)) = std::panic::catch_unwind(|| crate::anvil::preview(Path::new(path)))
    else {
        return ptr::null_mut();
    };
    let info = [
        preview.first[0],
        preview.first[1],
        preview.substitutions as i32,
    ];
    ptr::copy_nonoverlapping(info.as_ptr(), details, 3);
    new_handle(Session::preview(preview.world))
}

fn new_handle(session: Session) -> *mut Handle {
    Box::into_raw(Box::new(Handle {
        session,
        vertices: Vec::new(),
        chunk_vertices: Vec::new(),
        generation: 0,
        texture_mask: 0,
        changed: 0,
    }))
}

impl Handle {
    fn active(&self, seat: u64) -> bool {
        seat == 0 || (self.generation == seat && self.session.world.guest.is_some())
    }
    fn with_player<T>(&mut self, seat: u64, op: impl FnOnce(&mut World) -> T) -> Option<T> {
        if !self.active(seat) {
            return None;
        }
        let world = &mut self.session.world;
        if seat != 0 {
            world.swap_players();
        }
        let result = op(world);
        if seat != 0 {
            world.swap_players();
        }
        Some(result)
    }
}

/// Internal simulation slot only. The caller must enforce trusted admission
/// before attaching a player. No network listener or invitation is created.
#[no_mangle]
pub unsafe extern "C" fn hpelab_attach_guest(h: *mut Handle) -> u64 {
    let Some(h) = h.as_mut() else {
        return 0;
    };
    if h.session.is_preview() || !h.session.world.admit_guest() {
        return 0;
    }
    h.generation = h.generation.wrapping_add(1).max(1);
    h.generation
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_detach_guest(h: *mut Handle, seat: u64) {
    if let Some(h) = h.as_mut() {
        if seat != 0 && h.active(seat) {
            h.session.world.guest = None;
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_step(
    h: *mut Handle,
    seat: u64,
    dt: f32,
    right: f32,
    forward: f32,
    yaw: f32,
    pitch: f32,
    jump: u8,
) -> u8 {
    let Some(h) = h.as_mut() else {
        return 0;
    };
    if seat == 0 && !h.session.is_preview() {
        h.session.world.advance_birds(dt);
    }
    u8::from(
        h.with_player(seat, |w| {
            w.advance(dt, right, forward, yaw, pitch, jump != 0)
        })
        .is_some(),
    )
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_camera(
    h: *const Handle,
    seat: u64,
    out: *mut f32,
    len: usize,
) -> u8 {
    if out.is_null() || len != 6 {
        return 0;
    }
    let Some(h) = h.as_ref() else {
        return 0;
    };
    if !h.active(seat) {
        return 0;
    }
    let p = if seat == 0 {
        h.session.world.pose()
    } else if let Some((p, _)) = h.session.world.guest {
        p
    } else {
        return 0;
    };
    ptr::copy_nonoverlapping(p.eye().as_ptr(), out, 3);
    ptr::copy_nonoverlapping(p.direction().as_ptr(), out.add(3), 3);
    1
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_texture_mask(h: *mut Handle, mask: u32) {
    if let Some(h) = h.as_mut() {
        h.texture_mask = mask;
        h.vertices.clear();
    }
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_changed_material(h: *const Handle) -> u8 {
    h.as_ref().map_or(0, |h| h.changed)
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_ground(h: *const Handle) -> u8 {
    let Some(h) = h.as_ref() else { return 0 };
    let w = &h.session.world;
    let p = w.pose();
    w.block(
        p.x.floor() as i32,
        (p.y - 0.05).floor() as i32,
        p.z.floor() as i32,
    )
    .unwrap_or(0)
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_edit(h: *mut Handle, seat: u64, material: u8) -> u8 {
    let Some(h) = h.as_mut() else {
        return 0;
    };
    h.changed = 0;
    if h.session.is_preview() {
        return 0;
    }
    let Some(Some(changed)) = h.with_player(seat, |w| {
        let id = if material == 0 {
            w.targeted_material()?
        } else {
            material
        };
        w.edit(material).then_some(id)
    }) else {
        return 0;
    };
    h.changed = changed;
    h.vertices.clear();
    1
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_instances(
    h: *const Handle,
    seat: u64,
    data: *mut f32,
    len: usize,
) -> usize {
    let Some(h) = h.as_ref() else {
        return 0;
    };
    if h.session.is_preview() || data.is_null() || !matches!(len, 384 | 768) || !h.active(seat) {
        return 0;
    }
    h.session
        .world
        .instances(seat != 0, std::slice::from_raw_parts_mut(data, len))
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_mesh(h: *mut Handle, words: *mut usize) -> *const u32 {
    if words.is_null() {
        return ptr::null();
    }
    *words = 0;
    let Some(h) = h.as_mut() else {
        return ptr::null();
    };
    if h.vertices.is_empty() && !build_mesh(&h.session.world, h.texture_mask, &mut h.vertices) {
        return ptr::null();
    }
    *words = h.vertices.len();
    h.vertices.as_ptr()
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_mesh_chunk_count(h: *const Handle) -> usize {
    if h.is_null() { return 0; }
    SIDE.div_ceil(CHUNK_SIDE).pow(2)
}

// Preview uses the bounded World; the streaming session will supply signed
// origins through the same ABI while keeping corners local to each chunk.
#[no_mangle]
pub unsafe extern "C" fn hpelab_mesh_chunk(h: *mut Handle, slot: usize,
    origin_x: *mut i32, origin_z: *mut i32, words: *mut usize) -> *const u32 {
    if origin_x.is_null() || origin_z.is_null() || words.is_null() {
        return ptr::null();
    }
    *words = usize::MAX;
    let Some(h) = h.as_mut() else { return ptr::null(); };
    let width = SIDE.div_ceil(CHUNK_SIDE);
    if slot >= width * width { return ptr::null(); }
    let x = (slot % width) * CHUNK_SIDE;
    let z = (slot / width) * CHUNK_SIDE;
    *origin_x = x as i32;
    *origin_z = z as i32;
    if !build_mesh_region(&h.session.world, h.texture_mask, &mut h.chunk_vertices, [x, z], CHUNK_SIDE) {
        return ptr::null();
    }
    *words = h.chunk_vertices.len();
    h.chunk_vertices.as_ptr()
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_save(h: *mut Handle) -> u8 {
    u8::from(h.as_mut().is_some_and(|h| h.session.save().is_ok()))
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_close(h: *mut Handle) {
    if !h.is_null() {
        drop(Box::from_raw(h));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn null_and_size_guards() {
        unsafe {
            let mut output = [1.0; 6];
            assert_eq!(hpelab_camera(ptr::null(), 0, output.as_mut_ptr(), 5), 0);
            assert_eq!(output, [1.0; 6]);
            assert!(hpelab_open(ptr::null(), 0, 0, 0).is_null());
            assert!(hpelab_mesh(ptr::null_mut(), ptr::null_mut()).is_null());
            assert_eq!(hpelab_save(ptr::null_mut()), 0);
            assert_eq!(hpelab_edit(ptr::null_mut(), 0, 4), 0);
            hpelab_close(ptr::null_mut());
        }
    }
    #[test]
    fn packed_mesh_coordinates_and_lengths() {
        let mut v = vec![];
        assert!(build_mesh(&World::generate(123), 0, &mut v));
        assert_eq!(v.len() % 12, 0);
        assert!(v.len() > SIDE * SIDE * 12);
        for pair in v.chunks_exact(2) {
            assert!(pair[0] & 255 <= SIDE as u32);
            assert!((pair[0] >> 8) & 255 <= SIDE as u32);
            assert!(pair[0] >> 16 <= HEIGHT as u32);
            assert!(pair[1] <= 0xffffff && pair[1] != 0);
        }
    }
}
