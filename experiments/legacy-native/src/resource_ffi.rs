//! Prepared resources live only long enough for a Swift-owned copy.
use crate::resources::{Error, Pack, LAYERS, TILE};
use std::{
    ffi::{c_char, CStr},
    path::Path,
    ptr,
};

#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_open(root: *const c_char, status: *mut u8) -> *mut Pack {
    if status.is_null() {
        return ptr::null_mut();
    }
    *status = Error::Path as u8;
    if root.is_null() {
        return ptr::null_mut();
    }
    let Ok(path) = CStr::from_ptr(root).to_str() else {
        return ptr::null_mut();
    };
    match std::panic::catch_unwind(|| Pack::load(Path::new(path))).unwrap_or(Err(Error::Decode)) {
        Ok(pack) => {
            *status = 0;
            Box::into_raw(Box::new(pack))
        }
        Err(e) => {
            *status = e as u8;
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_tiles(
    pack: *const Pack,
    side: *mut usize,
    layers: *mut usize,
    mask: *mut u32,
) -> *const u8 {
    let Some(pack) = pack.as_ref() else {
        return ptr::null();
    };
    if side.is_null() || layers.is_null() || mask.is_null() {
        return ptr::null();
    }
    *side = TILE;
    *layers = LAYERS;
    *mask = pack.materials;
    pack.pixels.as_ptr()
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_audio(
    pack: *const Pack,
    material: u8,
    action: u8,
    len: *mut usize,
) -> *const u8 {
    if len.is_null() {
        return ptr::null();
    }
    *len = 0;
    let Some(data) = pack.as_ref().and_then(|p| p.sound(material, action)) else {
        return ptr::null();
    };
    *len = data.len();
    data.as_ptr()
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_close(pack: *mut Pack) {
    if !pack.is_null() {
        drop(Box::from_raw(pack));
    }
}
