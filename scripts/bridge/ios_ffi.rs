//! The only unsafe boundary in the VOXEL host. All callbacks execute on the
//! UIApplication main thread. The engine library keeps forbid(unsafe_code).
use horizon_client::game::voxel;
use std::ffi::{CStr, CString, c_char};

unsafe extern "C" {
    fn voxel_present();
    fn voxel_close();
    fn voxel_failure(reason: *const c_char);
}

pub fn install() {
    voxel::install(
        || unsafe { voxel_present() },
        || unsafe { voxel_close() },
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
