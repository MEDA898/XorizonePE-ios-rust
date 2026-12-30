"""Run on an assembled, patched copy. No network or application launch."""
import subprocess,tempfile,sys
from pathlib import Path
p=Path(sys.argv[1])
v=p/'engine/crates/horizon-client/src/game/visuals'
s=(v/'pause.rs').read_text()
swift=(p/'ios/VisualsTestAccess.swift').read_text()
mod=(v/'mod.rs').read_text()
assert swift.index('visualsPresentationStep(0)')<swift.index('self?.suspend()')
assert swift.index('guard nativeVisualsTestLease(milliseconds)==1')<swift.index('visualsPresentationStep(self.interruptedMenu ? 3 : 2)')
assert 'UIApplication.didEnterBackgroundNotification' in swift
assert mod.index('let interrupted = pause::take_return()')<mod.index('if !self.visuals.sync_test_access()')<mod.index('if interrupted && self.visuals.location.key == scope && self.visuals.accessible()')
s=s[s.index('mod presentation {'):s.index('pub(in super::super) use presentation::')].rstrip().removesuffix('#[cfg(target_os = "ios")]')
s=s.replace('#[cfg(target_os = "ios")]','')
code='mod game {mod visuals {mod pause {use std::time::Instant;\n'+s+'''
#[test] fn transient() {
 use presentation::Hold;
 let g=Hold::new();
 for t in 0..100 {
 let at=t*1000;
 g.event(0,at);g.event(0,at+1);assert!(g.held(||at+2));
 g.event(1,at+20);g.event(1,at+25);assert!(g.held(||at+40));
 g.event(3,at+60);assert!(!g.held(||at+61));assert!(g.take_return());assert!(!g.take_return());
 }
}
#[test] fn background_or_denied() {
 let g=presentation::Hold::new();
 g.event(0,1);g.event(3,5);assert!(g.held(||60000));
 g.event(1,60001);g.event(2,60050);assert!(!g.held(||60100));assert!(!g.take_return());
}
#[test] fn timeout_and_interruption() {
 let g=presentation::Hold::new();
 g.event(0,1);g.event(1,2);g.event(3,352);assert!(!g.held(||353));assert!(!g.take_return());
 g.event(0,400);g.event(1,405);g.event(3,415);g.event(0,418);
 assert!(!g.take_return());assert!(g.held(||2000));
}
#[test] fn bridge() {
 use presentation::*;
 presentation_step(0);assert!(hold_frame());presentation_step(1);presentation_step(3);
 assert!(!hold_frame());assert!(take_return());assert!(!take_return());
}
}}}
'''
with tempfile.TemporaryDirectory() as t:
 f=Path(t)/'gate.rs';f.write_text(code)
 subprocess.run(['rustc','--edition=2021','--test',str(f),'-o',t+'/test'],check=True)
 subprocess.run([t+'/test'],check=True)
