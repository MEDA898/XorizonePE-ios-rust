//! The only unsafe boundary in the Horizon PE host. All callbacks execute on the
//! UIApplication main thread. The engine library keeps forbid(unsafe_code).
use horizon_client::game::voxel;
use std::ffi::{CStr, CString, c_char};

unsafe extern "C" {
    fn horizon_log(lines: *const c_char);
    fn voxel_present();
    fn voxel_close();
    fn voxel_failure(reason: *const c_char);
}

pub fn install() {
    voxel::install(
        || unsafe { voxel_present() },
        || unsafe { voxel_close() },
        |lines| {
            if let Ok(text) = CString::new(lines) { unsafe { horizon_log(text.as_ptr()) }; }
        },
        |reason| {
            let text = CString::new(reason.replace('\0', " ")).unwrap_or_default();
            unsafe { voxel_failure(text.as_ptr()) };
        },
    );
}

/// Swift borrows its NUL-terminated string only for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn voxel_play(name: *const c_char, mode: i32, delay: i32) -> i32 {
    if name.is_null() {
        return 0;
    }
    let Ok(s) = (unsafe { CStr::from_ptr(name) }).to_str() else {
        return 0;
    };
    if !(3..=24).contains(&s.len()) || !s.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_') {
        return 0;
    }
    i32::from(voxel::play(s.to_owned(), mode, delay))
}

#[path = "resource_zip.rs"]
mod resource_zip;

/// Swift retains both C strings until this synchronous worker call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn voxel_unpack_resources(
    zip: *const c_char,
    out: *const c_char,
    progress: extern "C" fn(i32, u64, u64),
    failure: extern "C" fn(*const c_char),
) -> i32 {
    if zip.is_null() || out.is_null() { return 0; }
    let Ok(a) = (unsafe { CStr::from_ptr(zip) }).to_str() else { return 0; };
    let Ok(b) = (unsafe { CStr::from_ptr(out) }).to_str() else { return 0; };
    match std::panic::catch_unwind(|| resource_zip::unpack(std::path::Path::new(a), std::path::Path::new(b), |p,d,t| progress(p,d,t))) {
        Ok(Ok(())) => 1,
        Ok(Err(err)) => {
            if let Ok(msg)=CString::new(err.to_string().replace('\0'," ")) { failure(msg.as_ptr()); }
            0
        }
        Err(_) => 0,
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn horizon_prepare(tag: *const c_char, landscape: i32, fps: i32) {
    if !tag.is_null() {
        let locale = unsafe { CStr::from_ptr(tag) }.to_string_lossy().into_owned();
        voxel::prepare(locale, landscape != 0, fps);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn horizon_display_tick() {
    voxel::display_tick();
}

#[unsafe(no_mangle)]
pub extern "C" fn horizon_input_preferences(mode: i32, hud: i32) {
    voxel::input_preferences(mode, hud != 0);
}

#[unsafe(no_mangle)]
pub extern "C" fn horizon_gyro_motion(x: f64, y: f64) {
    voxel::gyro_sample(x,y);
}
