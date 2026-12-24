"""Portable regression gates. Pass the patched host and engine directories; uses rustc and swiftc from PATH or env."""
from pathlib import Path
import tempfile, subprocess, sys, os, re
HOST, ENGINE = map(Path, sys.argv[1:3])
def load(base,path): return (base/path).read_text()
def seg(s,a,b): return s[s.index(a):s.index(b,s.index(a)+len(a))]
def check(x, message): assert x, message
RUST=os.getenv('RUSTC','rustc'); SWIFT=os.getenv('SWIFTC','swiftc')
with tempfile.TemporaryDirectory() as d:
 d=Path(d); proto=ENGINE/'crates/horizon-protocol/src'; client=ENGINE/'crates/horizon-client/src'; conn=load(proto,'connection.rs'); buf=load(proto,'buf.rs'); lan=load(client,'lan/conn.rs'); pool=load(client,'lan/io_pool.rs'); remote=load(client,'game/remote.rs')
 pname='crates/horizon-protocol/src/connection/local_clock.rs'; clock=(ENGINE/pname).resolve()
 check('ServerHello { name: String => StrN<16>' in load(proto,'packets/login.rs'), 'login packet bound')
 check('reader.string(N)' in buf or 'r.string(N)' in buf, 'StrN decoder')
 harness='''#![allow(dead_code,unused_imports)]
use std::{time::{Duration,Instant},sync::{Arc,atomic::{AtomicI64,Ordering}},io::{Read,Write}};
mod proto {
#[derive(Debug)] pub struct Error(String); impl Error { pub fn new(s:impl Into<String>)->Self{Self(s.into())} }
type Result<T>=std::result::Result<T,Error>;
'''+seg(buf,'pub struct Reader', '    /// A network NBT tag')+'}\n'+seg(buf,'#[derive(Default)]\npub struct Writer','    pub fn nbt(&mut self, tag')+'}\n'+seg(buf,'pub fn write_varint','pub fn varint_size')+'}\n'
 paths=f'#[path="{clock}"] pub mod local_clock;'
 harness+='mod wire {\n'+seg(conn,'use std::{','pub mod local_clock;')+paths+'\n'+seg(conn,'/// Called when a','/// What a connection runs over.')+'\n impl Pipe { pub fn budget(&mut self,d:Duration){*self.timeout.lock().unwrap()=Some(d);} } }\n'
 ffi=seg(load(HOST,'scripts/bridge/ios_ffi.rs'),'pub unsafe extern "C" fn voxel_play','#[path = "resource_zip.rs"]')
 harness+='mod entry { use std::ffi::{CStr,c_char}; mod voxel {pub fn play(n:String,_:i32,_:i32)->bool{!n.is_empty()} }\n'+ffi+'}\n'
 harness+='mod horizon_protocol { pub mod connection { pub use crate::wire::local_clock; } } const KEEP_ALIVE_EVERY:Duration=Duration::from_secs(15);\n'+seg(lan,'struct KeepAliveWatch {','#[cfg(test)]')
 harness+='''
#[test] fn game_entry_boundary() {
 use std::ffi::CString;
 for (n,ok) in [("",false),("ab",false),("abc",true),("Player_123456789",true),("Player_1234567890",false),("Player_12345678901",false),("Two Names",false),("игрок",false)] {
  let n=CString::new(n).unwrap(); assert_eq!(unsafe {entry::voxel_play(n.as_ptr(),0,0)},i32::from(ok));
 }
 assert_eq!(unsafe{entry::voxel_play(std::ptr::null(),0,0)},0);
}
fn send_name(n:&str)->(bool, usize) {
 let(mut a,mut b)=wire::Pipe::pair(); let mut w=proto::Writer::new();w.string(n);
 a.write_all(&w.data).unwrap(); let mut packet=vec![0;w.data.len()]; b.read_exact(&mut packet).unwrap();
 let result=proto::Reader::new(&packet).string(16);
 if result.is_ok(){ b.write_all(&[1]).unwrap(); } drop(b);
 let got=a.read(&mut[0]).unwrap(); (result.is_ok(),got)
}
#[test] fn old_long_name_causes_real_local_pipe_eof(){ assert_eq!(send_name("Player_12345678901"),(false,0)); }
#[test] fn two_separate_joins_get_real_reply(){ for n in ["Player_123456789","Player_123456789"] { assert_eq!(send_name(n),(true,1)); } }
#[test] fn local_resume_preserves_reader_and_keepalive_but_tcp_still_expires(){
 use std::{thread,sync::mpsc};
 wire::local_clock::set_active(true); let(mut a,mut b)=wire::Pipe::pair(); a.budget(Duration::from_millis(80));
 let room=Duration::from_millis(120); let limit=Duration::from_secs(30);
 let watch=|local| KeepAliveWatch{local,start:wire::local_clock::stamp(local,Instant::now())-limit+room,alive:Arc::new(AtomicI64::new(-1))};
 let local=watch(true);let tcp=watch(false);wire::local_clock::set_active(false);wire::local_clock::set_active(false);
 let (send,recv)=mpsc::channel(); let job=thread::spawn(move ||{let mut b=[0];send.send((a.read(&mut b),b)).unwrap();});
 thread::sleep(Duration::from_millis(180));assert!(recv.try_recv().is_err());assert!(!local.timed_out());assert!(tcp.timed_out());
 wire::local_clock::set_active(true);wire::local_clock::set_active(true); b.write_all(&[11]).unwrap();
 let (len,data)=recv.recv_timeout(Duration::from_secs(2)).unwrap();assert_eq!(len.unwrap(),1);assert_eq!(data,[11]);job.join().unwrap();
}
#[test] fn genuine_foreground_timeout_still_fires(){wire::local_clock::set_active(true);let(mut a,_peer)=wire::Pipe::pair(); a.budget(Duration::from_millis(8));assert_eq!(a.read(&mut[0]).unwrap_err().kind(),std::io::ErrorKind::TimedOut);}
#[test] fn explicit_close_visible_while_suspended_and_next_pair_clean(){
 wire::local_clock::set_active(false);let(mut a,b)=wire::Pipe::pair(); b.shutdown(); assert_eq!(a.read(&mut[0]).unwrap(),0);
 wire::local_clock::set_active(true);assert_eq!(send_name("Player_2"),(true,1));
}
'''
 (d/'harness.rs').write_text(harness)
 def run(args): subprocess.run(list(map(str,args)),check=True)
 run([RUST,'--edition=2024','--test',d/'harness.rs','-o',d/'checks']);run([d/'checks','--test-threads=1'])
 # Exact Swift predicate from the shipping UI, not a separately rewritten validator.
 skins=load(HOST,'ios/PlayerSkins.swift'); policy=seg(skins,'enum HPEGameNameLimit','struct HPEGameNickField')
 script='import Foundation\n'+policy+'''
let n = String(repeating:"A",count:16), legacy = n + "BC"
let checks: [(String,String,Bool)] = [
 ("",n,true),(String(n.dropLast()),n,true),(n,n+"X",false),("",n+"X",false),
 (legacy,String(legacy.dropLast()),true),(legacy,n,true),(legacy,n+"Z",false),
 (legacy,legacy+"D",false),(n,n,true),(n,"",true),("",String(repeating:"😀",count:8),true),("",String(repeating:"😀",count:9),false)]
for (old,next,expected) in checks { precondition(HPEGameNameLimit.canChange(from:old,to:next)==expected) }
print("\\(checks.count) inline editing cases passed")
'''
 (d/'entry.swift').write_text(script);run([SWIFT,d/'entry.swift','-o',d/'entry']);run([d/'entry'])
 timing=seg(skins,'enum HPEGameHintTiming','struct HPEGameNickField'); timer_test='''import Foundation
@main struct TimingTest {
 static func main() async {
   let first=Task { await HPEGameHintTiming.elapsed() }
   try! await Task.sleep(for:.milliseconds(100))
   first.cancel() // second tap or navigation dismissing the original field
   let firstResult=await first.value; precondition(!firstResult)
   let clock=ContinuousClock(); let start=clock.now; let second=await HPEGameHintTiming.elapsed()
   precondition(second && start.duration(to:clock.now) >= .seconds(3))
   print("Hint clock: cancelled attempt cannot dismiss renewed hint; full three seconds verified")
 }
}
'''
 (d/'timer.swift').write_text(timing+timer_test);run([SWIFT,'-parse-as-library',d/'timer.swift','-o',d/'timer']);run([d/'timer'])
 for f in ['App','PlayerSkins','LauncherAssistantInteraction','LauncherAssistantPlan','LauncherAssistantBatch','LauncherAssistantWire']:
  run([SWIFT,'-frontend','-parse',HOST/'ios'/f'{f}.swift'])
 app=load(HOST,'ios/App.swift'); bridge=load(HOST,'scripts/bridge/voxel.rs')
 checks=[
 ('red text below field',skins.index('HPEGameNickEntry(placeholder:')<skins.index('Text("Максимум 16 символов")') and 'foregroundStyle(Color.red)' in skins),
 ('repeat restarts 3 seconds', 'hintID = UUID()' in skins and '.task(id:hintID)' in skins and 'hintID == id else' in skins),
 ('accessibility and lifecycle', 'accessibilityReduceMotion' in skins and '.transition(.opacity)' in skins and 'UIAccessibility.isVoiceOverRunning' in skins and '.onDisappear { hintID = nil }' in skins),
 ('both attempted typing and paste/text services warn', skins.count('parent.overLimit()')==2),
 ('three visible fields',skins.count('HPEGameNickField(placeholder:')==2 and app.count('HPEGameNickField(placeholder:')==1),
 ('no launch popup or nickname truncation',bool(re.search(r'guard rust\(nick\) != nil else \{ page = .profile; return \}',app))),
 ('feedback on field', 'shouldChangeCharactersIn range:' in skins and 'field.rightView = counter' in skins and 'parent.text = next' in skins),
 ('profile FFI validates bounds', '(3..=16).contains(&n.len())' in load(HOST,'src/lib.rs')),
 ('game lifecycle active', 'local_clock::set_active(true)' in bridge and 'local_clock::set_active(false)' in bridge),
 ('pool clocks maintained',pool.count('local_clock::stamp')>=4 and 'peer_now.saturating_duration_since(self.last_read)' in pool),
 ('real read EOF never suppressed','Ok(0) => return self.end(now, "Disconnected")' in pool),
 ('play keepalive active clock',lan.count('local_clock::stamp')>=4),
 ('local error safe navigation','title.enter_singleplayer();\n                title.failed(problem);' in remote),
 ('stop/save failure retained','text.push_str(&format!("\\n{failure}"));' in remote and 'else { return Err(failure); }' in remote),
 ('normal remote reconnect unchanged','else { self.reconnect_after(&reason, key.as_deref(), from_server) }' in remote),
 ('local retry not sent to TCP','if self.integrated.is_some()' in remote and 'self.extras_left();' in remote)]
 for name,res in checks: check(res,name)
 print(f'{len(checks)} source-wiring checks passed; 6 Swift files parsed.')
