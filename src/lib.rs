//! Offline profile identity and non-destructive Horizon settings edits.
use std::ffi::{c_char, CStr, CString};
fn profile(n: &str) -> Option<String> {
    if !(3..=24).contains(&n.len()) || !n.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_') {
        return None;
    }
    let mut b = md5::compute(format!("OfflinePlayer:{n}")).0;
    b[6] = b[6] & 15 | 48;
    b[8] = b[8] & 63 | 128;
    let h = format!("{:032x}", u128::from_be_bytes(b));
    Some(format!(
        "{}-{}-{}-{}-{}",
        &h[..8],
        &h[8..12],
        &h[12..16],
        &h[16..20],
        &h[20..]
    ))
}
fn update(input: &str, mode: i32, a: i32, b: i32, c: i32) -> Option<String> {
    let (sep, changes) = match mode {
        0 => return profile(input),
        1 if matches!(a, 60 | 120) && (2..=32).contains(&b) && (0..=1).contains(&c) => (
            ':',
            vec![
                ("maxFps", a.to_string()),
                ("renderDistance", b.to_string()),
                ("toggleCrouch", (c == 1).to_string()),
            ],
        ),
        // Update only the setting that the player deliberately changed in the launcher.
        3 if (0..=1).contains(&a) => (':', vec![("toggleCrouch", (a == 1).to_string())]),
        2 if (50..=250).contains(&a) && (20..=100).contains(&b) && (50..=250).contains(&c) => {
            let mut list = Vec::new();
            for key in ["jump", "sneak", "inventory", "stick"] {
                let mut pos = ("-", "-", "0");
                for line in input.lines() {
                    if let Some((k, v)) = line.split_once('=') {
                        if k.trim() == key {
                            let p: Vec<_> = v.split(',').map(str::trim).collect();
                            if p.len() == 5 {
                                pos = (p[0], p[1], p[4])
                            }
                        }
                    }
                }
                let scale = if key == "stick" { c } else { a };
                list.push((
                    key,
                    format!(
                        "{},{},{:.2},{:.2},{}",
                        pos.0,
                        pos.1,
                        scale as f32 / 100.,
                        b as f32 / 100.,
                        pos.2
                    ),
                ));
            }
            ('=', list)
        }
        _ => return None,
    };
    let mut out = String::new();
    for line in input.lines() {
        if !line
            .split_once(sep)
            .is_some_and(|(k, _)| changes.iter().any(|(name, _)| *name == k.trim()))
        {
            out.push_str(line);
            out.push('\n');
        }
    }
    for (name, value) in changes {
        out.push_str(&format!("{name}{sep}{value}\n"))
    }
    Some(out)
}
/// # Safety
/// input must be null or a valid NUL-terminated UTF-8 string for this call.
/// Free the result exactly once with voxel_free.
#[no_mangle]
pub unsafe extern "C" fn voxel_transform(
    input: *const c_char,
    mode: i32,
    a: i32,
    b: i32,
    c: i32,
) -> *mut c_char {
    if input.is_null() {
        return std::ptr::null_mut();
    }
    unsafe { CStr::from_ptr(input) }
        .to_str()
        .ok()
        .and_then(|s| update(s, mode, a, b, c))
        .and_then(|s| CString::new(s).ok())
        .map_or(std::ptr::null_mut(), CString::into_raw)
}
/// # Safety
/// p must be null or a live result of voxel_transform.
#[no_mangle]
pub unsafe extern "C" fn voxel_free(p: *mut c_char) {
    if !p.is_null() {
        drop(unsafe { CString::from_raw(p) })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn identity() {
        assert_eq!(
            profile("Notch").unwrap(),
            "b50ad385-829d-3141-a216-7e7d7539ba7f"
        );
        assert!(profile("a&b").is_none());
        assert!(profile("й").is_none());
    }
    #[test]
    fn roundtrip() {
        let s = update("lang:ru_ru\nmaxFps:10\nmaxFps:40\n", 1, 120, 8, 1).unwrap();
        assert_eq!(
            s,
            "lang:ru_ru\nmaxFps:120\nrenderDistance:8\ntoggleCrouch:true\n"
        );
        assert_eq!(s, update(&s, 1, 120, 8, 1).unwrap());
        assert!(update("", 1, 20, 1, 2).is_none());
    }
    #[test]
    fn crouch_keeps_graphics_and_fps() {
        let original = "maxFps:90\nrenderDistance:18\nsimulationDistance:12\nlang:ru_ru\ntoggleCrouch:false\n";
        assert_eq!(
            update(original, 3, 1, 0, 0).unwrap(),
            "maxFps:90\nrenderDistance:18\nsimulationDistance:12\nlang:ru_ru\ntoggleCrouch:true\n"
        );
    }
    #[test]
    fn layout() {
        let s = update("jump=0.1,0.2,1,1,1\nchat=-,-,1,1,0", 2, 120, 80, 150).unwrap();
        assert!(s.contains("jump=0.1,0.2,1.20,0.80,1"));
        assert!(s.contains("stick=-,-,1.50,0.80,0"));
        assert!(s.contains("chat=-,-,1,1,0"));
    }
    #[test]
    fn ffi() {
        unsafe {
            let ptr = voxel_transform(c"Player67023".as_ptr(), 0, 0, 0, 0);
            assert_eq!(CStr::from_ptr(ptr).to_bytes().len(), 36);
            voxel_free(ptr);
            assert!(voxel_transform(std::ptr::null(), 0, 0, 0, 0).is_null());
        }
    }
}
