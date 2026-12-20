// Official signed registry, limited to packages this PE bridge can validate.
use pe_registry_sign::{dist::{self, Kind}, dist_store, sha256_hex};
use serde_json::Value;
use std::{fs, io::{Read, Write}, path::Path};
use pe_registry_url::Url;

const BASE: &str = "https://dl.playhorizon.dev/{tag}/{file}";
const MAX_ASSET: usize = 32 * 1024 * 1024;
const MAX_PREFLIGHT: usize = 12;
const MAX_TOTAL: usize = 64 * 1024 * 1024;
use horizon_mods::index::{self, Index, Kind as PackageKind};
use serde::{Deserialize, Serialize};

#[derive(Deserialize)]
struct Request {
    tab: u8,
    #[serde(default)]
    query: String,
    #[serde(default)]
    id: String,
    #[serde(default)]
    version: String,
    #[serde(default)]
    hash: String,
}

#[derive(Serialize)]
struct Card {
    id: String,
    title: String,
    description: String,
    author: String,
    version: String,
    hash: String,
    filename: String,
    icon: Option<String>,
    screenshots: Vec<String>,
    installed: bool,
}

fn get(url: &str, cap: usize, asset: bool) -> Result<Vec<u8>, String> {
    let agent = ureq::AgentBuilder::new().redirects(0)
        .timeout(std::time::Duration::from_secs(8)).build();
    let mut url = Url::parse(url).map_err(|e| e.to_string())?;
    for _ in 0..3 {
        let trusted = if asset {
            match url.host_str() {
                Some("github.com") => url.path().split('/').filter(|p| !p.is_empty())
                    .collect::<Vec<_>>().get(2..4) == Some(&["releases", "download"][..]),
                Some("release-assets.githubusercontent.com") => true,
                Some("dl.playhorizon.dev") => url.path().starts_with("/mods/"),
                _ => false,
            }
        } else { url.host_str() == Some("dl.playhorizon.dev") };
        if !trusted || url.scheme() != "https" || url.port().is_some()
            || !url.username().is_empty() || url.password().is_some() || url.fragment().is_some() {
            return Err("Недоверенный адрес дополнения Horizon.".into());
        }
        let response = agent.get(url.as_str()).set("User-Agent", "HorizonPE-Registry/1")
            .call().map_err(|_| "Не удалось получить файл Horizon.")?;
        if asset && matches!(response.status(), 301 | 302 | 303 | 307 | 308) {
            url = url.join(response.header("Location").ok_or("Недопустимый адрес перенаправления.")?)
                .map_err(|e| e.to_string())?;
            continue;
        }
        if response.status() != 200 { return Err("Каталог Horizon не ответил.".into()); }
        let mut bytes = Vec::new();
        response.into_reader().take(cap.saturating_add(1) as u64).read_to_end(&mut bytes)
            .map_err(|e| e.to_string())?;
        if bytes.len() > cap { return Err("Файл Horizon превышает допустимый размер.".into()); }
        return Ok(bytes);
    }
    Err("Слишком много перенаправлений Horizon.".into())
}

fn target(kind: &PackageKind, tab: u8) -> Option<(&'static str, &'static str, i32)> {
    match (tab, kind) {
        (0, PackageKind::ResourcePack) => Some(("resourcepacks", "zip", 0)),
        (1, PackageKind::ShaderPack) => Some(("shaderpacks", "zip", 1)),
        (1, PackageKind::Shader) => Some(("shaderpacks", "hshader", 2)),
        (2, PackageKind::Mod) => Some(("horizon-mods", "hmod", 7)),
        _ => None,
    }
}

fn candidates(raw: &Value, request: &Request) -> Result<Vec<Index>, String> {
    let bad = || "Некорректный формат подписанного каталога Horizon.".to_owned();
    if raw["schema"] != 1 { return Err(bad()); }
    let projects = raw["projects"].as_array().ok_or_else(bad)?;
    let revoked = raw["revoked"].as_array().ok_or_else(bad)?;
    let query=request.query.to_lowercase();
    let mut ids=std::collections::BTreeMap::new();
    for p in projects {
        if let Some(id)=p["id"].as_str() { *ids.entry(id).or_insert(0_u32) += 1; }
    }
    let mut output = Vec::new();
    for project in projects {
        let Some(id) = project["id"].as_str() else { continue; };
        if !index::valid_id(id) || id == "orbital" || ids.get(id) != Some(&1)
            || (!request.id.is_empty() && id != request.id) { continue; }
        let name=project["name"].as_str().unwrap_or_default();
        if !query.is_empty() && !name.to_lowercase().contains(&query) && !id.contains(&query) { continue; }
        let Some(versions)=project["versions"].as_array() else { continue; };
        for version in versions {
            let hash=version["file"]["sha256"].as_str().unwrap_or_default();
            if version["game"] != "26.3" ||
                (!request.version.is_empty() && (version["version"] != request.version || hash != request.hash)) ||
                revoked.iter().any(|r| r["sha256"].as_str()==Some(hash)
                    || (r["id"]==id && r["sha256"].is_null())) { continue; }
            let mut selected=project.clone();
            selected["versions"]=serde_json::json!([version]);
            let Ok(idx)=Index::parse(&serde_json::json!({
                "schema":1,"generated":raw["generated"].as_str().unwrap_or_default(),
                "projects":[selected],"revoked":revoked
            }).to_string()) else { continue; };
            let Some(p)=idx.project(id) else { continue; };
            let Some(v)=p.versions.first() else { continue; };
            let Some((_, ext, _))=target(&p.kind, request.tab) else { continue; };
            if !v.requires.is_empty() || v.file.size == 0 || v.file.size > MAX_ASSET as u64
                || !v.file.name.ends_with(&format!(".{ext}")) ||
                (request.tab == 2 && (v.api != "0.2" || v.api_level.is_some())) { continue; }
            output.push(idx);
            break;
        }
    }
    Ok(output)
}

// Keep every unrelated line byte-for-byte, including Orbital and keybinds.
fn enabled_settings(old: &str, id: &str) -> String {
    let key=format!("mod.{id}");
    let mut next=old.split_inclusive('\n').filter(|line| {
        !line.split_once(':').is_some_and(|(k,_)| k.trim()==key)
    }).collect::<String>();
    if !next.is_empty() && !next.ends_with('\n') { next.push('\n'); }
    next.push_str(&format!("{key}:true\n"));
    next
}

fn prepare_activation(root: &Path,id: &str) -> Result<(pe_registry_tempfile::NamedTempFile,std::path::PathBuf),String> {
    let setting=root.join("horizon-mods.txt");
    let old=match setting.symlink_metadata() {
        Ok(meta) if meta.is_file() && meta.len()<=1024*1024 =>
            fs::read_to_string(&setting).map_err(|e|e.to_string())?,
        Err(e) if e.kind()==std::io::ErrorKind::NotFound => String::new(),
        _ => return Err("Не удалось безопасно прочитать настройки модов.".into()),
    };
    let mut stage=pe_registry_tempfile::NamedTempFile::new_in(root).map_err(|e|e.to_string())?;
    stage.write_all(enabled_settings(&old,id).as_bytes())
        .and_then(|_|stage.as_file().sync_all()).map_err(|e|e.to_string())?;
    Ok((stage,setting))
}

pub(super) fn run(documents: &Path, request: &str, install: bool) -> Result<String, String> {
    if request.len()>2048 { return Err("Слишком длинный запрос каталога.".into()); }
    let request: Request = serde_json::from_str(request).map_err(|_| "Некорректный запрос каталога.")?;
    if request.tab>2 || (install && (request.id.is_empty() || request.version.is_empty() || request.hash.len()!=64)) {
        return Err("Не указано проверенное дополнение.".into());
    }
    static INSTALL: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _install_guard = if install {
        Some(INSTALL.lock().map_err(|_| "Установщик дополнений недоступен.")?)
    } else { None };
    let root = documents.canonicalize().map_err(|e| e.to_string())?;
    // Do not put the anti-rollback record in user-visible Documents.
    let state = root.parent().ok_or("Некорректная папка приложения.")?
        .join("Library").join("Application Support").join("HorizonRegistryV2");
    fs::create_dir_all(&state).map_err(|e| e.to_string())?;
    if state.canonicalize().ok().as_deref() != Some(state.as_path()) {
        return Err("Небезопасный путь к локальному каталогу.".into());
    }
    let anchor = dist_store::Anchor::built_in();
    let feed = dist::fill(BASE, "dist", "registry.json");
    let mut fetched = None;
    dist_store::refresh(&state, &anchor, &[BASE.to_owned()], |url, cap| {
        let result = get(url, cap, false)?;
        if url == feed { fetched = Some(result.clone()); }
        Ok(result)
    })?;
    dist_store::with_snapshot(&state, &anchor, |state| {
        let state = state?;
        let accepted = state.list(Kind::Registry)?;
        let current = dist::check_list(Kind::Registry,
            &fetched.ok_or("Подписанный каталог Horizon недоступен.")?, &state.roles)?;
        if current.epoch != accepted.epoch || current.seq != accepted.seq
            || current.digest != accepted.digest {
            return Err("Каталог Horizon устарел.".into());
        }
        let registry = state.registry()?;
        let cap = usize::try_from(registry.index.size).map_err(|e| e.to_string())?;
        if cap > 16 * 1024 * 1024 { return Err("Каталог Horizon слишком большой.".into()); }
        let index = registry.bases.iter().find_map(|base| {
            let bytes = get(&dist::fill(base, "objects", &registry.index.sha256), cap, false).ok()?;
            (bytes.len() == cap && sha256_hex(&bytes) == registry.index.sha256).then_some(bytes)
        }).ok_or("Не удалось подтвердить содержимое каталога Horizon.")?;
        let index = serde_json::from_slice(&index).map_err(|e| e.to_string())?;
        let candidates = candidates(&index,&request)?;
        // This JSON has already been checked against the signed registry pin.
        // Extract optional artwork without widening the package capability.
        let artwork = index["projects"].as_array().into_iter().flatten()
            .filter_map(|p| Some((p["id"].as_str()?,p)))
            .collect::<std::collections::BTreeMap<_,_>>();
        let mut cards = Vec::new();
        let mut total = 0_usize;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(30);
        for idx in candidates.into_iter().take(MAX_PREFLIGHT) {
            if !install && std::time::Instant::now() >= deadline { break; }
            let p = &idx.projects[0];
            let v = &p.versions[0];
            let size=v.file.size as usize;
            if total.saturating_add(size)>MAX_TOTAL { continue; }
            total += size;
            let (sub, ext, op) = target(&p.kind,request.tab).ok_or("Неподдерживаемый тип.")?;
            let filename=format!("horizon-{}.{ext}",p.id);
            let folder=root.join(sub);
            let result=(|| -> Result<bool, String> {
                if install { fs::create_dir_all(&folder).map_err(|e| e.to_string())?; }
                if folder.exists() && folder.canonicalize().ok().as_deref()!=Some(folder.as_path()) {
                    return Err("Небезопасный путь к дополнениям.".into());
                }
                let destination=folder.join(&filename);
                let present=destination.symlink_metadata().ok();
                if let Some(meta)=present {
                    if !meta.is_file() || meta.len()!=v.file.size {
                        return Err("Другое дополнение уже занимает этот путь.".into());
                    }
                    index::check_file(&idx,p,v,&destination)?;
                    super::addon_action(op,destination.to_str().ok_or("Некорректный путь.")?,"")?;
                    return Ok(true);
                }
                let temp_root = if install { &folder } else { &state.dir };
                let staged = pe_registry_tempfile::Builder::new().prefix(".horizon-stage-")
                    .tempdir_in(temp_root).map_err(|e| e.to_string())?;
                let path=staged.path().join(&filename);
                let archive=get(&v.file.url,size,true)?;
                if archive.len()!=size || sha256_hex(&archive)!=v.file.sha256 {
                    return Err("Файл дополнения Horizon не прошёл проверку.".into());
                }
                let mut file=fs::OpenOptions::new().create_new(true).write(true)
                    .open(&path).map_err(|e| e.to_string())?;
                file.write_all(&archive).and_then(|_|file.sync_all()).map_err(|e| e.to_string())?;
                drop(file);
                super::addon_action(op,path.to_str().ok_or("Некорректный путь.")?,"")?;
                index::check_file(&idx,p,v,&path)?;
                if install {
                    if request.tab==2 {
                        for other in fs::read_dir(&folder).map_err(|e|e.to_string())? {
                            let other=other.map_err(|e|e.to_string())?.path();
                            if other.extension().and_then(|e|e.to_str())==Some("hmod") &&
                                other.symlink_metadata().is_ok_and(|m|m.is_file() && m.len()<=MAX_ASSET as u64) &&
                                horizon_mods::Package::read(&other).is_ok_and(|m|m.manifest.id==p.id) {
                                return Err("Другая копия мода уже установлена. Сначала удали её.".into());
                            }
                        }
                    }
                    let activation=if request.tab==2 { Some(prepare_activation(&root,&p.id)?) } else { None };
                    fs::hard_link(&path,&destination).map_err(|e| e.to_string())?;
                    if let Some((stage,setting))=activation {
                        if let Err(e)=stage.persist(&setting) {
                            fs::remove_file(&destination).map_err(|rollback|
                                format!("Ошибка включения и отмены установки: {rollback}"))?;
                            return Err(format!("Мод не включён, установка отменена: {}",e.error));
                        }
                    }
                }
                Ok(install)
            })();
            let installed=if install { result? } else if let Ok(value)=result { value } else { continue; };
            let image_meta = artwork.get(p.id.as_str()).copied();
            let icon = image_meta.and_then(|m| m["icon"].as_str())
                .filter(|url| url.len() <= 350).map(str::to_owned);
            let screenshots = image_meta.and_then(|m| m["screenshots"].as_array())
                .into_iter().flatten().take(8).filter_map(Value::as_str)
                .filter(|url| url.len() <= 350).map(str::to_owned).collect();
            cards.push(Card { id:p.id.clone(),title:p.name.clone(),description:p.summary.clone(),
                author:p.authors.join(", "),version:v.version.clone(),hash:v.file.sha256.clone(),
                filename,icon,screenshots,installed });
        }
        if install && cards.len()!=1 { return Err("Проверенная версия больше недоступна.".into()); }
        serde_json::to_string(&cards).map_err(|e| e.to_string())
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const HASH: &str = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    fn project(id: &str, kind: &str, extension: &str) -> Value {
        json!({
            "id":id,"kind":kind,"name":id,"summary":"test","license":"MIT",
            "source":"https://github.com/horizon-rust/horizon-mods",
            "versions":[{"version":"1","api":"0.2","game":"26.3","file":{
                "name":format!("test.{extension}"),"size":110,"sha256":HASH,
                "url":"https://github.com/horizon-rust/horizon-mods/releases/download/v1/test"
            }}]
        })
    }

    fn request(tab: u8) -> Request {
        Request { tab, query:String::new(),id:String::new(),version:String::new(),hash:String::new() }
    }

    #[test]
    fn activation_leaves_other_mods_and_keys_intact() {
        let old="mod.orbital:true\nmod.fences:false\nkey.other.jump:key.keyboard.x";
        assert_eq!(enabled_settings(old,"fences"),
            "mod.orbital:true\nkey.other.jump:key.keyboard.x\nmod.fences:true\n");
    }

    #[test]
    fn only_supported_classes_appear() {
        let data=json!({"schema":1,"revoked":[],"projects":[
            project("fences","mod","hmod"),project("skin","resourcepack","zip"),
            project("glow","shader","hshader"),project("legacy","shaderpack","zip"),
            project("desktop","native-mod","hnmod"),project("orbital","mod","hmod")
        ]});
        for (tab,count) in [(0,1),(1,2),(2,1)] {
            assert_eq!(candidates(&data,&request(tab)).unwrap().len(),count);
        }
    }

    #[test]
    fn altered_or_stale_selection_is_not_installable() {
        let mut data=json!({"schema":1,"revoked":[],"projects":[project("fences","mod","hmod")]});
        let mut selected=request(2);
        selected.id="fences".to_owned();
        selected.version="1".to_owned();
        selected.hash="f".repeat(64);
        assert!(candidates(&data,&selected).unwrap().is_empty());
        selected.hash=HASH.to_owned();
        assert_eq!(candidates(&data,&selected).unwrap().len(),1);
        data["revoked"]=json!([{"id":"fences","reason":"test","sha256":HASH}]);
        assert!(candidates(&data,&selected).unwrap().is_empty());
    }
}
