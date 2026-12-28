
#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, os::unix::fs::symlink, path::PathBuf};
    const ID: &str = "01234567-89ab-cdef-0123-456789abcdef";
    const VALID: &[u8] = include_bytes!("test_pack.zip");

    struct Home(PathBuf);
    impl Home {
        fn new() -> Self {
            let name = format!("hpe-pack-test-{}-{:016x}", std::process::id(), RandomState::new().hash_one(std::time::Instant::now()));
            let root = std::env::temp_dir().join(name);
            fs::create_dir(&root).unwrap();
            fs::create_dir(root.join("Documents")).unwrap();
            fs::create_dir_all(root.join("Library/Caches/HorizonPE-v1/downloads").join(ID)).unwrap();
            Self(root)
        }
        fn pack(&self, bytes: &[u8]) -> PathBuf {
            let hash = format!("{:x}", Sha1::digest(bytes));
            let path = self.0.join("Library/Caches/HorizonPE-v1/downloads").join(ID).join(hash);
            fs::write(&path, bytes).unwrap();
            path
        }
        fn public(&self, path: &Path) -> PathBuf {
            self.0.join("Documents").join(DIRECTORY).join(format!("pack-{}.zip", path.file_name().unwrap().to_str().unwrap()))
        }
        fn stages_empty(&self) -> bool {
            let stage = self.0.join("Library/Caches/HorizonPE-v1").join(STAGING);
            !stage.exists() || fs::read_dir(stage).unwrap().next().is_none()
        }
    }
    impl Drop for Home {
        fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
    }

    #[test]
    fn actual_zip_copy_independent_and_repeat_deduplicated() {
        let home = Home::new();
        let pack = home.pack(VALID);
        assert_eq!(export_in(&home.0, &pack).unwrap(), Exported::Created);
        let copy = home.public(&pack);
        assert_eq!(fs::read(&copy).unwrap(), VALID);
        assert_ne!(fs::metadata(&copy).unwrap().ino(), fs::metadata(&pack).unwrap().ino());
        let before = fs::metadata(&copy).unwrap().ino();
        assert_eq!(export_in(&home.0, &pack).unwrap(), Exported::Existing);
        assert_eq!(fs::metadata(&copy).unwrap().ino(), before);
        assert!(home.stages_empty());
        fs::write(&copy, b"edited").unwrap();
        assert_eq!(fs::read(&pack).unwrap(), VALID);
        assert_eq!(export_in(&home.0, &pack).unwrap(), Exported::Existing);
        assert_eq!(fs::read(&copy).unwrap(), b"edited");
        fs::remove_file(&copy).unwrap();
        assert_eq!(fs::read(&pack).unwrap(), VALID);
        assert_eq!(export_in(&home.0, &pack).unwrap(), Exported::Created);
        assert_eq!(fs::read(&copy).unwrap(), VALID);
    }

    #[test]
    fn same_bytes_other_server_no_second_copy() {
        let home = Home::new();
        let pack = home.pack(VALID);
        assert_eq!(export_in(&home.0, &pack).unwrap(), Exported::Created);
        let other = pack.parent().unwrap().with_file_name("abcdefab-0123-4567-89ab-cdef01234567");
        fs::create_dir(&other).unwrap();
        let second = other.join(pack.file_name().unwrap());
        fs::copy(&pack, &second).unwrap();
        assert_eq!(export_in(&home.0, &second).unwrap(), Exported::Existing);
        assert_eq!(fs::read_dir(home.0.join("Documents").join(DIRECTORY)).unwrap().count(), 1);
    }

    #[test]
    fn bad_hash_fails_without_partial_export() {
        let home = Home::new();
        let pack = home.pack(VALID);
        fs::write(&pack, b"different contents").unwrap();
        assert!(export_in(&home.0,&pack).is_err());
        assert!(!home.public(&pack).exists());
        assert!(home.stages_empty());
    }
    #[test]
    fn source_outside_cache_rejected() {
        let home = Home::new();
        let doc = home.0.join("Documents").join("secret.zip");
        fs::write(&doc, VALID).unwrap();
        assert!(export_in(&home.0, &doc).is_err());
        assert!(!home.0.join("Documents").join(DIRECTORY).exists());
    }
    #[test]
    fn public_dir_symlink_rejected() {
        let home = Home::new();
        let pack = home.pack(VALID);
        let elsewhere = home.0.join("escape");
        fs::create_dir(&elsewhere).unwrap();
        symlink(&elsewhere, home.0.join("Documents").join(DIRECTORY)).unwrap();
        assert!(export_in(&home.0, &pack).is_err());
        assert_eq!(fs::read_dir(elsewhere).unwrap().count(), 0);
        assert_eq!(fs::read(pack).unwrap(), VALID);
    }
    #[test]
    fn malicious_destination_link_or_directory_preserved() {
        let home = Home::new();
        let pack = home.pack(VALID);
        let dst = home.public(&pack);
        fs::create_dir(dst.parent().unwrap()).unwrap();
        let other = home.0.join("do-not-touch");
        fs::write(&other, b"guard").unwrap();
        symlink(&other,&dst).unwrap();
        assert_eq!(export_in(&home.0, &pack).unwrap(), Exported::Existing);
        assert_eq!(fs::read(&other).unwrap(), b"guard");
        fs::remove_file(&dst).unwrap();
        fs::create_dir(&dst).unwrap();
        assert_eq!(export_in(&home.0, &pack).unwrap(), Exported::Existing);
        assert!(dst.is_dir());
    }
    #[test]
    fn hardlinked_source_rejected() {
        let home = Home::new();
        let pack = home.pack(VALID);
        fs::hard_link(&pack, home.0.join("another-link")).unwrap();
        assert!(export_in(&home.0,&pack).is_err());
        assert!(!home.public(&pack).exists());
    }
    #[test]
    fn stage_directory_symlink_rejected() {
        let home = Home::new();
        let pack = home.pack(VALID);
        let elsewhere = home.0.join("escape");
        fs::create_dir(&elsewhere).unwrap();
        symlink(&elsewhere, home.0.join("Library/Caches/HorizonPE-v1").join(STAGING)).unwrap();
        assert!(export_in(&home.0, &pack).is_err());
        assert!(!home.public(&pack).exists());
        assert_eq!(fs::read_dir(elsewhere).unwrap().count(), 0);
    }
    #[test]
    fn runtime_downloads_alias_resolves_to_fixed_cache() {
        let home = Home::new();
        let pack = home.pack(VALID);
        let runtime = home.0.join("Library/Application Support/HorizonRuntime-v1");
        fs::create_dir_all(&runtime).unwrap();
        symlink("../../Caches/HorizonPE-v1/downloads",runtime.join("downloads")).unwrap();
        let alias = runtime.join("downloads").join(ID).join(pack.file_name().unwrap());
        assert_eq!(export_in(&home.0, &alias).unwrap(), Exported::Created);
        assert_eq!(fs::read(home.public(&pack)).unwrap(), VALID);
    }
}
