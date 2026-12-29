#![allow(dead_code)]
mod config;
mod editor_bar;
mod host;
mod session;
use session::{Event, Frame, Package, Session, Update};
type Result<T> = std::result::Result<T, String>;
mod catalog {
    include!("under-test.rs");
    #[cfg(test)]
    mod tests {
        use super::*;
        use crate::{Event, Frame, Update};
        use std::{
            fs, thread,
            time::{Duration, Instant},
        };
        fn create(dir: &Path) -> (Session, u32) {
            let mut s = Session::default();
            let source = r#"local m=hv.module("test")
                local h=hv.hud(m,"count",0,0)
                local n=0
                hv.on(m,"draw",function() n=n+1;hv.text(h,0,0,"count"..n,13,0xffffffff) end)"#;
            let id = s.install(Package::raw("One", source).unwrap()).unwrap();
            commit(dir, &s, Change::Imported(id)).unwrap();
            (s, id)
        }
        fn poll(s: &mut Session, id: u32) -> Update {
            let start = Instant::now();
            loop {
                if let Some(u) = s.poll(id) {
                    return u;
                }
                assert!(start.elapsed() < Duration::from_secs(4));
                thread::sleep(Duration::from_millis(1));
            }
        }
        fn count(s: &mut Session, id: u32) -> String {
            s.send(id, Event::Draw, Frame::default()).unwrap();
            let Update::Frame(ops) = poll(s, id) else {
                panic!("no frame")
            };
            ops[0].text.clone()
        }
        #[test]
        fn io_failure_preserves_live_vm_and_previous_bytes() {
            let tmp = pe_registry_tempfile::tempdir().unwrap();
            let dir = tmp.path();
            let (mut s, id) = create(dir);
            let path = dir.join(FILE);
            let bytes = fs::read(&path).unwrap();
            s.enable(id).unwrap();
            assert!(matches!(poll(&mut s, id), Update::Ready(_)));
            assert_eq!(count(&mut s, id), "count1");
            let p = Package::raw("One", "return").unwrap();
            for c in [Change::Edit(id, &p), Change::Delete(id)] {
                assert_eq!(
                    commit_with(dir, &s, c, |_, _| Err(std::io::Error::from(
                        std::io::ErrorKind::PermissionDenied
                    )))
                    .unwrap_err(),
                    "Could not save scripts"
                );
                assert_eq!(bytes, fs::read(&path).unwrap());
            }
            assert_eq!(count(&mut s, id), "count2");
            commit(dir, &s, Change::Delete(id)).unwrap();
            s.remove(id);
            assert!(read(dir).unwrap().is_empty());
            assert!(s.send(id, Event::Draw, Frame::default()).is_err());
        }
        #[test]
        fn never_overwrite_a_foreign_change_or_a_missing_file() {
            let tmp = pe_registry_tempfile::tempdir().unwrap();
            let dir = tmp.path();
            let (s, id) = create(dir);
            let file = dir.join(FILE);
            let other = Package::raw("One", "-- edited externally").unwrap();
            fs::write(&file, serde_json::to_vec(&[other.clone()]).unwrap()).unwrap();
            assert_eq!(commit(dir, &s, Change::Delete(id)).unwrap_err(), CHANGED);
            assert_eq!(read(dir).unwrap()[0].source, other.source);
            fs::remove_file(&file).unwrap();
            assert_eq!(
                commit(dir, &s, Change::Edit(id, &other)).unwrap_err(),
                CHANGED
            );
            assert!(!file.exists());
        }
        #[test]
        fn corrupt_unknown_or_oversized_list_stays_intact() {
            let tmp = pe_registry_tempfile::tempdir().unwrap();
            let dir = tmp.path();
            let mut s = Session::default();
            let p = Package::raw("Ab", "return").unwrap();
            let id = s.install(p.clone()).unwrap();
            let file = dir.join(FILE);
            for bytes in [
                b"{garbage".to_vec(),
                serde_json::to_vec(&[Package {
                    version: 2,
                    ..p.clone()
                }])
                .unwrap(),
                serde_json::to_vec(&vec![p.clone(); 25]).unwrap(),
                serde_json::to_vec(&[Package {
                    source: "".into(),
                    ..p.clone()
                }])
                .unwrap(),
            ] {
                fs::write(&file, &bytes).unwrap();
                assert!(read(dir).is_err());
                assert!(commit(dir, &s, Change::Imported(id)).is_err());
                assert_eq!(bytes, fs::read(&file).unwrap());
            }
        }
        #[test]
        fn edit_then_delete_only_one_of_two_matching_titles() {
            let tmp = pe_registry_tempfile::tempdir().unwrap();
            let dir = tmp.path();
            let (mut s, id) = create(dir);
            let other = Package::raw("One", "-- two").unwrap();
            let next = s.install(other.clone()).unwrap();
            commit(dir, &s, Change::Imported(next)).unwrap();
            let new = Package::raw("One", "-- edited").unwrap();
            commit(dir, &s, Change::Edit(id, &new)).unwrap();
            s.edit(id, &new.source, false).unwrap();
            assert_eq!(read(dir).unwrap()[0].source, new.source);
            commit(dir, &s, Change::Delete(id)).unwrap();
            s.remove(id);
            let list = read(dir).unwrap();
            assert_eq!(list.len(), 1);
            assert_eq!(list[0].source, other.source);
        }
        #[cfg(unix)]
        #[test]
        fn list_symlink_and_directory_are_never_replaced() {
            let tmp = pe_registry_tempfile::tempdir().unwrap();
            let dir = tmp.path();
            let (s, id) = create(dir);
            let file = dir.join(FILE);
            let kept = dir.join("before");
            fs::rename(&file, &kept).unwrap();
            std::os::unix::fs::symlink(&kept, &file).unwrap();
            assert!(commit(dir, &s, Change::Delete(id)).is_err());
            assert!(file.is_symlink());
            fs::remove_file(&file).unwrap();
            fs::create_dir(&file).unwrap();
            assert!(commit(dir, &s, Change::Delete(id)).is_err());
            assert!(file.is_dir());
            assert!(fs::read(&kept).unwrap().len() > 100);
        }
    }
}
