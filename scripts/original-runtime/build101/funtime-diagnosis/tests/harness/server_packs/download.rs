//! Server pack downloads into the game directory's `downloads/` cache, as
//! vanilla keeps it (`DownloadQueue`, `HttpUtil.downloadFile`,
//! `DownloadCacheCleaner`): `downloads/<pack id>/<SHA-1 of the file>`, one
//! batch at a time on a thread of its own, every download logged in
//! `downloads/log.json`, and the cache cut to its 20 newest files on start.
use super::{Batch, Request};
use sha1::{Digest, Sha1};
use std::{
    fs,
    io::{self, Read, Write},
    path::{Path, PathBuf},
    sync::mpsc::{Receiver, Sender, channel},
    time::SystemTime,
};

/// `DownloadedPackSource`'s MAX_PACK_SIZE_BYTES (250 MiB).
pub const MAX_SIZE: u64 = 262_144_000;
/// `DownloadQueue.MAX_KEPT_PACKS`.
const MAX_KEPT: usize = 20;
/// Longest wait for a connection, and for any one read from the server. The
/// queue runs batches on one thread, so a server that accepts the connection
/// and then goes silent would otherwise hold the pack screen forever.
const NET_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(30);

/// `createDownloadHeaders`: who is downloading, with which game.
pub fn headers(name: &str, uuid: u128) -> Vec<(&'static str, String)> {
    use horizon_core::version::{RESOURCE_PACK_FORMAT, VANILLA_VERSION, VERSION_ID};
    vec![
        ("X-Minecraft-Username", name.to_owned()),
        ("X-Minecraft-UUID", format!("{uuid:032x}")),
        ("X-Minecraft-Version", VANILLA_VERSION.to_owned()),
        ("X-Minecraft-Version-ID", VERSION_ID.to_owned()),
        (
            "X-Minecraft-Pack-Format",
            format!("{}.{}", RESOURCE_PACK_FORMAT.0, RESOURCE_PACK_FORMAT.1),
        ),
        ("User-Agent", format!("Minecraft Java/{VANILLA_VERSION}")),
    ]
}

/// `HttpUtil.DownloadProgressListener`, on the channel a batch was given.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Progress {
    /// `requestStart`: the batch's next request begins.
    RequestStart,
    /// `downloadStart`: the response came, with its Content-Length if it
    /// said one.
    DownloadStart(Option<u64>),
    /// `downloadedBytes`: what this request has written so far.
    Bytes(u64),
    /// `requestFinished`: whether it succeeded.
    RequestFinished(bool),
}

type Job = (Vec<Request>, Vec<(&'static str, String)>, Sender<Progress>);

/// `DownloadQueue`: batches download in order, on one thread.
pub struct Queue {
    jobs: Sender<Job>,
    done: Receiver<Batch>,
}
// iOS storage76 deliberately maintains precisely this private alias. Accept
// neither an arbitrary symlink nor a different path in the sandbox. The queue
// operates on the validated physical directory, never follows the alias again.
#[cfg(any(target_os = "ios", test))]
fn ios_cache_root(dir: &Path, home: &Path) -> io::Result<PathBuf> {
    let invalid = || io::Error::other("Invalid iOS server pack cache layout");
    if !home.is_absolute() { return Err(invalid()); }
    let canonical_home = home.canonicalize()?;
    let runtime_rel = Path::new("Library/Application Support/HorizonRuntime-v1");
    let cache_rel = Path::new("Library/Caches/HorizonPE-v1/downloads");
    let runtime = canonical_home.join(runtime_rel);
    let alias = runtime.join("downloads");
    if dir != alias && dir != home.join(runtime_rel).join("downloads") {
        return Err(invalid());
    }
    // HOME may itself use the OS /var -> /private/var alias. Every component
    // below its canonical container must be a physical directory.
    for rel in [runtime_rel, cache_rel] {
        let mut current = canonical_home.clone();
        for part in rel.components() {
            current.push(part.as_os_str());
            if !fs::symlink_metadata(&current)?.file_type().is_dir() {
                return Err(invalid());
            }
        }
    }
    let physical = canonical_home.join(cache_rel);
    if !fs::symlink_metadata(&alias)?.file_type().is_symlink()
        || fs::read_link(&alias)? != Path::new("../../Caches/HorizonPE-v1/downloads")
        || dir.canonicalize()? != physical {
        return Err(invalid());
    }
    Ok(physical)
}
impl Queue {
    pub fn open(dir: PathBuf) -> io::Result<Self> {
        #[cfg(target_os = "ios")]
        let dir = {
            let home = std::env::var_os("HOME").ok_or_else(|| io::Error::other("Missing iOS app container"))?;
            ios_cache_root(&dir, Path::new(&home))?
        };
        Self::open_physical(dir)
    }
    fn open_physical(dir: PathBuf) -> io::Result<Self> {
        fs::create_dir_all(&dir)?;
        if !fs::symlink_metadata(&dir)?.file_type().is_dir() {
            return Err(io::Error::other("Invalid server pack cache root"));
        }
        vacuum(&dir, MAX_KEPT);
        let (jobs, todo) = channel::<Job>();
        let (finished, done) = channel();
        std::thread::Builder::new()
            .name("download-queue".into())
            .spawn(move || {
                for (requests, headers, progress) in todo {
                    let batch = run(&dir, &requests, &headers, &progress);
                    // Only accepted/validated private downloads may be exported.
                    // Give the game its result first, so copying a large archive
                    // cannot delay this batch's resource activation.
                    #[cfg(target_os = "ios")]
                    let exports: Vec<_> = batch.downloaded.iter().map(|(_, p)| p.clone()).collect();
                    if finished.send(batch).is_err() {
                        break;
                    }
                    #[cfg(target_os = "ios")]
                    for path in exports {
                        super::files_export::export_verified(&path);
                    }
                }
            })?;
        Ok(Self { jobs, done })
    }
    pub fn download(
        &self,
        requests: Vec<Request>,
        headers: Vec<(&'static str, String)>,
        progress: Sender<Progress>,
    ) {
        let _ = self.jobs.send((requests, headers, progress));
    }
    /// The batches finished since the last call.
    pub fn finished(&self) -> Vec<Batch> {
        self.done.try_iter().collect()
    }
}

/// `DownloadQueue.runDownload`: each pack into `<dir>/<id>/`, logged.
fn run(
    dir: &Path,
    requests: &[Request],
    headers: &[(&'static str, String)],
    progress: &Sender<Progress>,
) -> Batch {
    let mut batch = Batch::default();
    for request in requests {
        let id = horizon_protocol::crypto::uuid_string(request.id);
        let _ = progress.send(Progress::RequestStart);
        let result = download_file(&dir.join(&id), request, headers, MAX_SIZE, progress);
        let _ = progress.send(Progress::RequestFinished(result.is_ok()));
        // DownloadQueue.LogEntry, its fields in the codec's order.
        let mut entry = vec![
            ("id", serde_json::Value::from(id)),
            // Signed URLs may include per-player data. Never retain their path/query.
            (
                "time",
                chrono::Utc::now()
                    .to_rfc3339_opts(chrono::SecondsFormat::AutoSi, true)
                    .into(),
            ),
        ];
        if let Some(sha1) = &request.sha1 {
            entry.push(("hash", sha1.as_str().into()));
        }
        entry.push(match &result {
            Ok(path) => match fs::metadata(path) {
                Ok(meta) => {
                    let name = path.strip_prefix(dir).unwrap_or(path);
                    let name = name.to_string_lossy().replace('\\', "/");
                    (
                        "file",
                        serde_json::json!({"name": name, "size": meta.len()}),
                    )
                }
                Err(_) => ("error", "no_access".into()),
            },
            Err(e) => {
                log::error!("Horizon: server pack {:032x} download failed: {e}", request.id);
                ("error", "download_failed".into())
            }
        });
        if let Err(e) = append_log(&dir.join("log.json"), &entry) {
            log::error!("Horizon: could not write server pack download record: {}", e.kind());
        }
        match result {
            Ok(path) => batch.downloaded.push((request.id, path)),
            Err(_) => batch.failed.push(request.id),
        }
    }
    batch
}

/// `JsonEventLog.write`: one JSON object a line, as Gson writes it (with
/// its HTML escaping).
fn append_log(path: &Path, entry: &[(&str, serde_json::Value)]) -> io::Result<()> {
    let fields: Vec<String> = entry
        .iter()
        .map(|(k, v)| format!("{}:{v}", serde_json::Value::from(*k)))
        .collect();
    let mut line = String::new();
    for c in format!("{{{}}}", fields.join(",")).chars() {
        match c {
            '<' | '>' | '&' | '=' | '\'' => line.push_str(&format!("\\u{:04x}", c as u32)),
            c => line.push(c),
        }
    }
    line.push('\n');
    fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)?
        .write_all(line.as_bytes())
}

fn sha1_of(path: &Path) -> io::Result<String> {
    let mut hasher = Sha1::new();
    io::copy(&mut fs::File::open(path)?, &mut hasher)?;
    Ok(hex(&hasher.finalize()))
}
fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}
/// `checkExistingFile`: the file is there with that hash.
fn matches(path: &Path, sha1: &str) -> bool {
    path.exists() && sha1_of(path).is_ok_and(|actual| actual == sha1)
}
/// `updateModificationTime`: used now, so the cleaner keeps it longest.
fn touch(path: &Path) {
    let _ = fs::File::options()
        .append(true)
        .open(path)
        .and_then(|f| f.set_modified(SystemTime::now()));
}

/// `HttpUtil.downloadFile`: into `<dir>/<SHA-1>`. With a hash the cached file
/// is used when it matches, and a download that does not is an error;
/// without one the file is named after the hash of what came.
pub fn download_file(
    dir: &Path,
    request: &Request,
    headers: &[(&'static str, String)],
    max_size: u64,
    progress: &Sender<Progress>,
) -> Result<PathBuf, String> {
    let mut status = None;
    let result = download_file_within(dir, request, headers, max_size, progress, NET_TIMEOUT, &mut status);
    // Loader validation already emitted a typed invalid archive/metadata event.
    if result.as_ref().is_err_and(|reason| !reason.starts_with("Server pack rejected:")) {
        let (kind, code) = status.map_or((1,0), |value| (2,value));
        crate::packs::hpe_diagnostics::emit(kind,code);
    }
    result
}
/// `download_file` with the connect and read timeout given.
fn download_file_within(
    dir: &Path,
    request: &Request,
    headers: &[(&'static str, String)],
    max_size: u64,
    progress: &Sender<Progress>,
    timeout: std::time::Duration,
    status: &mut Option<u32>,
) -> Result<PathBuf, String> {
    // Never follow a user-visible symlink or use an unvalidated hash as a path.
    if request.sha1.as_ref().is_some_and(|hash| super::parse_sha1(hash).as_ref() != Some(hash)) {
        return Err("Invalid server pack cache hash".into());
    }
    if fs::symlink_metadata(dir).is_ok_and(|meta| !meta.file_type().is_dir()) {
        return Err("Invalid server pack cache directory".into());
    }
    let target = request.sha1.as_ref().map(|sha1| dir.join(sha1));
    if let (Some(target), Some(sha1)) = (&target, &request.sha1) {
        match fs::symlink_metadata(target) {
            Ok(meta) if !meta.file_type().is_file() => {
                return Err("Invalid server pack cache entry".into());
            }
            Ok(meta) => {
                if meta.len() <= max_size && matches(target, sha1) {
                    if crate::packs::validate_server_pack(target).is_ok() {
                        log::info!("Horizon: using hash-matched, validated server pack cache");
                        touch(target);
                        return Ok(target.clone());
                    }
                    // A matching SHA proves identity, not a readable pack. Remove
                    // only this derived regular cache entry and fetch once anew.
                    log::warn!("Horizon: cached server pack rejected; one fresh download");
                } else {
                    log::warn!("Horizon: cached server pack size or hash rejected");
                }
                fs::remove_file(target).map_err(|e| format!("Failed to remove invalid cached pack: {}", e.kind()))?;
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => {}
            Err(e) => return Err(format!("Server pack cache inaccessible: {}", e.kind())),
        }
    }
    let mut call = ureq::AgentBuilder::new()
        .timeout_connect(timeout)
        .timeout_read(timeout)
        .build()
        .get(&request.url);
    for (name, value) in headers {
        call = call.set(name, value);
    }
    // A resource pack is already compressed. Negotiate the identity HTTP
    // representation explicitly, rather than leaving encoding ambiguous.
    // Still handle a declared gzip representation correctly if returned.
    let response = call.set("Accept-Encoding", "identity").call().map_err(|e| match e {
        ureq::Error::Status(code, _) => { if (400..=599).contains(&code) { *status = Some(u32::from(code)); } format!("HTTP {code}") },
        ureq::Error::Transport(t) => format!("HTTP transport: {:?}", t.kind()),
    })?;
    // HTTP Content-Encoding is not a ZIP format. The supplied SHA-1 is
    // checked on the decoded resource-pack file, never on a gzip envelope.
    // Do not guess encodings from magic bytes, and reject stacked/unknown
    // codings. ureq's production build does not enable automatic gzip.
    let codings = response.all("Content-Encoding");
    let gzip = match codings.as_slice() {
        [] => false,
        [v] if v.trim().eq_ignore_ascii_case("identity") => false,
        [v] if v.trim().eq_ignore_ascii_case("gzip") || v.trim().eq_ignore_ascii_case("x-gzip") => true,
        _ => return Err("Unsupported HTTP content encoding for server pack".into()),
    };
    let size = response
        .header("Content-Length")
        .and_then(|v| v.trim().parse::<u64>().ok());
    fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    // Content-Length is the wire size; the progress counter measures decoded
    // bytes, so it cannot use the compressed length as a denominator.
    let _ = progress.send(Progress::DownloadStart(if gzip { None } else { size }));
    if let Some(size) = size
        && size > max_size
    {
        return Err(format!(
            "Filesize is bigger than maximum allowed (file is {size}, limit is {max_size})"
        ));
    }
    // Bound both transferred bytes and inflated bytes, even without a length
    // header. A decoder cannot read an unbounded encoded response.
    let wire_limit = max_size.saturating_add(1);
    let mut wire = response.into_reader().take(wire_limit);
    let mut report = |written: u64| {
        let _ = progress.send(Progress::Bytes(written));
    };
    // Download to a unique file, validate hash AND loader metadata, and only
    // then atomically publish a reusable cache entry. No retry on HTTP errors
    // or a newly downloaded invalid archive; no partial file at final hash.
    let tmp = dir.join(format!("download{:016x}.tmp", rand_suffix()));
    let mut output = fs::OpenOptions::new().write(true).create_new(true).open(&tmp)
        .map_err(|e| format!("Server pack temporary file: {}", e.kind()))?;
    let result = (|| -> Result<PathBuf, String> {
        let actual = if gzip {
            // MultiGzDecoder verifies the gzip trailer, handles all declared
            // members, and errors on a broken/truncated encoded stream.
            let mut input = flate2::read::MultiGzDecoder::new(&mut wire);
            save_hashed(&mut input, &mut output, max_size, &mut report)
        } else {
            save_hashed(&mut wire, &mut output, max_size, &mut report)
        }.map_err(|e| e.to_string())?;
        let received = wire_limit - wire.limit();
        if received > max_size {
            return Err("Encoded server pack bigger than maximum allowed".into());
        }
        if size.is_some_and(|expected| received != expected) {
            return Err("Incomplete server pack response".into());
        }
        drop(output);
        if request.sha1.as_ref().is_some_and(|expected| expected != &actual) {
            return Err("Hash of downloaded file did not match requested".into());
        }
        crate::packs::validate_server_pack(&tmp)
            .map_err(|reason| {
                // Both checks have completed above. Distinguish an archive
                // rejected after a verified digest from an offer with none.
                // No digest, URL, body bytes, account or response header text.
                let digest = if request.sha1.is_some() { "matched" } else { "absent" };
                let wire_length = if size.is_some() { "matched" } else { "not-declared" };
                let coding = if gzip { "gzip" } else { "identity" };
                log::warn!("Horizon: server pack validation context: offered-sha1={digest}, content-length={wire_length}, coding={coding}");
                format!("Server pack rejected: {reason}")
            })?;
        let path = target.unwrap_or_else(|| dir.join(&actual));
        match fs::symlink_metadata(&path) {
            Ok(meta) if !meta.file_type().is_file() => return Err("Invalid server pack cache entry".into()),
            Ok(meta) if meta.len() <= max_size && matches(&path, &actual)
                && crate::packs::validate_server_pack(&path).is_ok() => touch(&path),
            Ok(_) => fs::rename(&tmp, &path).map_err(|e| format!("Server pack cache commit: {}", e.kind()))?,
            Err(e) if e.kind() == io::ErrorKind::NotFound =>
                fs::rename(&tmp, &path).map_err(|e| format!("Server pack cache commit: {}", e.kind()))?,
            Err(e) => return Err(format!("Server pack cache inaccessible: {}", e.kind())),
        }
        Ok(path)
    })();
    let _ = fs::remove_file(&tmp);
    result

}
fn rand_suffix() -> u64 {
    use std::hash::{BuildHasher, RandomState};
    RandomState::new().hash_one(std::time::Instant::now())
}
/// `downloadAndHash`: write what comes, at most `max_size` bytes.
fn save_hashed(
    input: &mut dyn Read,
    out: &mut fs::File,
    max_size: u64,
    progress: &mut dyn FnMut(u64),
) -> io::Result<String> {
    let mut hasher = Sha1::new();
    let mut buffer = [0u8; 8196];
    let mut read_so_far = 0u64;
    loop {
        let n = input.read(&mut buffer)?;
        if n == 0 {
            break;
        }
        read_so_far += n as u64;
        progress(read_so_far);
        if read_so_far > max_size {
            return Err(io::Error::other(format!(
                "Filesize was bigger than maximum allowed (got >= {read_so_far}, limit was {max_size})"
            )));
        }
        out.write_all(&buffer[..n])?;
        hasher.update(&buffer[..n]);
    }
    Ok(hex(&hasher.finalize()))
}

/// `DownloadCacheCleaner.vacuumCacheDir`: keep the `max_files` files most
/// worth keeping (in the pack folders: the newest, and one per pack before a
/// second of any), then drop the folders left empty.
pub fn vacuum(dir: &Path, max_files: usize) {
    let mut files = Vec::new();
    let mut stack = vec![dir.to_path_buf()];
    while let Some(d) = stack.pop() {
        let Ok(entries) = fs::read_dir(&d) else {
            continue;
        };
        for e in entries.flatten() {
            let path = e.path();
            let Ok(meta) = e.metadata() else { continue };
            if meta.is_dir() {
                stack.push(path);
            } else if meta.is_file() && path.parent() != Some(dir) {
                let time = meta.modified().unwrap_or(SystemTime::UNIX_EPOCH);
                files.push((path, time));
            }
        }
    }
    let Some(remove) = files.len().checked_sub(max_files).filter(|n| *n > 0) else {
        return;
    };
    // Newest first, then each file's rank in its folder (0 for a folder's
    // newest), reversed, and stably sorted by rank, highest first.
    files.sort_by_key(|f| std::cmp::Reverse(f.1));
    let mut counts = std::collections::HashMap::<PathBuf, usize>::new();
    let mut ranked: Vec<(PathBuf, usize)> = files
        .into_iter()
        .map(|(path, _)| {
            let count = counts
                .entry(path.parent().unwrap_or(dir).to_path_buf())
                .or_default();
            let rank = *count;
            *count += 1;
            (path, rank)
        })
        .collect();
    ranked.reverse();
    ranked.sort_by_key(|f| std::cmp::Reverse(f.1));
    let mut emptied = std::collections::HashSet::new();
    for (path, rank) in ranked.into_iter().take(remove) {
        match fs::remove_file(&path) {
            Ok(()) if rank == 0 => {
                emptied.insert(path.parent().unwrap_or(dir).to_path_buf());
            }
            Ok(()) => {}
            Err(e) => log::warn!(
                "Horizon: failed to delete cache file {}: {e}",
                path.display()
            ),
        }
    }
    emptied.remove(dir);
    for d in emptied {
        let _ = fs::remove_dir(d);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::TcpListener;

    /// A one-shot HTTP server answering `status` with `body`; the request it got.
    fn serve(status: &str, body: Vec<u8>) -> (String, std::thread::JoinHandle<String>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/pack.zip", listener.local_addr().unwrap());
        let status = status.to_owned();
        let handle = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut request = Vec::new();
            let mut buf = [0u8; 1024];
            while !request.ends_with(b"\r\n\r\n") {
                let n = stream.read(&mut buf).unwrap();
                request.extend_from_slice(&buf[..n]);
            }
            let head = format!(
                "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                body.len()
            );
            stream.write_all(head.as_bytes()).unwrap();
            stream.write_all(&body).unwrap();
            String::from_utf8_lossy(&request).into_owned()
        });
        (url, handle)
    }
    fn valid_pack() -> Vec<u8> { vec![80, 75, 3, 4, 20, 0, 0, 0, 0, 0, 46, 124, 156, 93, 118, 45, 8, 78, 51, 0, 0, 0, 51, 0, 0, 0, 11, 0, 0, 0, 112, 97, 99, 107, 46, 109, 99, 109, 101, 116, 97, 123, 34, 112, 97, 99, 107, 34, 58, 123, 34, 100, 101, 115, 99, 114, 105, 112, 116, 105, 111, 110, 34, 58, 34, 102, 105, 120, 116, 117, 114, 101, 34, 44, 34, 112, 97, 99, 107, 95, 102, 111, 114, 109, 97, 116, 34, 58, 57, 55, 125, 125, 80, 75, 1, 2, 20, 3, 20, 0, 0, 0, 0, 0, 46, 124, 156, 93, 118, 45, 8, 78, 51, 0, 0, 0, 51, 0, 0, 0, 11, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 128, 1, 0, 0, 0, 0, 112, 97, 99, 107, 46, 109, 99, 109, 101, 116, 97, 80, 75, 5, 6, 0, 0, 0, 0, 1, 0, 1, 0, 57, 0, 0, 0, 92, 0, 0, 0, 0, 0] }
    fn sha1(bytes: &[u8]) -> String {
        hex(&Sha1::digest(bytes))
    }
    fn scratch() -> PathBuf {
        let dir = std::env::temp_dir().join(format!("horizon-packs-{:016x}", rand_suffix()));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn a_pack_lands_under_its_hash_and_is_reused_from_the_cache() {
        let dir = scratch();
        let body = valid_pack();
        let (url, server) = serve("200 OK", body.clone());
        let request = Request {
            id: 7,
            url,
            sha1: Some(sha1(&body)),
        };
        let path = download_file(
            &dir,
            &request,
            &headers("Alex", 0xab),
            MAX_SIZE,
            &channel().0,
        )
        .unwrap();
        assert_eq!(path, dir.join(sha1(&body)));
        assert_eq!(fs::read(&path).unwrap(), body);
        let sent = server.join().unwrap();
        assert!(sent.contains("X-Minecraft-Username: Alex"), "{sent}");
        assert!(sent.contains("X-Minecraft-Pack-Format: 97.1"), "{sent}");
        // Cached: no server this time.
        let cached = Request {
            url: "http://127.0.0.1:9/gone.zip".into(),
            ..request
        };
        assert_eq!(
            download_file(&dir, &cached, &[], MAX_SIZE, &channel().0).unwrap(),
            path
        );
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn hash_matched_unreadable_cache_is_refetched_once_and_never_recommitted() {
        let dir = scratch();
        let body = b"not a zip".to_vec();
        let hash = sha1(&body);
        let path = dir.join(&hash);
        fs::write(&path, &body).unwrap();
        let (url, server) = serve("200 OK", body);
        let request = Request { id: 8, url, sha1: Some(hash) };
        let err = download_file(&dir, &request, &[], MAX_SIZE, &channel().0).unwrap_err();
        assert!(err.contains("unreadable ZIP"), "{err}");
        server.join().unwrap();
        assert!(!path.exists());
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 0);
        fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn invalid_cache_then_http400_is_a_single_typed_failure_and_no_partial_file() {
        let dir = scratch();
        let hash = sha1(b"not a zip");
        fs::write(dir.join(&hash), b"not a zip").unwrap();
        let (url, server) = serve("400 Bad Request", b"reject".to_vec());
        let request = Request { id: 10, url, sha1: Some(hash) };
        let mut status = None;
        let err = download_file_within(&dir, &request, &[], MAX_SIZE, &channel().0,
          std::time::Duration::from_secs(2), &mut status).unwrap_err();
        assert_eq!(err, "HTTP 400");
        assert_eq!(status, Some(400));
        server.join().unwrap();
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 0);
        fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn no_hash_invalid_metadata_is_never_cached() {
        let dir = scratch();
        let (url, server) = serve("200 OK", b"<html>not a pack</html>".to_vec());
        let request = Request { id: 11, url, sha1: None };
        assert!(download_file(&dir, &request, &[], MAX_SIZE, &channel().0).is_err());
        server.join().unwrap();
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 0);
        fs::remove_dir_all(dir).unwrap();
    }
    #[cfg(unix)]
    #[test]
    fn storage76_ios_alias_resolves_to_physical_cache_and_queue_downloads() {
        use std::os::unix::fs::symlink;
        let home = scratch().canonicalize().unwrap();
        let runtime = home.join("Library/Application Support/HorizonRuntime-v1");
        let physical = home.join("Library/Caches/HorizonPE-v1/downloads");
        fs::create_dir_all(&runtime).unwrap();
        fs::create_dir_all(&physical).unwrap();
        let alias = runtime.join("downloads");
        symlink("../../Caches/HorizonPE-v1/downloads", &alias).unwrap();
        assert_eq!(ios_cache_root(&alias, &home).unwrap(), physical);
        let q = Queue::open_physical(ios_cache_root(&alias, &home).unwrap()).unwrap();
        let body = valid_pack();
        let hash = sha1(&body);
        let (url, server) = serve("200 OK", body);
        let id = 21;
        q.download(vec![Request {id, url, sha1: Some(hash.clone())}], headers("Fixture", 0xab), channel().0);
        let started = std::time::Instant::now();
        let batch = loop {
            if let Some(b) = q.finished().pop() { break b; }
            assert!(started.elapsed() < std::time::Duration::from_secs(5));
            std::thread::sleep(std::time::Duration::from_millis(5));
        };
        server.join().unwrap();
        let file = physical.join(horizon_protocol::crypto::uuid_string(id)).join(&hash);
        assert!(file.is_file());
        assert_eq!(batch.downloaded, vec![(id, file)]);
        assert!(batch.failed.is_empty());
        drop(q);
        // Even a symlink with the same destination but the wrong literal target
        // or location is refused. Replacing the physical cache with a symlink
        // is refused too; never use a cache outside the fixed private layout.
        fs::remove_file(&alias).unwrap();
        symlink(&physical, &alias).unwrap();
        assert!(ios_cache_root(&alias, &home).is_err());
        fs::remove_file(&alias).unwrap();
        symlink("../../Caches/HorizonPE-v1/downloads", &alias).unwrap();
        assert!(ios_cache_root(&physical, &home).is_err());
        let outside = scratch();
        fs::rename(&physical, physical.with_extension("old")).unwrap();
        symlink(&outside, &physical).unwrap();
        assert!(ios_cache_root(&alias, &home).is_err());
        fs::remove_dir_all(&home).unwrap();
        fs::remove_dir_all(&outside).unwrap();
    }
    #[cfg(unix)]
    #[test]
    fn a_symlink_cache_entry_or_root_is_refused_without_touching_user_file() {
        use std::os::unix::fs::symlink;
        let dir = scratch();
        let outside = scratch();
        let other = outside.join("user-file");
        fs::write(&other, b"do not touch").unwrap();
        let hash = sha1(b"do not touch");
        symlink(&other, dir.join(&hash)).unwrap();
        let request = Request { id: 12, url: "http://127.0.0.1:9".into(), sha1: Some(hash) };
        assert_eq!(download_file(&dir, &request, &[], MAX_SIZE, &channel().0).unwrap_err(), "Invalid server pack cache entry");
        assert_eq!(fs::read(&other).unwrap(), b"do not touch");
        symlink(&outside, dir.join("linked-root")).unwrap();
        assert!(Queue::open(dir.join("linked-root")).is_err());
        fs::remove_dir_all(dir).unwrap();
        fs::remove_dir_all(outside).unwrap();
    }
    #[test]
    fn incomplete_http_body_does_not_leave_expected_hash_file_or_temp() {
        let dir = scratch();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/pack", listener.local_addr().unwrap());
        let body = valid_pack();
        let hash = sha1(&body);
        let handle = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut request = Vec::new();
            let mut buf = [0; 1024];
            while !request.ends_with(b"\r\n\r\n") {
                let read = stream.read(&mut buf).unwrap();
                assert!(read > 0);
                request.extend_from_slice(&buf[..read]);
            }
            write!(stream, "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", body.len()).unwrap();
            stream.write_all(&body[..body.len()/2]).unwrap();
        });
        let request = Request { id: 13, url, sha1: Some(hash.clone()) };
        assert!(download_file(&dir, &request, &[], MAX_SIZE, &channel().0).is_err());
        handle.join().unwrap();
        assert!(!dir.join(hash).exists());
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 0);
        fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn a_wrong_hash_a_dead_url_and_a_large_pack_fail() {
        let dir = scratch();
        let (url, server) = serve("200 OK", b"other bytes".to_vec());
        let wrong = Request {
            id: 1,
            url,
            sha1: Some("0".repeat(40)),
        };
        let err = download_file(&dir, &wrong, &[], MAX_SIZE, &channel().0).unwrap_err();
        assert!(err.contains("did not match requested"), "{err}");
        server.join().unwrap();
        let dead = Request {
            id: 2,
            url: "http://127.0.0.1:9/pack.zip".into(),
            sha1: None,
        };
        assert!(download_file(&dir.join("dead"), &dead, &[], MAX_SIZE, &channel().0).is_err());
        assert!(!dir.join("dead").exists());
        let (url, server) = serve("200 OK", vec![0; 100]);
        let large = Request {
            id: 3,
            url,
            sha1: None,
        };
        let err = download_file(&dir, &large, &[], 10, &channel().0).unwrap_err();
        assert!(err.contains("bigger than maximum"), "{err}");
        let _ = server.join();
        let (url, server) = serve("404 Not Found", Vec::new());
        let missing = Request {
            id: 4,
            url,
            sha1: None,
        };
        assert!(download_file(&dir, &missing, &[], MAX_SIZE, &channel().0).is_err());
        server.join().unwrap();
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_server_that_goes_silent_fails_the_download() {
        let dir = scratch();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/pack.zip", listener.local_addr().unwrap());
        let (release, hold) = channel::<()>();
        let server = std::thread::spawn(move || {
            // Accept, then answer nothing until the test is done.
            let (_stream, _) = listener.accept().unwrap();
            let _ = hold.recv();
        });
        let request = Request {
            id: 9,
            url,
            sha1: None,
        };
        let started = std::time::Instant::now();
        let result = download_file_within(
            &dir,
            &request,
            &[],
            MAX_SIZE,
            &channel().0,
            std::time::Duration::from_millis(300),
            &mut None,
        );
        assert!(result.is_err());
        assert!(started.elapsed() < std::time::Duration::from_secs(10));
        drop(release);
        server.join().unwrap();
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn the_queue_logs_each_download() {
        let dir = scratch();
        let body = valid_pack();
        let len = body.len() as u64;
        let hash = sha1(&body);
        let (url, server) = serve("200 OK", body);
        let queue = Queue::open(dir.clone()).unwrap();
        let (progress, events) = channel();
        let id = 0x5b2c_7a4e_1f3d_4c8b_9a6e_2d4f_8b1c_3e5a;
        queue.download(
            vec![Request {
                id,
                url,
                sha1: None,
            }],
            Vec::new(),
            progress,
        );
        let batch = loop {
            if let Some(b) = queue.finished().pop() {
                break b;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        };
        server.join().unwrap();
        let file = dir
            .join("5b2c7a4e-1f3d-4c8b-9a6e-2d4f8b1c3e5a")
            .join(hash);
        assert_eq!(batch.downloaded, [(id, file)]);
        // HttpUtil.downloadFile's listener calls, in order.
        assert_eq!(
            events.iter().collect::<Vec<_>>(),
            [
                Progress::RequestStart,
                Progress::DownloadStart(Some(len)),
                Progress::Bytes(len),
                Progress::RequestFinished(true),
            ]
        );
        let log = fs::read_to_string(dir.join("log.json")).unwrap();
        let entry: serde_json::Value = serde_json::from_str(log.trim()).unwrap();
        assert_eq!(entry["id"], "5b2c7a4e-1f3d-4c8b-9a6e-2d4f8b1c3e5a");
        assert_eq!(entry["file"]["size"], len);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn the_cleaner_keeps_the_newest_file_of_each_pack_longest() {
        let dir = scratch();
        let at = |secs| SystemTime::UNIX_EPOCH + std::time::Duration::from_secs(secs);
        for (pack, file, time) in [
            ("a", "1", 10),
            ("a", "2", 20),
            ("a", "3", 30),
            ("b", "1", 5),
        ] {
            fs::create_dir_all(dir.join(pack)).unwrap();
            let path = dir.join(pack).join(file);
            fs::write(&path, b"x").unwrap();
            fs::File::options()
                .append(true)
                .open(&path)
                .unwrap()
                .set_modified(at(time))
                .unwrap();
        }
        fs::write(dir.join("log.json"), b"").unwrap();
        vacuum(&dir, 2);
        assert!(dir.join("a/3").exists() && dir.join("b/1").exists());
        assert!(!dir.join("a/1").exists() && !dir.join("a/2").exists());
        assert!(dir.join("log.json").exists());
        fs::remove_dir_all(dir).unwrap();
    }
    // Standard HTTP content coding, verified against an ordinary local origin.
    fn serve_coded(body: Vec<u8>, coding: &'static str) -> (String, std::thread::JoinHandle<String>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/pack.zip", listener.local_addr().unwrap());
        let h = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut request = Vec::new();
            let mut buf = [0; 1024];
            stream.set_read_timeout(Some(std::time::Duration::from_secs(3))).unwrap();
            while !request.ends_with(b"\r\n\r\n") {
                let n = stream.read(&mut buf).unwrap();
                assert!(n>0 && request.len()<8192);
                request.extend_from_slice(&buf[..n]);
            }
            write!(stream, "HTTP/1.1 200 OK\r\nContent-Type: application/zip\r\nContent-Encoding: {coding}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", body.len()).unwrap();
            stream.write_all(&body).unwrap();
            String::from_utf8_lossy(&request).into_owned()
        });
        (url,h)
    }
    fn gzip(bytes:&[u8])->Vec<u8> {
        let mut writer=flate2::write::GzEncoder::new(Vec::new(),flate2::Compression::default());
        writer.write_all(bytes).unwrap(); writer.finish().unwrap()
    }
    #[test]
    fn explicit_http_gzip_is_decoded_before_zip_hash_and_validation() {
        let dir=scratch(); let body=valid_pack(); let packed=gzip(&body);
        let (url,server)=serve_coded(packed,"gzip");
        let req=Request{id:42,url,sha1:Some(sha1(&body))};
        let result=download_file(&dir,&req,&headers("Fixture",0xab),MAX_SIZE,&channel().0);
        let sent=server.join().unwrap();
        assert!(sent.to_ascii_lowercase().contains("accept-encoding: identity\r\n"));
        let path=result.unwrap();
        assert_eq!(path,dir.join(sha1(&body))); assert_eq!(fs::read(path).unwrap(),body);
        fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn explicit_http_gzip_no_hash_is_checked_as_an_ordinary_zip() {
        let dir=scratch(); let body=valid_pack();
        let (url,server)=serve_coded(gzip(&body),"gzip");
        let req=Request{id:44,url,sha1:None};
        let result=download_file(&dir,&req,&[],MAX_SIZE,&channel().0);
        server.join().unwrap();
        let path=result.unwrap();
        assert_eq!(fs::read(path).unwrap(),body);fs::remove_dir_all(dir).unwrap();
    }
    #[test]
    fn explicit_http_gzip_cannot_bypass_original_hash_or_limits() {
        let body=valid_pack();let coded=gzip(&body);
        for (offered, max, expected) in [(Some(sha1(&coded)),MAX_SIZE,"Hash of downloaded file"),(None,(coded.len().max(body.len()-1)) as u64,"bigger than maximum")] {
            let dir=scratch();let (url,server)=serve_coded(coded.clone(),"gzip");
            let req=Request{id:45,url,sha1:offered};
            let err=download_file(&dir,&req,&[],max,&channel().0).unwrap_err();
            server.join().unwrap(); assert!(err.contains(expected),"{err}");
            assert!(fs::read_dir(&dir).unwrap().next().is_none());fs::remove_dir_all(dir).unwrap();
        }
    }
    #[test]
    fn corrupt_or_undeclared_gzip_is_not_promoted_to_a_pack() {
        let body=valid_pack();let coded=gzip(&body);
        let mut truncated=coded.clone();truncated.truncate(truncated.len()-4);
        for (bytes, coding) in [(truncated,"gzip"),(coded,"identity")] {
            let dir=scratch();let (url,server)=serve_coded(bytes,coding);
            let req=Request{id:46,url,sha1:None};
            assert!(download_file(&dir,&req,&[],MAX_SIZE,&channel().0).is_err());
            server.join().unwrap();assert!(fs::read_dir(&dir).unwrap().next().is_none());fs::remove_dir_all(dir).unwrap();
        }
    }
    #[test]
    fn rejects_unsupported_http_encoding_even_with_valid_zip_bytes() {
        let dir=scratch(); let (url,server)=serve_coded(valid_pack(),"br");
        let req=Request{id:47,url,sha1:None};
        let result=download_file(&dir,&req,&[],MAX_SIZE,&channel().0);
        server.join().unwrap();
        assert!(result.unwrap_err().contains("Unsupported HTTP content encoding"));
        assert!(fs::read_dir(&dir).unwrap().next().is_none());fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn wire_limit_is_enforced_without_content_length() {
        let dir=scratch(); let body=valid_pack();
        // Legal gzip optional comment padding makes the encoded body larger
        // than the tiny ZIP even though the decoded representation fits.
        let mut writer=flate2::GzBuilder::new().comment(vec![b'x'; 1024])
            .write(Vec::new(),flate2::Compression::default());
        writer.write_all(&body).unwrap(); let coded=writer.finish().unwrap();
        let limit=(body.len()+16) as u64;
        assert!(coded.len() as u64>limit);
        let listener=TcpListener::bind("127.0.0.1:0").unwrap();
        let url=format!("http://{}/pack.zip", listener.local_addr().unwrap());
        let h=std::thread::spawn(move || {
            let (mut stream,_)=listener.accept().unwrap();
            let mut request=Vec::new();let mut buf=[0;512];
            while !request.ends_with(b"\r\n\r\n") {
                let n=stream.read(&mut buf).unwrap();assert!(n>0);
                request.extend_from_slice(&buf[..n]);
            }
            stream.write_all(b"HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nConnection: close\r\n\r\n").unwrap();
            stream.write_all(&coded).unwrap();
        });
        let result=download_file(&dir,&Request{id:50,url,sha1:None},&[],limit,&channel().0);
        h.join().unwrap();
        assert!(result.is_err());assert!(fs::read_dir(&dir).unwrap().next().is_none());
        fs::remove_dir_all(dir).unwrap();
    }


}
