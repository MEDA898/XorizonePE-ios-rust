use fastanvil::Region;
use fastnbt::Value;
use hpe_legacy_lab::{anvil, Session, World};
use std::{
    fs,
    io::{Cursor, Read},
    path::PathBuf,
    sync::atomic::{AtomicU64, Ordering},
};

struct Scratch(PathBuf);
impl Scratch {
    fn new() -> Self {
        static N: AtomicU64 = AtomicU64::new(0);
        let path = std::env::temp_dir().join(format!(
            "legacy-{}-{}",
            std::process::id(),
            N.fetch_add(1, Ordering::Relaxed)
        ));
        fs::create_dir(&path).unwrap();
        Self(path)
    }
    fn region(&self) -> PathBuf {
        self.0
            .join("HorizonLegacyLab/1.12.2/worlds/0000000000000001/region/r.0.0.mca")
    }
}
impl Drop for Scratch {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.0).unwrap();
    }
}

#[test]
fn edit_move_save_reopen_and_independent_anvil_reader() {
    let root = Scratch::new();
    let mut s = Session::create(&root.0, 1, -87887).unwrap();
    let begin = s.world.pose();
    assert_eq!(begin.y, 31.0);
    assert!(!s.world.edit(255));
    assert!(s.world.edit(4));
    assert_eq!(s.world.block(32, 31, 29), Some(4));
    assert!(s.world.edit(0));
    assert_eq!(s.world.block(32, 31, 29), Some(0));
    assert!(s.world.edit(5));
    s.world.advance(0.1, 1.0, 0.0, 0.5, -0.01, false);
    let pose = s.world.pose();
    assert_ne!(pose, begin);
    s.save().unwrap();
    drop(s);
    let reopened = Session::open(&root.0, 1).unwrap();
    assert_eq!(reopened.world.block(32, 31, 29), Some(5));
    assert_eq!(reopened.world.seed(), -87887);
    assert_eq!(reopened.world.pose(), pose);
    let raw = fs::read(root.region()).unwrap();
    let mut reader = Region::from_stream(Cursor::new(&raw)).unwrap();
    for x in 0..4 {
        for z in 0..4 {
            let decoded = reader.read_chunk(x, z).unwrap().unwrap();
            let data: Value = fastnbt::from_bytes(&decoded).unwrap();
            let Value::Compound(map) = data else {
                panic!("missing chunk")
            };
            assert_eq!(map["DataVersion"], Value::Int(1343));
            let chunk = anvil::read_chunk(&mut Cursor::new(&raw), x as i32, z as i32).unwrap();
            for y in 0..55 {
                let actual = chunk.block(0, y, 13).unwrap();
                assert_eq!(
                    actual,
                    (
                        reopened
                            .world
                            .block((x * 16) as i32, y as i32, (z * 16 + 13) as i32)
                            .unwrap() as u16,
                        0
                    )
                );
            }
        }
    }
    let mut meta = Vec::new();
    flate2::read::GzDecoder::new(
        fs::File::open(
            root.region()
                .parent()
                .unwrap()
                .parent()
                .unwrap()
                .join("level.dat"),
        )
        .unwrap(),
    )
    .read_to_end(&mut meta)
    .unwrap();
    let Value::Compound(m) = fastnbt::from_bytes(&meta).unwrap() else {
        panic!()
    };
    let Value::Compound(h) = &m["Data"] else {
        panic!()
    };
    assert_eq!(h["RandomSeed"], Value::Long(-87887));
    assert_eq!(h["DataVersion"], Value::Int(1343));
}

#[test]
fn stale_session_collision_corruption_isolation() {
    let root = Scratch::new();
    let other = root.0.join("26.3/saves/my-world");
    fs::create_dir_all(&other).unwrap();
    let sentinel = other.join("level.dat");
    fs::write(&sentinel, b"untouched").unwrap();
    assert!(Session::open(&root.0, 1).is_err());
    let mut s = Session::create(&root.0, 1, 7).unwrap();
    assert!(Session::create(&root.0, 1, 8).is_err());
    let mut stale = Session::open(&root.0, 1).unwrap();
    assert!(s.world.edit(1));
    s.save().unwrap();
    assert!(stale.save().is_err());
    let mut raw = fs::read(root.region()).unwrap();
    raw.truncate(8195);
    fs::write(root.region(), &raw).unwrap();
    assert!(Session::open(&root.0, 1).is_err());
    assert!(s.save().is_err());
    assert_eq!(fs::read(root.region()).unwrap(), raw);
    assert_eq!(fs::read(sentinel).unwrap(), b"untouched");
}

#[cfg(unix)]
#[test]
fn symlink_refused() {
    let root = Scratch::new();
    let other = Scratch::new();
    std::os::unix::fs::symlink(&other.0, root.0.join("HorizonLegacyLab")).unwrap();
    assert!(Session::create(&root.0, 1, 7).is_err());
    assert!(fs::read_dir(&other.0).unwrap().next().is_none());
}

#[test]
fn deterministic_hills_motion_jump_and_wall() {
    let mut a = World::generate(1);
    let b = World::generate(1);
    let c = World::generate(2);
    let mut diff = 0;
    for z in 0..64 {
        for x in 0..64 {
            assert_eq!(a.block(x, 30, z), b.block(x, 30, z));
            diff += usize::from(a.block(x, 30, z) != c.block(x, 30, z));
        }
    }
    assert!(diff > 200);
    let initial = a.pose();
    a.advance(f32::NAN, 0., 0., 0., 0., false);
    assert_eq!(a.pose(), initial);
    a.advance(0.1, 0., 0., 0., 0., true);
    assert!(a.pose().y > initial.y);
    for _ in 0..14 {
        a.advance(0.1, 0., 0., 0., 0., false);
    }
    assert_eq!(a.pose().y, initial.y);
    assert!(a.edit(1));
    for _ in 0..100 {
        a.advance(0.1, 0., 1., 0., 0., false);
    }
    assert!((30.29..30.34).contains(&a.pose().z));
    assert_eq!(a.block(-1, 30, 0), None);
    assert_eq!(a.block(0, 256, 0), None);
}
