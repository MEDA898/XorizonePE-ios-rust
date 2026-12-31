"""Run production B111/B112 Play queue, worker admission and retirement code
on a std-only host. UIKit, renderer, game loading, package filesystem and SDK
authorization bodies use minimal fixtures; native worker/receipt joins,
deadlines, and the optional prepared-file writer are actual source.
Usage: python3 test_reentry.py path/to/engine
"""
from pathlib import Path
import os,subprocess,sys,tempfile
root=Path(sys.argv[1]).resolve()
game=root/'crates/horizon-client/src/game'
rt=root/'crates/horizon-client/src/pe_original_runtime'
prepared=root/'crates/horizon-core/src/prepared_files.rs'
s=(game/'voxel.rs').read_text()
la=(game/'pe_original_launch.rs').read_text()
def span(t,a,b):
 assert t.count(a)==t.count(b)==1,(a,b)
 return t[t.index(a):t.index(b,t.index(a))]
play=span(s,'pub fn play(name:', 'struct Host {')
exitfn=span(s,'    fn finish_requested_return(', '\n}\n\nimpl ApplicationHandler for Host')
wake=span(s,'    fn user_event(&mut self, el:', '    fn window_event(&mut self, el:')
idle=span(s,'    fn about_to_wait(&mut self, el:', '        #[cfg(feature="pe-original-code-runtime")]\n        if let Some(App::Ready(owned))=&mut self.game {\n            if owned.game(|split|split.host.pe_original_suspended())')
poll=span(s,'        #[cfg(feature="pe-original-code-runtime")]\n        {\n            self.pe_original_poll_play(el);','        if let Some(result) = benchmark_result()')
launch=la[:la.index(' pub(super) fn pe_original_attach_ready_game')] + la[la.index(' /// Called only by Host::leave'):]
# Preserve the real methods being tested; only game/UI presentation and the
# authorization implementation behind the existing call are fixture seams.
preamble=r'''
#![allow(dead_code,unused_variables,unused_imports,dropping_copy_types)]
extern crate self as horizon_core;
extern crate self as horizon_protocol;
extern crate self as winit;
extern crate self as log;
use std::{cell::{Cell,RefCell},sync::{Arc,atomic::{AtomicUsize,Ordering}},thread,time::{Duration,Instant}};
#[macro_export]macro_rules! info {($($arg:tt)*)=>{let _=format_args!($($arg)*);}}
#[macro_export]macro_rules! warn {($($arg:tt)*)=>{let _=format_args!($($arg)*);}}
#[path="PREPARED"] pub mod prepared_files;
pub mod connection{pub mod local_clock{pub fn stamp(_:bool,t:std::time::Instant)->std::time::Instant{t}}}
pub mod application{pub trait ApplicationHandler{}}
pub mod event_loop{
 use super::*;
 pub enum ControlFlow{Wait,WaitUntil(Instant)}
 #[derive(Default)]pub struct ActiveEventLoop{pub timed:Cell<bool>}
 impl ActiveEventLoop{pub fn set_control_flow(&self,f:ControlFlow){self.timed.set(matches!(f,ControlFlow::WaitUntil(_)));}}
 #[derive(Clone,Default)]pub struct Proxy(pub Arc<AtomicUsize>);
 impl Proxy{pub fn send_event(&self,_:())->Result<(),()>{self.0.fetch_add(1,Ordering::Relaxed);Ok(())}}
}
use event_loop::{ActiveEventLoop,ControlFlow,Proxy};
thread_local!{static TRACE:RefCell<Vec<&'static str>>=const{RefCell::new(Vec::new())};static DENIED:Cell<bool>=const{Cell::new(false)};}
fn trace(s:&'static str){TRACE.with_borrow_mut(|t|t.push(s))}
mod pe_original_runtime {
 use super::*;
 #[path="OWNED"] pub mod owned_worker;
 #[path="DEADLINE"] pub mod launch_wait;
 #[derive(Clone)]pub struct ClientPreparation{pub package:u32}
 pub mod activation{
  pub type LoadTicket=u32;pub type PackageSetIdentity=u32;
  pub fn cancel_preparation_on_leave(_:bool,_:bool,_:bool,_:bool,_:bool)->bool{false}
 }
 pub mod loading{
  #[derive(Debug)]pub struct VerifiedSelection; impl VerifiedSelection{pub fn packages(&self)->[u8;0]{[]}}
  pub struct PreparedOriginal;
  pub fn any_enabled_code_install<T>(_:&std::path::Path,_:&T)->Result<bool,String>{Ok(false)}
  pub fn prepare_selection<T>(_:(),_:&T,_:&std::path::Path,_:&std::path::Path)->Result<Option<VerifiedSelection>,String>{Ok(None)}
  pub fn load_authorized(p:u32,_:VerifiedSelection,_:())->(u32,u32,Result<PreparedOriginal,String>){(p,0,Ok(PreparedOriginal))}
 }
 pub enum AdmissionAction{Vanilla,Reuse(u32),Load{permit:u32,selection:loading::VerifiedSelection}}
 pub fn decide(s:Option<loading::VerifiedSelection>,q:Result<bool,String>)->Result<AdmissionAction,String>{
  assert!(q?); trace("admission"); if DENIED.get(){Err("fixture refused".into())}else{assert!(s.is_none());Ok(AdmissionAction::Vanilla)}
 }
 pub fn client_preparation(package:u32)->Result<ClientPreparation,String>{Ok(ClientPreparation{package})}
 pub fn accept_loaded(t:(u32,u32,Result<loading::PreparedOriginal,String>))->Result<u32,String>{t.2.map(|_|t.1)}
 pub fn before_actual_app_open()->Result<(),String>{assert!(owned_worker::original_workers_quiescent()?);Ok(())}
 pub fn after_actual_app_drop(){trace("drop")}
 pub fn poison(){trace("poison")}
 pub fn cancel_authorized_load(){trace("cancel")}
 pub mod host{pub const ALLOWED_IMPORTS:()=();}
}
mod pe_registry_install{pub fn fresh_runtime_registry(_: &std::path::Path)->Result<(),String>{Ok(())}}
mod game {
 use super::*;
 #[path="RESWORKER"] pub mod resource_worker;
 pub mod world_loading{pub fn relinquish_unused_preload()->Result<(),String>{Ok(())}}
 mod friends{pub fn reset_party(){}}
 pub struct Window;impl Window{fn set_visible(&self,_:bool){trace("hide")}fn request_redraw(&self){}}
 pub struct Renderer;impl Renderer{fn release_surface(&mut self){}}
 pub struct State{window:Option<Arc<Window>>,renderer:Option<Renderer>}
 pub struct Mods{enabled:Vec<String>}
 pub struct Settings{mods:Mods}
 impl Settings{fn save(&self,_:&()){ }fn load(_:&())->Self{Self{mods:Mods{enabled:vec![]}}}}
 pub struct Tail{handle:resource_worker::ResourceWorker<Result<(),String>>}
 impl Tail{fn finish(self)->Result<(),String>{assert!(self.handle.is_finished());self.handle.join().unwrap()}}
 pub struct Game{settings:Settings,window:Option<Arc<Window>>,renderer:Option<Renderer>,rest_loader:Option<Tail>}
 impl Game{
  fn options_path(){}fn game_dir()->std::path::PathBuf{std::env::temp_dir()}
  fn release_keyboard_mouse(&mut self){}fn pe_original_end_launch(&mut self){}
 }
 pub struct Split{host:Game}
 impl Split{fn game<T>(&mut self,f:impl FnOnce(&mut Self)->T)->T{f(self)}}
 pub enum App{Ready(Split),Loading(State)}
 impl App{fn exiting(&mut self,_:&ActiveEventLoop){trace("save")}fn resumed(&mut self,_:&ActiveEventLoop){trace("open")}}
 pub mod voxel{
  use super::*;
  struct Launch{name:String,mode:i32,delay:i32}
  thread_local!{
   static REQUEST:RefCell<Option<Launch>>=const{RefCell::new(None)};
   static WAKE:RefCell<Option<Proxy>>=RefCell::new(Some(Proxy::default()));
   static FIRST_FRAME:Cell<bool>=const{Cell::new(false)};
   static RETURN:Cell<bool>=const{Cell::new(false)};
   static TOUCH:RefCell<u32>=const{RefCell::new(0)};
  }
  struct Host{game:Option<App>,reap_until:Option<Instant>,original_pending:Option<pe_original_launch::PendingPlay>,
      original_for_game:Option<pe_original_runtime::ClientPreparation>,splash:bool}
  struct UI{failure:fn(&str),present:fn(),report:fn(&str)}
  fn ui()->UI{UI{failure:|_|trace("refusal"),present:||trace("present"),report:|_|trace("report")}}
  fn load(_:Launch,_:Option<&pe_original_runtime::ClientPreparation>)->Result<App,String>{
   Ok(App::Ready(Split{host:Game{settings:Settings::load(&()),window:Some(Arc::new(Window)),renderer:Some(Renderer),rest_loader:None}}))
  }
  fn benchmark_running()->bool{false}fn leave_benchmark()->Result<(),String>{Ok(())}
  mod narrator{pub(super) fn stop(){}}
  fn reset_gyro(){}fn clear_inventory_touch(){}
  mod pe_original_launch{
    LAUNCH
  }
'''
impls=r'''
  impl Host{
   fn new()->Self{Self{game:None,reap_until:None,original_pending:None,original_for_game:None,splash:false}}
   fn pe_original_attach_ready_game(&mut self)->Result<(),String>{Ok(())}
'''
tests=r'''
  }
  fn eventually(h:&mut Host,el:&ActiveEventLoop,done:impl Fn(&Host)->bool){
   let end=Instant::now()+Duration::from_secs(3);
   while !done(h) {
    assert!(Instant::now()<end,"event-loop stage timeout");
    h.about_to_wait(el);h.user_event(el,());thread::yield_now();
   }
  }
  fn launch(h:&mut Host,el:&ActiveEventLoop){
   assert!(play("Player".into(),2,0));h.user_event(el,());
   eventually(h,el,|h|h.game.is_some());
  }
  fn leave_game(h:&mut Host,el:&ActiveEventLoop){
   RETURN.set(true);h.about_to_wait(el);assert!(h.game.is_none());
  }
  fn count(needle:&str)->usize{TRACE.with_borrow(|v|v.iter().filter(|&&s|s==needle).count())}
  fn cache_root(tag:&str)->std::path::PathBuf{
   let p=std::env::temp_dir().join(format!("hpe-b112-{}-{tag}",std::process::id()));
   std::fs::create_dir_all(p.join("data/demo")).unwrap();
   std::fs::write(p.join("horizon-resources.json"),b"fixture").unwrap();
   std::fs::write(p.join("data/demo/a"),vec![42u8;65536]).unwrap();
   p
  }
  // The production private-mount guard must keep refusing noncanonical
  // aliases even when the target belongs to the same test generation.
  #[cfg(unix)]
  #[test]fn noncanonical_private_mount_is_still_rejected(){
   use std::{fs,os::unix::fs::symlink};
   let base=cache_root("mount-base");let out=cache_root("mount-out");
   prepared_files::write(&base).unwrap();
   fs::remove_dir_all(out.join("data")).unwrap();
   symlink(base.join("data"),out.join("data")).unwrap();
   let alias=out.with_extension("alias");symlink(&out,&alias).unwrap();
   assert_eq!(alias.canonicalize().unwrap(),out);
   assert!(prepared_files::borrow_unmodified_subtrees(&alias,&base).is_none());
   let lease=prepared_files::borrow_unmodified_subtrees(&out,&base).unwrap();
   assert!(prepared_files::find(&out.join("data/demo/a")).is_some());
   drop(lease);fs::remove_file(alias).unwrap();
   fs::remove_dir_all(out).unwrap();fs::remove_dir_all(base).unwrap();
  }
  #[test]fn full_play_exit_second_play_cancels_optional_writer_but_waits_actual_join(){
   let el=ActiveEventLoop::default();let mut host=Host::new();launch(&mut host,&el);
   assert_eq!(count("admission"),1);assert_eq!(count("open"),1);
   let root=cache_root("writer");let ticket=prepared_files::MissingWrite::reserve(&root).unwrap().unwrap();
   let (release,hold)=std::sync::mpsc::channel::<()>();
   let (cancelled,seen)=std::sync::mpsc::channel::<std::io::Result<()>>();
   let (finish,finish_wait)=std::sync::mpsc::channel::<()>();
   // Actual background ticket and worker; keep the std thread alive after
   // cancellation to ensure the new entry is still refused until real join.
   let worker=resource_worker::ResourceWorker::spawn(thread::Builder::new(),move||{
    hold.recv().unwrap();cancelled.send(ticket.write()).unwrap();finish_wait.recv().unwrap();
   }).unwrap();drop(worker);
   leave_game(&mut host,&el);
   assert!(prepared_files::MissingWrite::reserve(&root).unwrap().is_none());
   assert!(play("Player".into(),2,0));host.user_event(&el,());
   assert!(matches!(host.original_pending,Some(pe_original_launch::PendingPlay::Drain{..})));
   assert!(el.timed.get());assert_eq!(count("admission"),1);
   release.send(()).unwrap();
   let result=seen.recv_timeout(Duration::from_secs(2)).unwrap();
   assert_eq!(result.unwrap_err().kind(),std::io::ErrorKind::Interrupted,"old Build111 waits for the optional write instead");
   host.about_to_wait(&el);assert_eq!(count("admission"),1);assert_eq!(count("open"),1);
   finish.send(()).unwrap();eventually(&mut host,&el,|h|h.game.is_some());
   assert_eq!(count("admission"),2);assert_eq!(count("open"),2);
   assert!(!root.join("horizon-data.bin").exists());
   assert!(!std::fs::read_dir(&root).unwrap().flatten().any(|e|e.file_name().to_string_lossy().ends_with(".tmp")));
   prepared_files::MissingWrite::reserve(&root).unwrap().unwrap().write().unwrap();
   assert_eq!(prepared_files::read(&root.join("data/demo/a")).unwrap(),vec![42;65536]);
   leave_game(&mut host,&el);std::fs::remove_dir_all(root).unwrap();
  }
  #[test]fn late_writer_created_after_exit_is_also_cancelled_and_joined(){
   let el=ActiveEventLoop::default();let mut host=Host::new();launch(&mut host,&el);leave_game(&mut host,&el);
   let root=cache_root("late");let ticket=prepared_files::MissingWrite::reserve(&root).unwrap().unwrap();
   let (release,hold)=std::sync::mpsc::channel::<()>();let (send,recv)=std::sync::mpsc::channel();
   let worker=resource_worker::ResourceWorker::spawn(thread::Builder::new(),move||{hold.recv().unwrap();send.send(ticket.write()).unwrap();}).unwrap();drop(worker);
   assert!(play("Player".into(),2,0));host.about_to_wait(&el);
   assert_eq!(count("admission"),1);release.send(()).unwrap();
   assert_eq!(recv.recv_timeout(Duration::from_secs(2)).unwrap().unwrap_err().kind(),std::io::ErrorKind::Interrupted);
   eventually(&mut host,&el,|h|h.game.is_some());
   assert_eq!(count("admission"),2);leave_game(&mut host,&el);std::fs::remove_dir_all(root).unwrap();
  }
  #[test]fn legitimate_native_worker_and_original_worker_are_never_bypassed(){
   let el=ActiveEventLoop::default();let mut host=Host::new();launch(&mut host,&el);leave_game(&mut host,&el);
   let (release,hold)=std::sync::mpsc::channel::<()>();
   let native=resource_worker::ResourceWorker::spawn(thread::Builder::new(),move||hold.recv().unwrap()).unwrap();drop(native);
   let (release_original,hold_original)=std::sync::mpsc::channel::<()>();
   let original=pe_original_runtime::owned_worker::OwnedOriginalWorker::spawn("retiring fixture",move||hold_original.recv().unwrap(),||{}).unwrap();drop(original);
   assert!(play("Player".into(),2,0));host.user_event(&el,());assert_eq!(count("admission"),1);
   release.send(()).unwrap();
   let end=Instant::now()+Duration::from_secs(3);
   while !resource_worker::resources_quiescent().unwrap(){assert!(Instant::now()<end);host.about_to_wait(&el);thread::yield_now();}
   host.about_to_wait(&el);assert_eq!(count("admission"),1);
   release_original.send(()).unwrap();eventually(&mut host,&el,|h|h.game.is_some());
   assert_eq!(count("admission"),2);leave_game(&mut host,&el);
  }
  #[test]fn second_play_revalidates_and_refusal_is_not_hidden(){
   let el=ActiveEventLoop::default();let mut host=Host::new();launch(&mut host,&el);leave_game(&mut host,&el);
   DENIED.set(true);assert!(play("Player".into(),2,0));host.user_event(&el,());
   eventually(&mut host,&el,|h|h.original_pending.is_none());
   assert_eq!(count("admission"),2);assert_eq!(count("open"),1);assert!(count("refusal")>0);
  }
  #[test]fn repeated_cycles_dispatch_once_and_idle_fallback_keeps_pending_request(){
   let el=ActiveEventLoop::default();let mut host=Host::new();
   for i in 1..=3 {
    assert!(play("Player".into(),2,0));assert!(!play("Duplicate".into(),2,0));host.about_to_wait(&el);host.user_event(&el,());
    eventually(&mut host,&el,|h|h.game.is_some());assert_eq!(count("admission"),i);assert_eq!(count("open"),i);
    leave_game(&mut host,&el);
   }
  }
 }
}
'''
code=preamble.replace('PREPARED',str(prepared)).replace('OWNED',str(rt/'owned_worker.rs')).replace('DEADLINE',str(rt/'launch_wait.rs')).replace('RESWORKER',str(game/'resource_worker.rs')).replace('LAUNCH',launch)+play+impls+exitfn+wake+idle+poll+'\n    }\n'+tests
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'fixture.rs';p.write_text(code);exe=p.with_suffix('')
 subprocess.run(['rustc','--edition=2024','--cfg','feature="pe-original-code-runtime"','--test',str(p),'-o',str(exe)],check=True)
 # A macOS runner's TMPDIR commonly traverses /var -> /private/var.
 # The production private-mount guard requires canonical root paths and
 # exact absolute link destinations. Give the unchanged unit tests their
 # own canonical temporary root; never normalize inside the mount guard.
 test_tmp=Path(d).resolve()/'test-data'
 test_tmp.mkdir()
 subprocess.run([str(exe),'--test-threads=1',*sys.argv[2:]],env={**os.environ,'TMPDIR':str(test_tmp),'TEMP':str(test_tmp),'TMP':str(test_tmp)},check=True)
