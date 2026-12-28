// Only fixed numeric classifications; no paths, URLs, identifiers or log text.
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

#[test] fn bounded_and_numeric() { use std::sync::Mutex; static EVENTS: Mutex<Vec<(u32,u32)>>=Mutex::new(Vec::new()); hpe_diagnostics::install(|a,b| EVENTS.lock().unwrap().push((a,b))); for (a,b) in [(1,0),(2,400),(2,400),(2,401),(2,399),(2,600),(4,1),(7,0),(8,0)] {hpe_diagnostics::emit(a,b);} assert_eq!(*EVENTS.lock().unwrap(),vec![(1,0),(2,400),(2,401),(7,0)]); }
