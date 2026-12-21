//! The only unsafe boundary in the Horizon PE host. All callbacks execute on the
//! UIApplication main thread. The engine library keeps forbid(unsafe_code).
use horizon_client::game::voxel;
use std::ffi::{CStr, CString, c_char};

unsafe extern "C" {
    fn horizon_log(lines: *const c_char);
    fn voxel_present();
    fn pe_store_live_sensitivity(percent: f64);
    fn voxel_close();
    fn voxel_failure(reason: *const c_char);
    fn horizon_benchmark_complete(result: *const c_char);
}

pub fn install() {
    voxel::install(
        || unsafe { voxel_present() },
        || unsafe { voxel_close() },
        |percent| unsafe { pe_store_live_sensitivity(percent) },
        |lines| {
            if let Ok(text) = CString::new(lines) { unsafe { horizon_log(text.as_ptr()) }; }
        },
        |reason| {
            let text = CString::new(reason.replace('\0', " ")).unwrap_or_default();
            unsafe { voxel_failure(text.as_ptr()) };
        },
        |payload| {
            if let Ok(text) = CString::new(payload) { unsafe { horizon_benchmark_complete(text.as_ptr()) }; }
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
    context: *mut std::ffi::c_void,
    progress: extern "C" fn(*mut std::ffi::c_void, i32, u64, u64),
    cancelled: extern "C" fn(*mut std::ffi::c_void) -> i32,
    failure: extern "C" fn(*mut std::ffi::c_void, *const c_char),
) -> i32 {
    if zip.is_null() || out.is_null() { return 0; }
    let Ok(a) = (unsafe { CStr::from_ptr(zip) }).to_str() else { return 0; };
    let Ok(b) = (unsafe { CStr::from_ptr(out) }).to_str() else { return 0; };
    match std::panic::catch_unwind(|| resource_zip::unpack(
        std::path::Path::new(a), std::path::Path::new(b),
        |p, d, t| progress(context, p, d, t), || cancelled(context) != 0,
    )) {
        Ok(Ok(())) => 1,
        Ok(Err(err)) => {
            if let Ok(msg)=CString::new(err.to_string().replace('\0'," ")) { failure(context, msg.as_ptr()); }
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
pub extern "C" fn horizon_game_preferences(render_percent: i32, screen_scale: f64, cache_mib: i32, atlas_mib: i32) {
    #[cfg(target_os = "ios")]
    {
        voxel::set_render_scale(render_percent, screen_scale);
        horizon_client::audio::set_ios_cache_mib(cache_mib);
        voxel::set_atlas_budget_override(atlas_mib);
    }
    #[cfg(not(target_os = "ios"))]
    let _ = (render_percent, screen_scale, cache_mib, atlas_mib);
}

#[unsafe(no_mangle)]
pub extern "C" fn horizon_benchmark_cancel() {
    voxel::cancel_benchmark();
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

/// Blocking launcher operations, called off the UIKit thread. Registry calls
/// keep the engine's compatibility, signature and revocation enforcement.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn horizon_addon_action(
    op: i32,
    text: *const c_char,
    opts: *const c_char,
    failure: extern "C" fn(*const c_char),
) -> i32 {
    if text.is_null() || opts.is_null() { return 0; }
    let Ok(a) = (unsafe { CStr::from_ptr(text) }).to_str() else { return 0; };
    let Ok(b) = (unsafe { CStr::from_ptr(opts) }).to_str() else { return 0; };
    match std::panic::catch_unwind(|| addon_action(op,a,b)) {
        Ok(Ok(())) => 1,
        Ok(Err(err)) => {
            if let Ok(msg)=CString::new(err.replace('\0'," ")) { failure(msg.as_ptr()); }
            0
        }
        Err(_) => 0,
    }
}

fn addon_action(op:i32,a:&str,b:&str) -> Result<(),String> {
    use std::{fs,io::Read,path::Path};
    match op {
        4..=6 => remove_addon(Path::new(b),op,a),
        7 => {
            let path=Path::new(a);
            let meta=fs::metadata(path).map_err(|e|e.to_string())?;
            if !meta.is_file() || meta.len()>64*1024*1024 {
                return Err("Мод должен быть обычным файлом до 64 МБ".into());
            }
            let package=horizon_mods::Package::read(path)?;
            if package.wasm.is_some() {
                return Err("Этот мод требует запуска WebAssembly, которого нет в Horizon PE.".into());
            }
            if package.manifest.api != "0.2" {
                return Err("Поддерживаются только контентные моды Horizon API 0.2.".into());
            }
            horizon_mods::index::inspect(&horizon_mods::index::Kind::Mod,path)?;
            Ok(())
        }
        // The text is a path to the exact HTTPS index fetched by the launcher.
        3 => {
            let path=Path::new(a);
            let size=fs::metadata(path).map_err(|e|e.to_string())?.len();
            if size > 16*1024*1024 { return Err("Каталог превышает допустимый размер".into()); }
            let data=fs::read_to_string(path).map_err(|e|e.to_string())?;
            let index=registry_index_for_content(&data,b)?;
            horizon_client::mod_registry::install(&index,b,Path::new("."),|_,_|{})?;
            Ok(())
        }
        // Validate package paths and budgets before parsing any container data.
        0..=2 => {
            let path=Path::new(a);
            let file=fs::File::open(path).map_err(|e|e.to_string())?;
            if file.metadata().map_err(|e|e.to_string())?.len() > 64*1024*1024 {
                return Err("Пакет больше 64 МБ".into());
            }
            let mut archive=zip::ZipArchive::new(file).map_err(|_|"Не удалось прочитать ZIP")?;
            if archive.len() == 0 || archive.len() > 24_000 { return Err("Неверное число файлов в архиве".into()); }
            let mut total=0_u64;
            let mut seen=std::collections::HashSet::new();
            let mut texture_names: Vec<String> = Vec::new();
            for i in 0..archive.len() {
                let item=archive.by_index(i).map_err(|e|e.to_string())?;
                let name=item.name().map_err(|e|e.to_string())?;
                if item.enclosed_name().is_none() || name.contains('\\') ||
                   item.unix_mode().is_some_and(|m| m & 0o170000 == 0o120000) ||
                   !seen.insert(name.to_ascii_lowercase()) {
                    return Err("Небезопасный путь или дублирующийся файл в архиве".into());
                }
                total=total.saturating_add(item.size());
                if total > 192*1024*1024 || item.size() > 32*1024*1024 {
                    return Err("Архив слишком большой после распаковки".into());
                }
                if op == 0 && !name.ends_with('/') {
                    texture_names.push(name.into_owned());
                }
            }
            match op {
                0 => {
                    let mf=archive.by_name("pack.mcmeta").map_err(|_|"В корне ZIP нет pack.mcmeta")?;
                    if mf.size() > 65_536 { return Err("Некорректный pack.mcmeta".into()); }
                    let mut raw=Vec::new();
                    mf.take(65_537).read_to_end(&mut raw).map_err(|e|e.to_string())?;
                    if !horizon_client::packs::catalog_resource_assets(&raw, &texture_names)? {
                        return Err("В пакете нет ресурсов для этой версии игры".into());
                    }
                    Ok(())
                }
                1 => horizon_shaders::Pack::open(path).map(|_|()).map_err(|e|e.to_string()),
                _ => horizon_shader_api::Pack::read(path).map(|_|()),
            }
        }
        _ => Err("Неизвестный тип дополнения".into()),
    }
}


/// Moves only a chosen ordinary file in the three add-on directories; never
/// follows symlinks or touches an existing world. A settings write failure
/// restores the file so the launcher does not claim it was removed.
fn remove_addon(root:&std::path::Path,op:i32,name:&str) -> Result<(),String> {
    use std::{fs,path::Path,sync::atomic::{AtomicU64,Ordering}};
    let (sub, suffixes):(&str,&[&str])=match op {
        4 => ("resourcepacks",&["zip"]),
        5 => ("shaderpacks",&["zip","hshader"]),
        6 => ("horizon-mods",&["hmod"]),
        _ => return Err("Неизвестный тип дополнения".into()),
    };
    if name.is_empty() || name.len()>160 || name.starts_with('.') ||
       name.chars().any(|c| c=='/' || c=='\\' || c.is_control()) ||
       !Path::new(name).extension().and_then(|v|v.to_str())
        .is_some_and(|ext| suffixes.iter().any(|allowed|ext.eq_ignore_ascii_case(allowed))) {
        return Err("Не удалось определить установленный файл.".into());
    }
    let folder=root.join(sub);
    let canonical=root.canonicalize().map_err(|e|e.to_string())?;
    if folder.canonicalize().ok().as_deref()!=Some(canonical.join(sub).as_path()) {
        return Err("Небезопасный путь к дополнению.".into());
    }
    let file=folder.join(name);
    if !fs::symlink_metadata(&file).map_err(|e|e.to_string())?.is_file() {
        return Err("Выбрано не обычное дополнение.".into());
    }
    static COUNT:AtomicU64=AtomicU64::new(0);
    let key=COUNT.fetch_add(1,Ordering::Relaxed);
    let stamp=std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default().as_nanos();
    let staged=folder.join(format!(".removed-{stamp}-{key}.tmp"));
    let setting_file = match op {
        4 => root.join("options.txt"),
        5 => root.join("horizon-graphics.txt"),
        _ => root.join("horizon-mods.txt"),
    };
    let old_text=if setting_file.exists() {
        Some(fs::read_to_string(&setting_file).map_err(|e|e.to_string())?)
    } else {None};
    let text=match op {
        4 => {
            let mut s=horizon_client::settings::Settings::load(&setting_file);
            let pack=format!("file/{name}");
            let before=s.resource_packs.len();
            s.resource_packs.retain(|p|p!=&pack);
            (before!=s.resource_packs.len()).then(||s.serialize())
        }
        5 => {
            let mut s=horizon_client::graphics::Graphics::load(root);
            if s.shader_pack == name { s.shader_pack.clear(); Some(s.serialize()) } else {None}
        }
        _ => {
            let mut s=horizon_client::mod_list::ModList::load(root);
            let id=horizon_mods::Package::read(&file).ok().map(|p|p.manifest.id);
            id.filter(|id|s.enabled.remove(id)).map(|_|s.serialize())
        }
    };
    let write_settings=|content:&str| -> std::io::Result<()> {
        let temp=root.join(format!(".catalog-settings-{stamp}-{key}.tmp"));
        let result=fs::write(&temp,content).and_then(|()|fs::rename(&temp,&setting_file));
        if result.is_err() {let _=fs::remove_file(temp);}
        result
    };
    fs::rename(&file,&staged).map_err(|e|e.to_string())?;
    if let Some(text)=text.as_deref() {
        if let Err(e)=write_settings(text) {
            let _=fs::rename(&staged,&file);
            return Err(e.to_string());
        }
    }
    if let Err(e)=fs::remove_file(&staged) {
        let _=fs::rename(&staged,&file);
        if text.is_some() {
            if let Some(old)=old_text {let _=write_settings(&old);}
            else {let _=fs::remove_file(setting_file);}
        }
        return Err(e.to_string());
    }
    Ok(())
}


/** Scope an install to its chosen content project. The upstream registry also contains
 * desktop-only projects which this pinned iOS engine cannot interpret. Keep the
 * schema and the entire revocation list, and pass the retained project through the
 * unmodified upstream parser and installer (including signature and file checks).
 */
fn registry_index_for_content(data: &str, id: &str) -> Result<horizon_mods::index::Index, String> {
    use serde::{Deserialize, Serialize};
    use serde_json::value::RawValue;
    #[derive(Deserialize, Serialize)]
    struct Envelope<'a> {
        schema: u32,
        #[serde(default)]
        generated: String,
        #[serde(borrow)]
        projects: Vec<&'a RawValue>,
        #[serde(default)]
        revoked: Vec<horizon_mods::index::Revoked>,
    }
    #[derive(Deserialize)]
    struct Identity<'a> {
        id: &'a str,
    }
    let mut index: Envelope<'_> = serde_json::from_str(data).map_err(|e| format!("mod index: {e}"))?;
    let mut selected = None;
    for raw in index.projects {
        let project: Identity<'_> = serde_json::from_str(raw.get()).map_err(|e| format!("mod index: {e}"))?;
        if project.id == id && selected.replace(raw).is_some() {
            return Err("Мод дублируется в Horizon Registry".into());
        }
    }
    index.projects = vec![selected.ok_or("Мод отсутствует в Horizon Registry")?];
    // Modpack/dependency-bearing entries fail closed if their other projects
    // are not present; this launcher only installs single content packages.
    let json = serde_json::to_string(&index).map_err(|e| format!("mod index: {e}"))?;
    let validated = horizon_mods::index::Index::parse(&json)?;
    if !validated.project(id).is_some_and(|p| p.kind == horizon_mods::index::Kind::Mod) {
        return Err("Здесь поддерживаются только совместимые файловые моды .hmod".into());
    }
    Ok(validated)
}

#[cfg(test)]
mod pe_registry_projection_tests {
    use super::registry_index_for_content;
    use serde_json::{json, Value};

    fn p(id: &str, kind: &str, name: &str) -> Value {
        json!({"id":id, "kind":kind, "name":id, "summary":"test", "license":"MIT",
               "source":"https://github.com/horizon-rust/horizon-mods",
               "versions":[{"version":"1.0", "api":"0.2", "game":"26.3",
                    "file":{"name":name,
                            "url":format!("https://github.com/horizon-rust/horizon-mods/releases/download/v1/{name}"),
                            "size":1, "sha256":"a".repeat(64)}}]})
    }

    #[test]
    fn unrelated_native_entry_no_longer_blocks_supported_content() {
        let data = json!({"schema":1,"projects":[p("3dskinlayers","native-mod","3dskinlayers.hmod"),
            p("one","mod","one.hmod"),p("two","mod","two.hmod"),p("three","mod","three.hmod")]});
        for id in ["one","two","three"] {
            let index = registry_index_for_content(&data.to_string(), id).unwrap();
            assert_eq!(index.projects.len(), 1);
            assert!(index.project(id).is_some());
        }
        assert!(registry_index_for_content(&data.to_string(), "3dskinlayers").is_err());
    }

    #[test]
    fn rejected_manifest_metadata_and_revocations_are_not_bypassed() {
        let project = p("one","mod","one.hmod");
        let mut data = json!({"schema":1, "projects":[project.clone()], "revoked":[{"id":"one","reason":"withdrawn"}]});
        let index = registry_index_for_content(&data.to_string(),"one").unwrap();
        assert!(index.revoked("one", &"a".repeat(64)).is_some());
        data["projects"][0]["versions"][0]["file"]["sha256"] = json!("invalid");
        assert!(registry_index_for_content(&data.to_string(),"one").is_err());
        data["projects"] = json!([project.clone(),project.clone()]);
        assert!(registry_index_for_content(&data.to_string(),"one").is_err());
        data["projects"] = json!([project]);
        data["schema"] = json!(999);
        assert!(registry_index_for_content(&data.to_string(),"one").is_err());
    }
}

/// Swift borrows exactly 64 initialized bytes for this synchronous main-thread call.
///
/// # Safety
/// A non-null pointer must be exclusively writable for all 64 bytes until return.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pe_party(op: i32, buf: *mut u8) -> i32 {
    if buf.is_null() {
        return -1;
    }
    let data = unsafe { &mut *buf.cast::<[u8; 64]>() };
    horizon_client::game::pe_party(op, data)
}
