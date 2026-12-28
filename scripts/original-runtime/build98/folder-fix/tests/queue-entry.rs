
#[cfg(feature="fixture_export")]
#[test]
fn actual_queue_exports_only_validated_files_never_reads_public_copy() {
    // One isolated synthetic sandbox; no real user data, no network beyond loopback.
    let home=PathBuf::from(std::env::var_os("HOME").unwrap());
    assert!(home.ends_with("queue-home"));
    let dir=home.join("Library/Caches/HorizonPE-v1/downloads");
    let runtime=home.join("Library/Application Support/HorizonRuntime-v1");
    fs::create_dir_all(&runtime).unwrap();
    let alias=runtime.join("downloads");
    std::os::unix::fs::symlink("../../Caches/HorizonPE-v1/downloads", &alias).unwrap();
    fs::create_dir_all(&dir).unwrap();
    let docs=home.join("Documents");fs::create_dir_all(&docs).unwrap();
    let good=zipbody("pack.mcmeta",br#"{"pack":{"description":"fixture","pack_format":97}}"#);
    let digest={use sha1::Digest;format!("{:x}",sha1::Sha1::digest(&good))};
    let bad=b"not an archive".to_vec();
    let bad_digest={use sha1::Digest;format!("{:x}",sha1::Sha1::digest(&bad))};
    let public=docs.join("server-resourcepacks");
    let good_file=public.join(format!("pack-{digest}.zip"));
    let bad_file=public.join(format!("pack-{bad_digest}.zip"));
    let l=TcpListener::bind("127.0.0.1:0").unwrap();let addr=l.local_addr().unwrap();
    let good_copy=good.clone();
    let server=thread::spawn(move || {
        for _ in 0..2 {
            let (mut s,_)=l.accept().unwrap();let r=read_request(&mut s);
            if r.starts_with("GET /good ") {response(&mut s,"200 OK","",&good_copy);}
            else {assert!(r.starts_with("GET /bad "));response(&mut s,"200 OK","",&bad);}
        }
    });
    let q=download::Queue::open(alias).unwrap();
    let valid=Request{id:12,url:format!("http://{addr}/good"),sha1:Some(digest.clone())};
    let invalid=Request{id:13,url:format!("http://{addr}/bad"),sha1:Some(bad_digest)};
    q.download(vec![valid.clone(),invalid],vec![],channel().0);
    let batch=getbatch(&q);assert_eq!(batch.failed,vec![13]);assert_eq!(batch.downloaded.len(),1);
    let cache=batch.downloaded[0].1.clone();
    fn wait_for(path: &std::path::Path) { let t=Instant::now(); while !path.is_file() { assert!(t.elapsed()<Duration::from_secs(5)); thread::sleep(Duration::from_millis(5)); } }
    wait_for(&good_file);
    assert_eq!(fs::read(&good_file).unwrap(),good);assert!(!bad_file.exists());
    fs::write(&good_file,b"changed export").unwrap();
    server.join().unwrap();
    // Server is gone; repeated cache download must still accept only private bytes.
    q.download(vec![valid.clone()],vec![],channel().0);
    let batch=getbatch(&q);assert!(batch.failed.is_empty());assert_eq!(fs::read(&cache).unwrap(),good);
    assert_eq!(fs::read(&good_file).unwrap(),b"changed export");
    fs::remove_file(&good_file).unwrap();
    q.download(vec![valid],vec![],channel().0);
    let batch=getbatch(&q);assert!(batch.failed.is_empty());wait_for(&good_file);assert_eq!(fs::read(&good_file).unwrap(),good);
}
