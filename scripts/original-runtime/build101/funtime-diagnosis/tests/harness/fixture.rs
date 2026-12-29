use super::{meta::server_metadata,server_packs::*};
use std::{io::{Read,Write,Cursor},net::{TcpListener,TcpStream},path::PathBuf,thread,sync::mpsc::channel,time::{Duration,Instant},fs};
fn scratch()->PathBuf {static I:std::sync::atomic::AtomicU32=std::sync::atomic::AtomicU32::new(0);
 let p=std::env::temp_dir().join(format!("funtime-fixture-{}-{}",std::process::id(),I.fetch_add(1,std::sync::atomic::Ordering::Relaxed)));fs::create_dir(&p).unwrap();p}
fn zipbody(name:&str,meta:&[u8])->Vec<u8>{let mut a=zip::ZipWriter::new(Cursor::new(Vec::new()));let o=zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);a.start_file(name,o).unwrap();a.write_all(meta).unwrap();a.start_file("assets/minecraft/font/default.json",o).unwrap();a.write_all(br#"{"providers":[]}"#).unwrap();a.finish().unwrap().into_inner()}
fn read_request(s:&mut TcpStream)->String {s.set_read_timeout(Some(Duration::from_secs(3))).unwrap();let mut b=Vec::new();let mut buf=[0;512];while !b.windows(4).any(|x|x==b"\r\n\r\n"){let n=s.read(&mut buf).unwrap(); assert!(n>0 && b.len()<8192);b.extend_from_slice(&buf[..n]);}String::from_utf8(b).unwrap()}
fn response(s:&mut TcpStream,status:&str,headers:&str,body:&[u8]) {write!(s,"HTTP/1.1 {status}\r\n{headers}Content-Length: {}\r\nConnection: close\r\n\r\n",body.len()).unwrap();s.write_all(body).unwrap()}
fn getbatch(q:&download::Queue)->Batch {let t=Instant::now();loop{if let Some(b)=q.finished().pop(){return b}assert!(t.elapsed()<Duration::from_secs(5));thread::sleep(Duration::from_millis(5));}}
#[test]fn queue_redirect_signed_query_cache_through_reload_entry(){
 let base=scratch();let l=TcpListener::bind("127.0.0.1:0").unwrap();let addr=l.local_addr().unwrap();
 let b=zipbody("pack.mcmeta",b"\xef\xbb\xbf{\"pack\":{\"description\":\"font\",\"pack_format\":52}}\nfixture comment");
 let digest={use sha1::Digest;format!("{:x}",sha1::Sha1::digest(&b))};
 let server=thread::spawn(move||{let (mut s,_)=l.accept().unwrap();let r=read_request(&mut s);assert!(r.starts_with("GET /offer?opaque=abc%2Fdef+ghi%2Bz HTTP/1.1\r\n"));response(&mut s,"302 Found","Location: /asset?copy=a%2Bb%2Fc\r\n",&[]);drop(s);let (mut s,_)=l.accept().unwrap();let r=read_request(&mut s);
 assert!(r.starts_with("GET /asset?copy=a%2Bb%2Fc HTTP/1.1\r\n"));assert!(r.contains("X-Minecraft-Username: Fixture"));assert!(r.contains("X-Minecraft-UUID: 000000000000000000000000000000ab"));assert!(r.contains("X-Minecraft-Pack-Format: 97.1"));assert!(r.contains("User-Agent: Minecraft Java/26.3"));response(&mut s,"200 OK","",&b)});
 let queue=download::Queue::open(base.clone()).unwrap();let mut state=ServerPacks::default();state.connect(Prompt::Allowed);
 let url=format!("http://{addr}/offer?opaque=abc%2Fdef+ghi%2Bz");
 for _ in 0..2 {
 state.push(2,&url,Some(digest.clone()));let req=state.tick().download;assert_eq!(req.len(),1);queue.download(req,download::headers("Fixture",0xab),channel().0);
 let b=getbatch(&queue);assert!(b.failed.is_empty());state.downloaded(b);let p=state.tick().reload.unwrap();assert_eq!(p.len(),1);assert!(server_metadata(&p[0].1).is_ok());state.reloaded(true);
 assert_eq!(state.take_replies(),[(2,action::ACCEPTED),(2,action::DOWNLOADED),(2,action::SUCCESSFULLY_LOADED)]);
 state.pop(2);let _=state.tick();state.reloaded(true);state.tick();state.take_replies();
 }
 server.join().unwrap();let l=fs::read_to_string(base.join("log.json")).unwrap();assert_eq!(l.lines().count(),2);assert!(!l.contains("opaque") && !l.contains("abc%2Fdef"));fs::remove_dir_all(base).unwrap()
}
#[test] fn http_400_remains_a_failure_with_no_retry_no_cache_and_no_url_in_error(){
 let dir=scratch();let l=TcpListener::bind("127.0.0.1:0").unwrap();let url=format!("http://{}/fail?token=FICTIONAL",l.local_addr().unwrap());
 let h=thread::spawn(move||{let(mut s,_)=l.accept().unwrap();read_request(&mut s);response(&mut s,"400 Bad Request","",b"reason with private token");});
 let r=Request{id:42,url,sha1:None};let e=download::download_file(&dir.join("pack"),&r,&[],512,&channel().0).unwrap_err();assert_eq!(&e,"HTTP 400");assert!(!dir.join("pack").exists());h.join().unwrap();fs::remove_dir_all(dir).unwrap()
}
#[test] fn metadata_failure_categories_on_actual_zip_reader(){
 let d=scratch();let p=d.join("extensionless");
 for (body,reason) in [
 (b"not an archive".to_vec(),"unreadable ZIP"),
 (zipbody("nested/pack.mcmeta",b"{}"),"missing root pack.mcmeta"),
 (zipbody("pack.mcmeta",b"not JSON"),"invalid pack.mcmeta JSON"),
 (zipbody("pack.mcmeta",b"[]"),"missing pack object"),
 (zipbody("pack.mcmeta",br#"{"other":{}}"#),"missing pack object")
 ] {fs::write(&p,body).unwrap();assert_eq!(server_metadata(&p).unwrap_err(),reason)}
 fs::remove_dir_all(d).unwrap()
}

#[test]
fn rejected_pack_diagnostics_have_only_fixed_context_without_secrets() {
    use std::sync::Mutex;
    struct Capture;
    static LOG: Mutex<Vec<String>> = Mutex::new(Vec::new());
    static CAPTURE: Capture = Capture;
    impl log::Log for Capture {
        fn enabled(&self, _: &log::Metadata<'_>) -> bool { true }
        fn log(&self, r: &log::Record<'_>) {
            LOG.lock().unwrap().push(r.args().to_string());
        }
        fn flush(&self) {}
    }
    log::set_logger(&CAPTURE).unwrap();
    log::set_max_level(log::LevelFilter::Warn);
    // Has normal ZIP/EOCD signatures but an invalid central directory offset.
    let mut body = zipbody("pack.mcmeta",br#"{"pack":{"description":"fixture","pack_format":97}}"#);
    let end = body.len() - 22;
    body[end+16..end+20].copy_from_slice(&0xFFFF_FFFEu32.to_le_bytes());
    let dir = scratch();
    let sha1_of = |bytes:&[u8]| { use sha1::Digest; format!("{:x}",sha1::Sha1::digest(bytes)) };
    for digest in [Some(sha1_of(&body)), None] {
        let listener=TcpListener::bind("127.0.0.1:0").unwrap();
        let url=format!("http://{}/pack.zip?private=DIAGNOSTIC-TEST-SECRET",listener.local_addr().unwrap());
        let reply=body.clone();
        let server=thread::spawn(move || {
            let (mut stream,_)=listener.accept().unwrap();
            let _=read_request(&mut stream);
            response(&mut stream,"200 OK","Content-Encoding: identity\r\n",&reply);
        });
        let req = Request{id:999,url,sha1:digest};
        let err = download::download_file(&dir,&req,&download::headers("PRIVATE-PLAYER",0xab),download::MAX_SIZE,&channel().0)
            .unwrap_err();
        assert_eq!(err, "Server pack rejected: unreadable ZIP");
        server.join().unwrap();
        assert!(fs::read_dir(&dir).unwrap().next().is_none());
    }
    log::set_max_level(log::LevelFilter::Off);
    let got = LOG.lock().unwrap().join("\n");
    assert!(got.contains("phase=central-directory, reason=central-directory-offset"),"{got}");
    assert!(got.contains("offered-sha1=matched, content-length=matched, coding=identity"));
    assert!(got.contains("offered-sha1=absent, content-length=matched, coding=identity"));
    assert!(!got.contains("DIAGNOSTIC-TEST-SECRET") && !got.contains("PRIVATE-PLAYER"));
    assert!(!got.contains(&sha1_of(&body)));
    fs::remove_dir_all(dir).unwrap();
}
