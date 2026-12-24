//! Feature-gated actual stock inventory renderer proof. Old Game's real input
//! method opens/closes its inventory, native renderer callbacks dispatch SDK
//! only with genuine old ScreenView/HudBatch; offscreen actual GPU screenshot.
use super::{Game,Screen,event_loop::EventLoopCtl};
use horizon_client::{hud::{HudBatch,rgba},text::Text,mod_api::NativeScreenView,gfx::ScreenshotRequest};
use hpe_recipe_projection_lab::screen_wire::{self,api};
use api::{DrawContext,ScreenView};use api::GuiClipRefusal;
use std::{path::PathBuf,sync::{OnceLock,atomic::{AtomicBool,Ordering}},time::{Duration,Instant}};
static STARTED:AtomicBool=AtomicBool::new(false);static POST_OK:AtomicBool=AtomicBool::new(false);static CLOSING:AtomicBool=AtomicBool::new(false);static CLOSED:AtomicBool=AtomicBool::new(false);static FAILED:AtomicBool=AtomicBool::new(false);
static CAPTURE_ISSUED:OnceLock<Instant>=OnceLock::new();
static CLOSE_ISSUED:OnceLock<Instant>=OnceLock::new();
fn env_enabled()->bool{std::env::var_os("HPE_ACTUAL_SCREEN_PROBE").as_deref()==Some(std::ffi::OsStr::new("1"))}
fn convert<'a>(s:&NativeScreenView<'a>)->Option<ScreenView<'a>>{
 if s.id!="inventory"||s.title.is_some()||s.menu.is_some(){return None;}
 Some(api::__private::built::ScreenView{id:s.id,menu:s.menu,title:None,rect:s.rect,slots:s.slots,mouse:s.mouse,partial_tick:s.partial_tick}.into())
}
struct RealHud<'a,'b,'c>{game:&'a Game<'b>,batch:&'c mut HudBatch,clips:Vec<[f32;4]>}
impl RealHud<'_,'_,'_>{
 fn clip_new(&mut self,start:usize){if let Some([a,b,c,d])=self.clips.last().copied(){self.batch.clip_since(start,a,b,c,d);}}
}
impl DrawContext for RealHud<'_,'_,'_>{
 fn size(&self)->[f32;2]{[self.batch.width,self.batch.height]}
 fn fill(&mut self,rect:[f32;4],argb:u32){if !rect.iter().all(|n|n.is_finite())||rect[2]<=0.0||rect[3]<=0.0{return;}let start=self.batch.vertices.len();self.game.native_fill(self.batch,rect,argb);self.clip_new(start);}
 fn text(&mut self,text:&str,at:[f32;2],argb:u32,shadow:bool){if !at.iter().all(|n|n.is_finite()){return;}let [a,r,g,b]=argb.to_be_bytes();if a==0{return;}let start=self.batch.vertices.len();self.batch.text_styled(&self.game.gui.atlas,&Text::literal(text),at[0],at[1],rgba(r,g,b,a),shadow);self.clip_new(start);}
 fn push_clip(&mut self,r:[f32;4])->Result<(),GuiClipRefusal>{
  if !r.iter().all(|n|n.is_finite()){return Err(GuiClipRefusal::NotFinite);}if self.clips.len()==64{return Err(GuiClipRefusal::TooDeep);}
  let [x,y,w,h]=r;let mut c=[x,y,x+w.max(0.0),y+h.max(0.0)];if !c.iter().all(|n|n.is_finite()){return Err(GuiClipRefusal::NotFinite);}if let Some(p)=self.clips.last(){c=[c[0].max(p[0]),c[1].max(p[1]),c[2].min(p[2]),c[3].min(p[3])];}
  if c[2]<c[0]{c[2]=c[0];}if c[3]<c[1]{c[3]=c[1];}self.clips.push(c);Ok(())
 }
 fn pop_clip(&mut self)->Result<(),GuiClipRefusal>{self.clips.pop().map(|_|()).ok_or(GuiClipRefusal::NoneOpen)}
}
impl Game<'_>{
 // Used only by the feature-gated native observe_screen guard. The old
 // native mod list stays unchanged; the true old screen observer is shared.
 pub(super) fn hpe_actual_screen_observation_enabled(&self)->bool{
  env_enabled()&&self.options.offscreen&&!self.options.headless&&self.options.execution_role.is_client()&&STARTED.load(Ordering::SeqCst)&&!FAILED.load(Ordering::SeqCst)&&!CLOSED.load(Ordering::SeqCst)
 }
 pub(super) fn hpe_actual_screen_idle(&mut self,ctl:&dyn EventLoopCtl)->bool{
  if !env_enabled()||self.options.headless||!self.options.offscreen||!self.options.execution_role.is_client(){return false;}
  if FAILED.load(Ordering::SeqCst){self.error=Some("actual screen probe failed".into());ctl.exit();return true;}
  if CLOSED.load(Ordering::SeqCst){println!("HPE_REAL_OLD_GAME_SCREEN_PROBE_LIFECYCLE_PASS");if let Err(e)=self.begin_closing_save(true){self.error=Some(e);ctl.exit();}return true;}
  if CLOSING.load(Ordering::SeqCst){
   if CLOSE_ISSUED.get().is_some_and(|t|t.elapsed()>Duration::from_secs(10)){
    eprintln!("HPE_SCREEN_ABORT code=CLOSING_TIMEOUT");FAILED.store(true,Ordering::SeqCst);
   }
   return false;
  }
  if POST_OK.load(Ordering::SeqCst){
   if let Some(path)=std::env::var_os("HPE_PROBE_SCREEN_PNG"){
    if let Ok(meta)=std::fs::metadata(&path){if meta.is_file()&&meta.len()>0{
     println!("HPE_SCREEN_CLOSE_REQUESTED bytes={}",meta.len());
     CLOSING.store(true,Ordering::SeqCst);let _=CLOSE_ISSUED.set(Instant::now());
     if let Err(e)=self.key_pressed(winit::keyboard::KeyCode::KeyE,winit::keyboard::KeyCode::KeyE){eprintln!("stock inventory close failed {e}");eprintln!("HPE_SCREEN_ABORT code=CLOSE_KEY_ERROR");FAILED.store(true,Ordering::SeqCst);}
     else if self.screen!=Screen::Playing{eprintln!("HPE_SCREEN_ABORT code=CLOSE_KEY_NO_TRANSITION");FAILED.store(true,Ordering::SeqCst);}
     else{println!("HPE_SCREEN_CLOSE_KEY_RETURN playing=true");}
     return false;
    }}
   }
   if CAPTURE_ISSUED.get().is_some_and(|t|t.elapsed()>Duration::from_secs(30)){
    eprintln!("HPE_SCREEN_ABORT code=CAPTURE_TIMEOUT");FAILED.store(true,Ordering::SeqCst);
   }
   return false;
  }
  if STARTED.load(Ordering::SeqCst)&&CAPTURE_ISSUED.get().is_some_and(|t|t.elapsed()>Duration::from_secs(30)){
   eprintln!("HPE_SCREEN_ABORT code=RENDER_POST_TIMEOUT");FAILED.store(true,Ordering::SeqCst);return false;
  }
  if STARTED.load(Ordering::SeqCst)||self.player.is_none()||self.title.is_some()||self.remote_loading()||self.screen!=Screen::Playing||self.renderer.is_none(){return false;}
  STARTED.store(true,Ordering::SeqCst);
  let result=(||->Result<(),String>{
   let fixture=PathBuf::from(std::env::var_os("HPE_PROBE_SCREEN_HMOD").ok_or("screen fixture missing")?);let std=PathBuf::from(std::env::var_os("HPE_PROBE_STD").ok_or("SDK std missing")?);let registry=std::env::var_os("HPE_PROBE_JEI_REGISTRY").map(PathBuf::from);
   screen_wire::prepare_real_screen(&self.options.resources,self.items(),&fixture,&std,registry.as_deref())?;
   // This is the actual production key-mapping handler, not assigning a fake Screen.
   self.key_pressed(winit::keyboard::KeyCode::KeyE,winit::keyboard::KeyCode::KeyE).map_err(|e|e.to_string())?;
   if self.screen!=Screen::Inventory{return Err("normal stock inventory key did not open real inventory (run survival)".into());}
   let path=PathBuf::from(std::env::var_os("HPE_PROBE_SCREEN_PNG").ok_or("screen capture path missing")?);self.renderer.as_mut().ok_or("real renderer missing")?.screenshot=Some(ScreenshotRequest{path,size:None,scaled:false});
   let _=CAPTURE_ISSUED.set(Instant::now());println!("HPE_SCREEN_CAPTURE_REQUESTED");
   println!("Actual old game stock inventory opened via normal E input; real renderer screenshot requested");Ok(())
  })();if let Err(e)=result{eprintln!("Actual screen initialization refused: {e}");eprintln!("HPE_SCREEN_ABORT code=INITIALIZATION");FAILED.store(true,Ordering::SeqCst);}false
 }
 pub(super) fn hpe_actual_screen_post(&self,batch:&mut HudBatch,s:&NativeScreenView<'_>){
  if !env_enabled()||!STARTED.load(Ordering::SeqCst)||FAILED.load(Ordering::SeqCst)||CLOSING.load(Ordering::SeqCst){return;}
  let Some(screen)=convert(s) else{return;};let start=batch.vertices.len();let mut draw=RealHud{game:self,batch,clips:vec![]};let outcome=screen_wire::real_screen_post(&mut draw,&screen);let added=draw.batch.vertices.len().saturating_sub(start);
  match outcome{Ok(())=>{if added==0||!draw.clips.is_empty(){eprintln!("actual SDK screen draw invalid added={added} clips={}",draw.clips.len());eprintln!("HPE_SCREEN_ABORT code=DRAW_INVALID");FAILED.store(true,Ordering::SeqCst);return;}println!("Actual native HUD batch gained {added} vertices from guest, clip closed");if !POST_OK.swap(true,Ordering::SeqCst){println!("HPE_SCREEN_POST_OK vertices={added}");}},Err(e)=>{eprintln!("ACTUAL_SCREEN_POST_LIMIT: {e}");eprintln!("HPE_SCREEN_ABORT code=POST_REFUSED");FAILED.store(true,Ordering::SeqCst);}}
 }
 pub(super) fn hpe_actual_screen_closing(&self,s:&NativeScreenView<'_>){
  if !env_enabled()||!CLOSING.load(Ordering::SeqCst)||CLOSED.load(Ordering::SeqCst){return;}let Some(screen)=convert(s)else{eprintln!("HPE_SCREEN_ABORT code=CLOSING_VIEW_UNSUPPORTED");FAILED.store(true,Ordering::SeqCst);return;};
  println!("HPE_SCREEN_CLOSING_OBSERVED");match screen_wire::real_screen_closing(&screen){Ok(())=>{println!("HPE_SCREEN_CLOSING_DISPATCHED");CLOSED.store(true,Ordering::SeqCst);},Err(e)=>{eprintln!("Actual closing refused: {e}");eprintln!("HPE_SCREEN_ABORT code=CLOSING_REFUSED");FAILED.store(true,Ordering::SeqCst);}}
 }
}
