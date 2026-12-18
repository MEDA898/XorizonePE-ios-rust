//! Shared installer for local and downloaded Horizon resource archives.
use std::{
    collections::HashSet,
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    path::{Component, Path, PathBuf},
};

const MAX_ZIP: u64 = 1 << 30;
const MAX_TOTAL: u64 = 5 << 29;
const MAX_ENTRY: u64 = 300 << 20;
const MAX_COUNT: usize = 90_000;
const MANIFEST: &str = "horizon-resources.json";
const REQUIRED: &[&str] = &[
    MANIFEST, "facts.json", "block-tags.json", "items.json", "registries.json",
    "cached-collision.nbt", "assets/minecraft/textures/block/stone.png",
    "assets/minecraft/font/default.json", "assets/minecraft/sounds.json",
    "data/minecraft/dimension_type/overworld.json",
];

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn check_manifest(bytes: &[u8]) -> Result<()> {
    let v: serde_json::Value = serde_json::from_slice(bytes)?;
    if v["schema"] != 7 || v["minecraft"] != "26.3" || v["data_version"] != 5023 {
        return Err("Нужен пакет Horizon для Java 26.3 (схема 7, данные 5023).".into());
    }
    Ok(())
}

fn check_cancel(cancelled: &mut impl FnMut() -> bool) -> Result<()> {
    if cancelled() {
        return Err(io::Error::from(io::ErrorKind::Interrupted).into());
    }
    Ok(())
}

pub(super) fn unpack(
    source: &Path, destination: &Path, mut on_phase: impl FnMut(i32, u64, u64),
    mut cancelled: impl FnMut() -> bool,
) -> Result<()> {
    check_cancel(&mut cancelled)?;
    on_phase(0, 0, 0);
    let source = File::open(source)?;
    let len = source.metadata()?.len();
    if len == 0 || len > MAX_ZIP { return Err("ZIP слишком большой или пуст.".into()); }
    let mut zip = zip::ZipArchive::new(source)?;
    if zip.len() > MAX_COUNT { return Err("В ZIP слишком много файлов.".into()); }
    let mut manifest = None;
    for i in 0..zip.len() {
        check_cancel(&mut cancelled)?;
        let f = zip.by_index(i)?;
        if f.is_dir() { continue; }
        let Some(p) = f.enclosed_name().map(|p| p.to_path_buf()) else { return Err("В ZIP найден небезопасный путь.".into()); };
        if p.components().any(|c| c.as_os_str()=="__MACOSX") { continue; }
        if p.file_name().and_then(|n| n.to_str()) == Some(MANIFEST) {
            if manifest.is_some() || f.size()>128*1024 { return Err("В ZIP должен быть один манифест ресурсов.".into()); }
            let mut data = Vec::new();
            f.take(128*1024+1).read_to_end(&mut data)?;
            check_manifest(&data)?;
            manifest = p.parent().map(Path::to_path_buf);
        }
    }
    let prefix = manifest.ok_or("В ZIP не найден horizon-resources.json.")?;
    let mut names = HashSet::new();
    let mut entries: Vec<(usize,PathBuf)> = Vec::new();
    let mut total = 0u64;
    let mut has_worldgen = false;
    for i in 0..zip.len() {
        check_cancel(&mut cancelled)?;
        let f = zip.by_index(i)?;
        if f.is_dir() { continue; }
        let p = f.enclosed_name().ok_or("В ZIP найден небезопасный путь.")?.to_path_buf();
        let Ok(p) = p.strip_prefix(&prefix) else { continue; };
        let mut parts = p.components();
        let Some(Component::Normal(first)) = parts.next() else { continue; };
        let Some(first) = first.to_str() else { continue; };
        if p.components().any(|c| !matches!(c,Component::Normal(_))) || p.to_string_lossy().contains('\\') {
            return Err("В ZIP найден небезопасный путь.".into());
        }
        if p.components().any(|c| c.as_os_str()=="__MACOSX" || c.as_os_str().to_string_lossy().starts_with('.')) { continue; }
        if ["saves","mods","logs","resourcepacks","shaderpacks","screenshots"].contains(&first) { continue; }
        if parts.next().is_none() {
            if !["json","nbt","png","mcmeta"].contains(&p.extension().and_then(|v|v.to_str()).unwrap_or("")) { continue; }
        } else if !["assets","data","worldgen","biome-parameters"].contains(&first) { continue; }
        let unix_type = f.unix_mode().unwrap_or(0) & 0o170000;
        if unix_type != 0 && unix_type != 0o100000 { return Err("ZIP содержит ссылку или специальный файл.".into()); }
        if f.size() > MAX_ENTRY { return Err("Один файл внутри ZIP слишком большой.".into()); }
        total = total.checked_add(f.size()).filter(|v| *v <= MAX_TOTAL).ok_or("Распакованный пакет слишком большой.")?;
        if !names.insert(p.as_os_str().to_string_lossy().to_lowercase()) { return Err("ZIP содержит дубликаты файлов.".into()); }
        if first=="worldgen" { has_worldgen=true; }
        entries.push((i,p.to_owned()));
    }
    if !has_worldgen || REQUIRED.iter().any(|p| !names.contains(*p)) {
        return Err("ZIP неполный: нужны ресурсы, звуки, шрифт и данные генерации Horizon 26.3.".into());
    }
    check_cancel(&mut cancelled)?;
    fs::create_dir(destination)?;
    let result = (|| -> Result<()> {
        let mut written = 0u64;
        let mut last_pct = None;
        on_phase(1,0,total);
        let mut buf = vec![0u8; 128*1024];
        for (i,p) in entries {
            check_cancel(&mut cancelled)?;
            let f = zip.by_index(i)?;
            let expected = f.size();
            let out = destination.join(p);
            fs::create_dir_all(out.parent().ok_or("Некорректный путь распаковки.")?)?;
            let mut w = OpenOptions::new().write(true).create_new(true).open(out)?;
            let mut f = f.take(expected+1);
            let mut n = 0u64;
            loop {
                check_cancel(&mut cancelled)?;
                let read = f.read(&mut buf)?;
                if read==0 {break}
                n += read as u64;
                if n>expected {return Err("Размер файла не совпадает с ZIP.".into())}
                w.write_all(&buf[..read])?;
                written += read as u64;
                let pct=written*100/(total.max(1));
                if last_pct!=Some(pct) {
                    on_phase(1,written,total);
                    last_pct=Some(pct);
                }
            }
            if n!=expected {return Err(io::Error::from(io::ErrorKind::UnexpectedEof).into())}
        }
        check_cancel(&mut cancelled)?;
        on_phase(2,total,total);
        Ok(())
    })();
    if result.is_err() { let _=fs::remove_dir_all(destination); }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{cell::Cell, process::Command, time::{SystemTime, UNIX_EPOCH}};

    struct Fixture(PathBuf);
    impl Fixture {
        fn create() -> Self {
            let time = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
            let base = std::env::temp_dir().join(format!("horizon-resource-test-{}-{time}", std::process::id()));
            fs::create_dir(&base).unwrap();
            let paths = REQUIRED.join("\n");
            let python = r#"
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], 'w', compression=zipfile.ZIP_DEFLATED) as z:
    for name in sys.argv[2].splitlines():
        content = '{"schema":7,"minecraft":"26.3","data_version":5023}' if name == 'horizon-resources.json' else 'test'
        z.writestr('package/' + name, content)
    z.writestr('package/assets/test/padding.bin', b'x' * (1 << 20))
    z.writestr('package/worldgen/synthetic.json', '{}')
    z.writestr('package/saves/untouched.json', '{}')
"#;
            let good = Command::new("python3").arg("-c").arg(python)
                .arg(base.join("source.zip")).arg(paths).status().unwrap();
            assert!(good.success());
            Self(base)
        }
    }
    impl Drop for Fixture {
        fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
    }

    #[test]
    fn cancelled_during_extraction_removes_the_entire_staging_directory() {
        let f = Fixture::create();
        let staging = f.0.join("staging");
        let installed = f.0.join("installed");
        fs::create_dir(&installed).unwrap();
        fs::write(installed.join("preserve.txt"), b"original").unwrap();
        let observed_real_progress = Cell::new(false);
        let result = unpack(&f.0.join("source.zip"), &staging, |phase, done, _| {
            if phase == 1 && done > 0 { observed_real_progress.set(true); }
        }, || observed_real_progress.get());
        assert!(observed_real_progress.get());
        assert!(result.unwrap_err().downcast_ref::<io::Error>().is_some_and(|e| e.kind() == io::ErrorKind::Interrupted));
        assert!(!staging.exists());
        assert_eq!(fs::read(installed.join("preserve.txt")).unwrap(), b"original");
    }

    #[test]
    fn checked_package_reports_real_progress_and_does_not_import_saves() {
        let f = Fixture::create();
        let staging = f.0.join("staging");
        let mut newest = None;
        unpack(&f.0.join("source.zip"), &staging, |phase, done, total| {
            newest = Some((phase,done,total));
        }, || false).unwrap();
        let (phase, done, total) = newest.unwrap();
        assert_eq!(phase, 2);
        assert!(total >= 1 << 20);
        assert_eq!(done,total);
        assert!(staging.join(MANIFEST).is_file());
        assert!(!staging.join("saves").exists());
    }
}
