//! Opt-in C ABI for the chunk world. Existing Preview C ABI is unchanged.
use crate::{
    chunk_window::{
        terrain_oracle::AnvilTerrainOracle, Block, ChunkPos, ColumnGenerator, ColumnStore,
    },
    native_session::{
        mesh::{mesh_with_states, Material},
        open_native_world, run_native_frame, BlockAccess, NativeEdit, NativeFrame,
        NativeFrameOutput, NativePlayer, Position,
    },
    wildlife::streamed::Residents,
};
use std::{
    collections::{BTreeMap, HashSet},
    ffi::{c_char, CStr},
    io,
    path::{Path, PathBuf},
    ptr, slice,
    sync::{Mutex, OnceLock},
};

use crate::play::native::bag::Bag;

trait Runtime {
    fn bag(&mut self) -> &mut Bag;
    fn tick(&mut self, frame: NativeFrame) -> io::Result<NativeFrameOutput>;
    fn blocks(&self) -> &dyn BlockAccess;
}

impl<S: ColumnStore, G: ColumnGenerator> Runtime for NativePlayer<S, G> {
    fn bag(&mut self) -> &mut Bag {
        &mut self.bag
    }
    fn tick(&mut self, frame: NativeFrame) -> io::Result<NativeFrameOutput> {
        run_native_frame(self, frame)
    }
    fn blocks(&self) -> &dyn BlockAccess {
        NativePlayer::blocks(self)
    }
}

type LeaseKey = (PathBuf, u64);
static LIVE: OnceLock<Mutex<HashSet<LeaseKey>>> = OnceLock::new();
struct Lease(LeaseKey);
impl Lease {
    fn acquire(app_support: &Path, world_id: u64) -> io::Result<Self> {
        if !app_support.is_absolute() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "expected absolute Application Support",
            ));
        }
        let key = (app_support.canonicalize()?, world_id);
        let mut live = LIVE
            .get_or_init(|| Mutex::new(HashSet::new()))
            .lock()
            .map_err(|_| io::Error::other("native session lock unavailable"))?;
        if !live.insert(key.clone()) {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "world already open",
            ));
        }
        Ok(Self(key))
    }
}
impl Drop for Lease {
    fn drop(&mut self) {
        if let Some(live) = LIVE.get() {
            if let Ok(mut live) = live.lock() {
                live.remove(&self.0);
            }
        }
    }
}

/// Opaque, uniquely-owned handle. All C calls on a handle must be serialized.
pub struct NativeHandle {
    runtime: Box<dyn Runtime>,
    last: NativeFrameOutput,
    atlas: BTreeMap<(u16, u8), Material>,
    states: BTreeMap<u16, [u16; 6]>,
    mesh: Vec<u32>,
    meshes: MeshRevisions,
    animals: Option<Residents>,
    _lease: Lease,
}

// Metal buffers are valid exactly while their revision is in this handle.
// Never reuse an old revision after a chunk gets evicted and regenerated.
#[derive(Default)]
struct MeshRevisions {
    next: u64,
    live: BTreeMap<ChunkPos, u64>,
}
impl MeshRevisions {
    fn update(&mut self, previous: &[ChunkPos], frame: &NativeFrameOutput) {
        if previous != frame.resident {
            self.live.retain(|&ChunkPos(x, z), _| {
                frame.resident.contains(&ChunkPos(x, z))
                    && [(1, 0), (-1, 0), (0, 1), (0, -1)].iter().all(|(dx, dz)| {
                        let neighbor = ChunkPos(x + dx, z + dz);
                        previous.contains(&neighbor) == frame.resident.contains(&neighbor)
                    })
            });
        }
        if let Some(([x, _, z], _)) = frame.change {
            for (dx, dz) in [(0i32, 0i32), (1, 0), (-1, 0), (0, 1), (0, -1)] {
                self.live.remove(&ChunkPos::from_block(
                    x.saturating_add(dx),
                    z.saturating_add(dz),
                ));
            }
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_native_mesh_revision(
    handle: *mut NativeHandle,
    index: usize,
) -> u64 {
    let Some(handle) = handle.as_mut() else {
        return 0;
    };
    let Some(&pos) = handle.last.resident.get(index) else {
        return 0;
    };
    let revisions = &mut handle.meshes;
    *revisions.live.entry(pos).or_insert_with(|| {
        revisions.next += 1;
        revisions.next
    })
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_native_changed_id(handle: *const NativeHandle) -> u16 {
    handle
        .as_ref()
        .and_then(|h| h.last.change)
        .map_or(0, |(_, block)| block.parts().0)
}

const IDLE: NativeFrame = NativeFrame {
    dt: 0.0,
    right: 0.0,
    forward: 0.0,
    yaw_delta: 0.0,
    pitch_delta: 0.0,
    jump: false,
    edit: None,
    save: false,
};

fn open_native_runtime<G: ColumnGenerator + 'static>(
    app_support: &Path,
    world_id: u64,
    seed: i64,
    radius: u8,
    start: Position,
    generator: G,
) -> io::Result<NativeHandle> {
    let lease = Lease::acquire(app_support, world_id)?;
    let mut runtime = NativePlayer::new(open_native_world(
        app_support,
        world_id,
        seed,
        radius,
        start,
        generator,
    )?);
    let last = run_native_frame(&mut runtime, IDLE)?;
    Ok(NativeHandle {
        runtime: Box::new(runtime),
        last,
        atlas: BTreeMap::new(),
        states: BTreeMap::new(),
        mesh: Vec::new(),
        meshes: MeshRevisions::default(),
        animals: None,
        _lease: lease,
    })
}

/// Parse the exact text typed in the menu, including whitespace and UTF-16
/// supplementary characters. The host provides entropy for a blank/zero seed.
#[no_mangle]
pub unsafe extern "C" fn hpelab_solo_seed(
    bytes: *const u8,
    len: usize,
    random: i64,
    out: *mut i64,
) -> u8 {
    if out.is_null() || len > 4096 || (len > 0 && bytes.is_null()) {
        return 0;
    }
    let buf = if len == 0 {
        &[][..]
    } else {
        slice::from_raw_parts(bytes, len)
    };
    let Ok(input) = std::str::from_utf8(buf) else {
        return 0;
    };
    *out = match crate::seed_input::interpret_seed(input) {
        crate::seed_input::SeedInput::Random => random,
        crate::seed_input::SeedInput::Exact(value) => value,
    };
    1
}

/// This entry never accepts a source world. It resolves a private generated
/// namespace and explicitly restores the complete camera on reopen.
#[no_mangle]
pub unsafe extern "C" fn hpelab_solo_open(
    support: *const c_char,
    id: u64,
    seed: i64,
    radius: u8,
    restore: *const f64,
    count: usize,
) -> *mut NativeHandle {
    hpelab_solo_open_config(support, id, seed, radius, restore, count, 0)
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_bag_restore(
    handle: *mut NativeHandle,
    flags: u8,
    words: *const u16,
    len: usize,
) -> u8 {
    let Some(h) = handle.as_mut() else { return 0 };
    if h.animals.is_none() || len > 8192 || (len != 0 && words.is_null()) {
        return 0;
    }
    let data = if len == 0 {
        &[]
    } else {
        slice::from_raw_parts(words, len)
    };
    u8::from(h.runtime.bag().restore(flags, data))
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_bag_snapshot(
    handle: *mut NativeHandle,
    words: *mut u16,
    len: usize,
) -> usize {
    let Some(h) = handle.as_mut() else { return 0 };
    if words.is_null() || len > 8193 {
        return 0;
    }
    h.runtime
        .bag()
        .snapshot(slice::from_raw_parts_mut(words, len))
        .unwrap_or(0)
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_bag_action(handle: *mut NativeHandle, action: u8, wire: u16) -> u8 {
    let Some(h) = handle.as_mut() else { return 0 };
    let supported = if h.states.is_empty() {
        h.atlas.contains_key(&(wire >> 4, (wire & 15) as u8))
    } else {
        h.states.contains_key(&wire)
    };
    u8::from(supported && h.runtime.bag().transform(action, wire))
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_solo_open_config(
    support: *const c_char,
    id: u64,
    seed: i64,
    radius: u8,
    restore: *const f64,
    count: usize,
    flags: u8,
) -> *mut NativeHandle {
    use crate::chunk_window::generated::Terrain;
    if support.is_null() || id == 0 || !(1..=4).contains(&radius) {
        return ptr::null_mut();
    }
    let Ok(root) = CStr::from_ptr(support).to_str() else {
        return ptr::null_mut();
    };
    let Some(terrain) = Terrain::configured(seed, flags) else {
        return ptr::null_mut();
    };
    let mut view = [0.5, f64::from(terrain.height(0, 0)) + 1., 0.5, 0., -0.55];
    if count != 0 {
        if count != 5 || restore.is_null() {
            return ptr::null_mut();
        }
        view.copy_from_slice(slice::from_raw_parts(restore, 5));
    }
    let [x, y, z, yaw, pitch] = view;
    if !view.iter().all(|v| v.is_finite())
        || x.abs() >= 29_999_968.
        || z.abs() >= 29_999_968.
        || !(0.0..256.0).contains(&y)
        || pitch.abs() > 1.54
        || !(0.0..=std::f64::consts::TAU).contains(&yaw)
    {
        return ptr::null_mut();
    }
    let root = Path::new(root);
    let Ok(lease) = Lease::acquire(root, id) else {
        return ptr::null_mut();
    };
    let Ok(world) = open_native_world(root, id, seed, radius, Position { x, y, z }, terrain) else {
        return ptr::null_mut();
    };
    let mut runtime = NativePlayer::new(world);
    if !runtime.restore_view(yaw, pitch) {
        return ptr::null_mut();
    }
    let Ok(last) = run_native_frame(&mut runtime, IDLE) else {
        return ptr::null_mut();
    };
    let mut animals = Residents::open(root, id, seed);
    if animals.follow(runtime.blocks(), &last).is_err() {
        return ptr::null_mut();
    }
    Box::into_raw(Box::new(NativeHandle {
        animals: Some(animals),
        runtime: Box::new(runtime),
        last,
        atlas: BTreeMap::new(),
        states: BTreeMap::new(),
        mesh: Vec::new(),
        meshes: MeshRevisions::default(),
        _lease: lease,
    }))
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_native_cell(h: *const NativeHandle, x: i32, y: i32, z: i32) -> i32 {
    h.as_ref()
        .and_then(|h| h.runtime.blocks().block(x, y, z))
        .map_or(-1, |b| {
            let (id, data) = b.parts();
            i32::from(id) * 16 + i32::from(data)
        })
}

/// Caller chooses a read-only, authorized copy of a world and a stable overlay
/// ID unique to that copy. Missing base terrain is an error, not generated.
#[no_mangle]
pub unsafe extern "C" fn hpelab_native_open_copy(
    app_support: *const c_char,
    snapshot_world: *const c_char,
    world_id: u64,
    seed: i64,
    radius: u8,
    x: f64,
    y: f64,
    z: f64,
) -> *mut NativeHandle {
    if app_support.is_null() || snapshot_world.is_null() || world_id == 0 {
        return ptr::null_mut();
    }
    let Ok(app_support) = CStr::from_ptr(app_support).to_str() else {
        return ptr::null_mut();
    };
    let Ok(snapshot_world) = CStr::from_ptr(snapshot_world).to_str() else {
        return ptr::null_mut();
    };
    let Ok(generator) = AnvilTerrainOracle::open(Path::new(snapshot_world), seed) else {
        return ptr::null_mut();
    };
    match open_native_runtime(
        Path::new(app_support),
        world_id,
        seed,
        radius,
        Position { x, y, z },
        generator,
    ) {
        Ok(handle) => Box::into_raw(Box::new(handle)),
        Err(_) => ptr::null_mut(),
    }
}

/// 0: failed; 1: succeeded; 2: succeeded and changed a block.
/// Action 0 does nothing, 1 mines, 2 places the supplied positive ID/metadata.
#[no_mangle]
pub unsafe extern "C" fn hpelab_native_step(
    handle: *mut NativeHandle,
    dt: f64,
    right: f64,
    forward: f64,
    yaw_delta: f64,
    pitch_delta: f64,
    jump: u8,
    action: u8,
    id: u16,
    metadata: u8,
) -> u8 {
    let Some(handle) = handle.as_mut() else {
        return 0;
    };
    let edit = match action {
        0 => None,
        1 => Some(NativeEdit::Mine),
        2 if id != 0 => {
            if !handle.states.is_empty()
                && !handle
                    .states
                    .contains_key(&((id << 4) | u16::from(metadata)))
            {
                return 0;
            }
            let Some(block) = Block::new(id, metadata) else {
                return 0;
            };
            Some(NativeEdit::Place(block))
        }
        _ => return 0,
    };
    match handle.runtime.tick(NativeFrame {
        dt,
        right,
        forward,
        yaw_delta,
        pitch_delta,
        jump: jump != 0,
        edit,
        save: false,
    }) {
        Ok(last) => {
            let status = if last.edited { 2 } else { 1 };
            handle.meshes.update(&handle.last.resident, &last);
            let changed = handle.last.resident != last.resident;
            handle.last = last;
            if let Some(animals) = &mut handle.animals {
                let blocks = handle.runtime.blocks();
                if changed && animals.follow(blocks, &handle.last).is_err() {
                    return 0;
                }
                animals.tick(blocks, handle.last.position, dt);
            }
            status
        }
        Err(_) => {
            // A prior accepted substep can precede a later failing substep.
            // Refresh outputs without movement before returning the failure.
            if let Ok(last) = handle.runtime.tick(IDLE) {
                handle.meshes.update(&handle.last.resident, &last);
                handle.last = last;
            }
            0
        }
    }
}

/// Writes exactly five doubles, [x, y, z, yaw, pitch], on success.
#[no_mangle]
pub unsafe extern "C" fn hpelab_native_camera(
    handle: *const NativeHandle,
    out: *mut f64,
    capacity: usize,
) -> u8 {
    let Some(handle) = handle.as_ref() else {
        return 0;
    };
    if out.is_null() || capacity < 5 {
        return 0;
    }
    let Position { x, y, z } = handle.last.position;
    ptr::copy_nonoverlapping(
        [x, y, z, handle.last.yaw, handle.last.pitch].as_ptr(),
        out,
        5,
    );
    1
}

#[repr(C)]
pub struct NativeMaterial {
    pub id: u16,
    pub metadata: u8,
    pub slot: u8,
    pub opaque: u8,
}

/// Installs optional mappings into a loaded pack. Invalid input leaves the
/// prior mapping untouched. Missing tiles stay neutral, not invisible.
#[no_mangle]
pub unsafe extern "C" fn hpelab_native_materials(
    handle: *mut NativeHandle,
    entries: *const NativeMaterial,
    count: usize,
    pack_mask: u32,
) -> u8 {
    let Some(handle) = handle.as_mut() else {
        return 0;
    };
    if count > 4096 * 16 || (count > 0 && entries.is_null()) {
        return 0;
    }
    let entries = if count == 0 {
        &[]
    } else {
        slice::from_raw_parts(entries, count)
    };
    let mut atlas = BTreeMap::new();
    for entry in entries {
        if entry.id == 0 || Block::new(entry.id, entry.metadata).is_none() || entry.opaque > 1 {
            return 0;
        }
        let valid_slot = entry.slot > 0
            && crate::resources::slot(entry.slot, 5) < crate::resources::LAYERS
            && 1u32
                .checked_shl(u32::from(entry.slot))
                .is_some_and(|bit| pack_mask & bit != 0);
        let material = Material {
            slot: valid_slot.then_some(entry.slot),
            opaque: entry.opaque != 0,
        };
        if atlas.insert((entry.id, entry.metadata), material).is_some() {
            return 0;
        }
    }
    handle.meshes.live.clear();
    handle.atlas = atlas;
    1
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_native_palette(
    handle: *mut NativeHandle,
    data: *const u16,
    len: usize,
    layers: usize,
) -> u8 {
    let Some(handle) = handle.as_mut() else {
        return 0;
    };
    if data.is_null() || len == 0 || len % 7 != 0 || len > 4096 * 7 || !(2..=2048).contains(&layers)
    {
        return 0;
    }
    let mut states = BTreeMap::new();
    for record in slice::from_raw_parts(data, len).chunks_exact(7) {
        let faces: [u16; 6] = record[1..].try_into().unwrap();
        if record[0] < 16
            || faces.iter().any(|&v| v == 0 || v as usize >= layers)
            || states.insert(record[0], faces).is_some()
        {
            return 0;
        }
    }
    handle.meshes.live.clear();
    handle.states = states;
    1
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_native_chunk_count(handle: *const NativeHandle) -> usize {
    handle.as_ref().map_or(0, |h| h.last.resident.len())
}

#[repr(C)]
pub struct NativeMeshView {
    pub origin_x: i32,
    pub origin_z: i32,
    pub words: *const u32,
    pub word_count: usize,
}

/// Returns 1 for a valid resident column, including an empty one, otherwise
/// 0. The words are chunk-local and valid until the next mesh call or close.
#[no_mangle]
pub unsafe extern "C" fn hpelab_native_mesh(
    handle: *mut NativeHandle,
    index: usize,
    out: *mut NativeMeshView,
) -> u8 {
    if out.is_null() {
        return 0;
    }
    out.write(NativeMeshView {
        origin_x: 0,
        origin_z: 0,
        words: ptr::null(),
        word_count: 0,
    });
    let Some(handle) = handle.as_mut() else {
        return 0;
    };
    let Some(&pos) = handle.last.resident.get(index) else {
        return 0;
    };
    let Ok(mesh) = mesh_with_states(
        handle.runtime.blocks(),
        pos,
        |id, metadata| {
            handle
                .atlas
                .get(&(id, metadata))
                .copied()
                .unwrap_or(Material {
                    slot: None,
                    opaque: true,
                })
        },
        |id, meta, face| {
            handle
                .states
                .get(&((id << 4) | u16::from(meta)))
                .map(|tiles| tiles[face])
        },
    ) else {
        return 0;
    };
    handle.mesh = mesh.words;
    let [origin_x, origin_z] = mesh.origin;
    out.write(NativeMeshView {
        origin_x,
        origin_z,
        words: if handle.mesh.is_empty() {
            ptr::null()
        } else {
            handle.mesh.as_ptr()
        },
        word_count: handle.mesh.len(),
    });
    1
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_native_save(handle: *mut NativeHandle) -> u8 {
    let Some(handle) = handle.as_mut() else {
        return 0;
    };
    if let Some(animals) = &mut handle.animals {
        if animals.save().is_err() {
            return 0;
        }
    }
    match handle.runtime.tick(NativeFrame { save: true, ..IDLE }) {
        Ok(last) => {
            handle.last = last;
            1
        }
        Err(_) => 0,
    }
}

/// Each box has 12 floats. XYZ are relative to the camera's XZ chunk anchor.
#[no_mangle]
pub unsafe extern "C" fn hpelab_native_instances(
    handle: *const NativeHandle,
    out: *mut f32,
    count: usize,
) -> usize {
    if out.is_null() || count < 768 {
        return 0;
    }
    let Some(handle) = handle.as_ref() else {
        return 0;
    };
    let Some(animals) = &handle.animals else {
        return 0;
    };
    animals.instances(handle.last.position, slice::from_raw_parts_mut(out, 768))
}

/// Caller saves explicitly first; close never reports a successful save.
#[no_mangle]
pub unsafe extern "C" fn hpelab_native_close(handle: *mut NativeHandle) {
    if !handle.is_null() {
        drop(Box::from_raw(handle));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::chunk_window::{ChunkPos, Column};
    use std::{
        fs,
        sync::atomic::{AtomicU64, Ordering},
    };
    struct Foundation;
    impl ColumnGenerator for Foundation {
        fn generate(&mut self, pos: ChunkPos) -> io::Result<Column> {
            Ok(Column::from_fn(|_, y, _| {
                if y == 63 && pos.0 != -2 {
                    Block::new(1, 0).unwrap()
                } else {
                    Block::default()
                }
            }))
        }
    }
    struct Temp(PathBuf);
    impl Drop for Temp {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn native_abi_uses_real_window_mesh_and_private_save() -> std::io::Result<()> {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let root = loop {
            let at = NEXT.fetch_add(1, Ordering::Relaxed);
            let dir =
                std::env::temp_dir().join(format!("hpe-native-ffi-{}-{at}", std::process::id()));
            match fs::create_dir(&dir) {
                Ok(()) => break Temp(dir),
                Err(e) if e.kind() == io::ErrorKind::AlreadyExists => (),
                Err(e) => return Err(e),
            }
        };
        let start = Position {
            x: -0.15,
            y: 64.0,
            z: -0.5,
        };
        let open = || open_native_runtime(&root.0, 1, -2, 1, start, Foundation);
        let mut h = open()?;
        assert!(open().is_err());
        let mut view = NativeMeshView {
            origin_x: 0,
            origin_z: 0,
            words: ptr::null(),
            word_count: 0,
        };
        unsafe {
            assert_eq!(hpelab_native_chunk_count(&h), 9);
            assert_eq!(hpelab_native_mesh(&mut h, 99, &mut view), 0);
            assert_eq!(hpelab_native_mesh(&mut h, 0, &mut view), 1);
            assert_eq!(view.origin_x, -32);
            assert!(view.words.is_null() && view.word_count == 0);
            assert_eq!(
                hpelab_native_step(&mut h, 0.1, 1.0, 0.0, 0.0, 0.0, 0, 0, 0, 0),
                1
            );
            assert_eq!(
                hpelab_native_step(&mut h, 0.0, 0.0, 0.0, 0.0, -0.7, 0, 2, 2049, 15),
                2
            );
            assert_eq!(hpelab_native_save(&mut h), 1);
            let mut camera = [0.0; 5];
            assert_eq!(
                hpelab_native_camera(&h, camera.as_mut_ptr(), camera.len()),
                1
            );
            assert!(camera[0] > 0.0);
            let entry = NativeMaterial {
                id: 1,
                metadata: 0,
                slot: 9,
                opaque: 1,
            };
            assert_eq!(hpelab_native_materials(&mut h, &entry, 1, 1 << 9), 1);
            assert_eq!(hpelab_native_mesh(&mut h, 1, &mut view), 1);
            let words = slice::from_raw_parts(view.words, view.word_count);
            assert!(words
                .chunks_exact(2)
                .any(|p| p[1] >> 24 == crate::resources::slot(9, 1) as u32));
        }
        drop(h);
        let h = open()?;
        assert!((-6..=-2)
            .any(|z| h.runtime.blocks().block(0, 64, z).map(Block::parts) == Some((2049, 15))));
        Ok(())
    }
}
