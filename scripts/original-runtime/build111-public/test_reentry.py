#!/usr/bin/env python3
"""Exercise the actual patched Play queue, user_event, normal return and idle cleanup.
Swift/UIKit, graphics, save and the complete original admission implementation
are not run on this host. The fixture retains real std worker handles.
Usage: python3 test_reentry.py path/to/patched/engine/crates/horizon-client/src/game/voxel.rs"""
from pathlib import Path
import subprocess,sys,tempfile
s=Path(sys.argv[1]).read_text()
def span(a,b):
 assert s.count(a)==s.count(b)==1,(a,b)
 return s[s.index(a):s.index(b,s.index(a))]
play=span('pub fn play(name:','struct Host {')
exitfn=span('    fn finish_requested_return(','\n}\n\nimpl ApplicationHandler for Host')
wake=span('    fn user_event(&mut self, el:', '    fn window_event(&mut self, el:')
idle=span('    fn about_to_wait(&mut self, el:', '        #[cfg(feature="pe-original-code-runtime")]\n        if let Some(App::Ready(owned))=&mut self.game {\n            if owned.game(|split|split.host.pe_original_suspended())')
assert 'release(&mut split.host.window' in exitfn
preamble=r"""
#![allow(dead_code,unused_variables)]
use std::{cell::{Cell,RefCell},sync::Arc,thread,time::{Duration,Instant}};
macro_rules! info {($($arg:tt)*) => { let _=format_args!($($arg)*); } }
macro_rules! warn {($($arg:tt)*) => { let _=format_args!($($arg)*); } }
mod log {pub(crate) use super::{info,warn};}
mod friends {pub(super) fn reset_party(){}}
mod pe_original_runtime {pub(super) fn after_actual_app_drop(){super::trace("drop")}}
mod game {
 pub mod world_loading {pub fn relinquish_unused_preload()->Result<(),String>{Ok(())}}
 pub mod resource_worker {pub fn resources_quiescent()->Result<bool,String>{Ok(!super::super::RETIRED_BUSY.get())}}
}
thread_local! {static RETIRED_BUSY:Cell<bool>=const{Cell::new(false)};static TRACE:RefCell<Vec<&'static str>>=const{RefCell::new(Vec::new())};}
fn trace(s:&'static str){TRACE.with_borrow_mut(|v|v.push(s))}
mod voxel {
 use super::*;
 struct Launch{name:String,mode:i32,delay:i32}
 thread_local!{static REQUEST:RefCell<Option<Launch>>=const{RefCell::new(None)}; static WAKE:RefCell<Option<Proxy>>=const{RefCell::new(Some(Proxy))};static RETURN:Cell<bool>=const{Cell::new(false)};static TOUCH:RefCell<u32>=const{RefCell::new(0)};}
 struct Proxy;
 impl Proxy{fn send_event(&self,_:())->Result<(),()>{REQUEST.with_borrow(|r| assert!(r.is_some()));Ok(())}}
 struct Window;impl Window{fn set_visible(&self,_:bool){trace("hide")} fn request_redraw(&self){}}
 struct Renderer;impl Renderer{fn release_surface(&mut self){}}
 struct State {window:Option<Arc<Window>>,renderer:Option<Renderer>}
 struct Settings; impl Settings{fn save(&self,_:&()){}}
 struct Tail{handle:thread::JoinHandle<()>}
 impl Tail{fn finish(self)->Result<(),String>{assert!(self.handle.is_finished(),"early main thread join");self.handle.join().unwrap();trace("join");Ok(())}}
 struct Game{settings:Settings,window:Option<Arc<Window>>,renderer:Option<Renderer>,rest_loader:Option<Tail>}
 impl Game{fn options_path(){}fn release_keyboard_mouse(&mut self){}fn pe_original_end_launch(&mut self){}}
 struct Split{host:Game}
 impl Split {fn game<T>(&mut self,f:impl FnOnce(&mut Self)->T)->T{f(self)}}
 enum App{Ready(Split),Loading(State)}
 impl App{fn exiting(&mut self,_:&ActiveEventLoop){trace("save")}}
 struct Host{game:Option<App>,reap_until:Option<Instant>,original_pending:Option<()>,splash:bool,opens:usize,denied:bool}
 enum ControlFlow{Wait,WaitUntil(Instant)}
 #[derive(Default)]struct ActiveEventLoop(Cell<bool>);
 impl ActiveEventLoop{fn set_control_flow(&self,x:ControlFlow){self.0.set(matches!(x,ControlFlow::WaitUntil(_)));}}
 struct UI{failure:fn(&str),present:fn()}
 fn ui()->UI{UI{failure:|_|trace("refusal"),present:||trace("present")}}
 fn benchmark_running()->bool{false} fn leave_benchmark()->Result<(),String>{Ok(())}
 mod narrator{pub(super) fn stop(){}}
 fn reset_gyro(){}fn clear_inventory_touch(){}
 """
impls=r"""
 impl Host{
 fn new()->Self{Self{game:None,original_pending:None,reap_until:None,splash:false,opens:0,denied:false}}
 fn pe_original_begin_play(&mut self,el:&ActiveEventLoop,_:Launch){trace("admission");if self.denied {self.leave(el,Some(String::from("denied")));return;}self.opens+=1;
 self.game=Some(App::Ready(Split{host:Game{settings:Settings,window:Some(Arc::new(Window)),renderer:Some(Renderer),rest_loader:None}}));}
 fn pe_original_cancel_pending_before_leave(&mut self,_:bool){self.original_pending=None;}
 fn pe_original_poll_play(&mut self,_:&ActiveEventLoop){}
 """
tests=r"""
 }
 #[test]fn first_exit_second_play_via_actual_queue_and_idle_entry(){
   let el=ActiveEventLoop::default();let mut h=Host::new();
   assert!(play("Player".into(),2,0));h.user_event(&el,());assert_eq!(h.opens,1);
   let (send,recv)=std::sync::mpsc::channel::<()>();let job=thread::spawn(move||recv.recv().unwrap());
   let Some(App::Ready(split))=&mut h.game else{panic!()};split.host.rest_loader=Some(Tail{handle:job});
   RETURN.set(true);h.about_to_wait(&el);assert!(h.game.is_some());assert!(el.0.get());
   assert!(!TRACE.with_borrow(|v|v.contains(&"hide")));
   send.send(()).unwrap();let stop=Instant::now()+Duration::from_secs(3);
   while h.game.is_some(){assert!(Instant::now()<stop);h.about_to_wait(&el);thread::yield_now();}
   assert_eq!(TRACE.with_borrow(|v|v.clone()),vec!["admission","save","join","hide","drop","present"]);
   assert!(play("Player".into(),2,0));assert!(!play("DoubleTap".into(),2,0));
   // Idle before a coalesced/delayed proxy notification: consume exactly once.
   h.about_to_wait(&el);h.user_event(&el,());assert_eq!(h.opens,2);
 }
 #[test]fn normal_proxy_first_then_idle_does_not_duplicate(){let e=ActiveEventLoop::default();let mut h=Host::new();
   for i in 1..=3{assert!(play("Player".into(),2,0));h.user_event(&e,());h.about_to_wait(&e);assert_eq!(h.opens,i);
   RETURN.set(true);h.about_to_wait(&e);assert!(h.game.is_none());}}
 #[test]fn reaps_without_a_second_play_stops_when_quiet(){let e=ActiveEventLoop::default();let mut h=Host::new();
   RETIRED_BUSY.set(true);assert!(play("Player".into(),2,0));h.user_event(&e,());RETURN.set(true);h.about_to_wait(&e);
   assert!(e.0.get());assert!(h.reap_until.is_some());RETIRED_BUSY.set(false);h.about_to_wait(&e);assert!(!e.0.get());assert!(h.reap_until.is_none());assert_eq!(h.opens,1);}
 #[test]fn cleanup_budget_is_not_admission(){let e=ActiveEventLoop::default();let mut h=Host::new();
   RETIRED_BUSY.set(true);h.reap_until=Some(Instant::now()-Duration::from_secs(2));h.about_to_wait(&e);assert!(!e.0.get());assert_eq!(h.opens,0);
   h.denied=true;assert!(play("Player".into(),2,0));h.about_to_wait(&e);assert!(h.game.is_none());assert!(TRACE.with_borrow(|v|v.contains(&"refusal")));}
 #[test]fn failed_wake_does_not_leave_ghost_request(){WAKE.with_borrow_mut(|p|*p=None);assert!(!play("Player".into(),2,0));assert!(REQUEST.with_borrow(Option::is_none));}
 }
"""
code=preamble.replace('macro_rules! info','#[macro_export] macro_rules! info').replace('macro_rules! warn','#[macro_export] macro_rules! warn')+play+impls+exitfn+wake+idle+'\n    }\n'+tests
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'fixture.rs';p.write_text(code);exe=p.with_suffix('')
 subprocess.run(['rustc','--edition=2024','--cfg','feature="pe-original-code-runtime"','--test',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe),'--test-threads=1'],check=True)
