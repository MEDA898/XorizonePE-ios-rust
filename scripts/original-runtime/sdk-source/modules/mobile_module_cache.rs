//! No serialized or native executable caches on mobile.
pub(crate) const CACHE_DIR:&str="unused-mobile-wasm-cache";
pub(crate) struct ModuleCache{pub(crate) budget:crate::compile_budget::CompileBudget}
impl ModuleCache{
 pub(crate) fn new(_:std::path::PathBuf)->Self{Self{budget:crate::compile_budget::CompileBudget::for_threads(1)}}
 pub(crate) fn key(_: &wasmi::Engine, bytes:&[u8])->String {
    use sha2::{Digest,Sha256};format!("wasmi-raw-{:x}",Sha256::digest(bytes))
 }
}
