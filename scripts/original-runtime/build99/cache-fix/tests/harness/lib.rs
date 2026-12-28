extern crate self as horizon_core;
extern crate self as horizon_protocol;
pub mod server_packs;
pub mod zip;
pub mod packs { use std::path::Path; use crate::zip::Zip;
fn parse_meta(bytes: &[u8]) -> Option<serde_json::Value> {
    serde_json::Deserializer::from_slice(bytes.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(bytes))
        .into_iter()
        .next()?
        .ok()
}
pub fn server_metadata(path: &Path) -> Result<serde_json::Value, &'static str> {
    let archive = Zip::open(path).map_err(|_| { hpe_diagnostics::emit(3,0); "unreadable ZIP" })?;
    if !archive.contains("pack.mcmeta") {
        hpe_diagnostics::emit(4,0); return Err("missing root pack.mcmeta");
    }
    let bytes = archive.read("pack.mcmeta").map_err(|_| { hpe_diagnostics::emit(4,0); "unreadable pack.mcmeta" })?;
    let meta = parse_meta(&bytes).ok_or_else(|| { hpe_diagnostics::emit(4,0); "invalid pack.mcmeta JSON" })?;
    if !meta.get("pack").is_some_and(|p| p.is_object()) {
        hpe_diagnostics::emit(4,0); return Err("missing pack object");
    }
    Ok(meta)
}
pub fn validate_server_pack(path: &Path) -> Result<(), &'static str> {
    server_metadata(path).map(|_| ())
}
pub mod hpe_diagnostics {
    use std::sync::{Mutex, OnceLock};
    static REPORTER: OnceLock<fn(u32, u32)> = OnceLock::new();
    static SEEN: Mutex<Vec<(u32, u32)>> = Mutex::new(Vec::new());
    pub fn install(reporter: fn(u32, u32)) { let _ = REPORTER.set(reporter); }
    pub fn emit(kind: u32, status: u32) {
        if !matches!((kind,status), (2,400..=599) | (1|3|4|5|6|7,0)) { return; }
        let Some(reporter) = REPORTER.get() else { return; };
        let Ok(mut seen) = SEEN.lock() else { return; };
        if seen.len() >= 64 || seen.contains(&(kind,status)) { return; }
        seen.push((kind,status));
        drop(seen);
        reporter(kind,status);
    }
}
pub mod hpe_external_url {
    use std::sync::OnceLock;
    static HANDLER: OnceLock<fn(&str)> = OnceLock::new();
    pub fn install(handler: fn(&str)) { let _ = HANDLER.set(handler); }
    pub fn open(url: &str) -> bool {
        if url.len() > 8192 || url.chars().any(|c| c.is_control() || c.is_whitespace()) {
            return false;
        }
        let Some((scheme, rest)) = url.split_once("://") else { return false; };
        if !(scheme.eq_ignore_ascii_case("https") || scheme.eq_ignore_ascii_case("http"))
            || rest.is_empty() { return false; }
        let Some(handler) = HANDLER.get() else { return false; };
        handler(url);
        true
    }
}
}
mod meta { pub(super) use crate::packs::server_metadata; }
pub mod version {
pub const VERSION_ID: &str = "26.3";
pub const VANILLA_VERSION: &str = "26.3";
pub const RESOURCE_PACK_FORMAT: (i64, i64) = (97, 1);
}
pub mod crypto {
pub fn uuid_string(u: u128) -> String {
    let h = format!("{u:032x}");
    format!(
        "{}-{}-{}-{}-{}",
        &h[..8],
        &h[8..12],
        &h[12..16],
        &h[16..20],
        &h[20..]
    )
}
}
#[cfg(test)] mod fixture;

#[test] fn url_hook_accepts_only_web_scheme_and_preserves_url() {
 static GOT:std::sync::Mutex<Vec<String>>=std::sync::Mutex::new(Vec::new());
 packs::hpe_external_url::install(|url| GOT.lock().unwrap().push(url.to_owned()));
 assert!(packs::hpe_external_url::open("https://example.invalid/a?x=a%2Bb"));
 for bad in ["file:///tmp/x","javascript:alert(1)","incy://secret","https://","https://a\n.example","https://a b"] {assert!(!packs::hpe_external_url::open(bad));}
 assert_eq!(*GOT.lock().unwrap(),["https://example.invalid/a?x=a%2Bb"]);
}
