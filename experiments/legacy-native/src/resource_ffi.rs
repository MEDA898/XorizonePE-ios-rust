//! Prepared resources live only long enough for a Swift-owned copy.
use crate::resources::{Error, Pack, TILE_BYTES, TILE};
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

/// Returns one only after successfully validating a local texture overlay.
#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_validate_texture_overlay(path: *const c_char) -> u8 {
    if path.is_null() {
        return 0;
    }
    let Ok(path) = CStr::from_ptr(path).to_str() else { return 0; };
    u8::from(std::panic::catch_unwind(|| {
        crate::resources::validate_texture_overlay(Path::new(path)).is_ok()
    }).unwrap_or(false))
}

/// Compiles the selected legacy base pack with the enabled overlay.
#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_open_overlay(
    base: *const c_char, overlay: *const c_char, status: *mut u8,
) -> *mut Pack {
    if status.is_null() {
        return ptr::null_mut();
    }
    *status = Error::Path as u8;
    if base.is_null() || overlay.is_null() {
        return ptr::null_mut();
    }
    let (Ok(base), Ok(overlay)) = (CStr::from_ptr(base).to_str(), CStr::from_ptr(overlay).to_str())
    else { return ptr::null_mut(); };
    let loaded = std::panic::catch_unwind(|| {
        Pack::load_with_texture_overlay(Path::new(base), Some(Path::new(overlay)))
    }).unwrap_or(Err(Error::Decode));
    match loaded {
        Ok(pack) if pack.overlay_materials != 0 || pack.registry_overlay => {
            *status = 0;
            Box::into_raw(Box::new(pack))
        }
        Ok(_) => {
            *status = 9; // Format accepted, but no supported block texture changed.
            ptr::null_mut()
        }
        Err(_) => {
            *status = 10; // Base/overlay combination did not load.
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
    *layers = pack.pixels.len()/TILE_BYTES;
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

#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_choices(pack:*const Pack)->usize{
    pack.as_ref().map_or(0,|p|p.catalog.len())
}

#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_choice(pack:*const Pack,index:usize,row:*mut u16,n:usize,label:*mut u8,capacity:usize)->usize{
    let Some(entry)=pack.as_ref().and_then(|p|p.catalog.get(index)) else{return 0};
    if row.is_null() || n!=7 || label.is_null() || capacity<entry.title.len(){return 0}
    *row=entry.wire;
    ptr::copy_nonoverlapping(entry.faces.as_ptr(),row.add(1),6);
    ptr::copy_nonoverlapping(entry.title.as_ptr(),label,entry.title.len());
    entry.title.len()
}

/// Bounded RGBA pixels borrowed until hpelab_pack_close.
#[no_mangle]
pub unsafe extern "C" fn hpelab_pack_title(
    pack: *const Pack,
    index: usize,
    width: *mut usize,
    height: *mut usize,
) -> *const u8 {
    if width.is_null() || height.is_null() { return ptr::null(); }
    *width = 0;
    *height = 0;
    let Some(image) = pack.as_ref().and_then(|p| p.title.get(index)).and_then(Option::as_ref) else {
        return ptr::null();
    };
    *width = image.width;
    *height = image.height;
    image.rgba.as_ptr()
}
