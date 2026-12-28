#![allow(dead_code, unused_imports)]
extern crate self as winit;
extern crate self as horizon_client_input;
extern crate self as horizon_client;
extern crate self as log;
#[macro_export] macro_rules! warn { ($($t:tt)*) => { eprintln!($($t)*) }; }
pub mod event { #[derive(Clone, Copy, PartialEq, Eq,Debug)] pub enum TouchPhase { Started, Moved, Ended, Cancelled } pub struct Touch { pub id:u64, pub phase: TouchPhase } }
pub mod touch { mod controls; pub mod icons; pub use controls::*; }
pub mod logging { pub fn player_dir()->std::path::PathBuf { std::env::var_os("HPE_TEST_DIR").unwrap().into() } }
pub mod keybinds { pub fn key_code(_: &str)->Option<crate::KeyCode>{Some(crate::KeyCode::R)} }
pub mod lang {pub fn get(s:&str)->&str{s}}
pub mod friends { use std::cell::Cell; thread_local!{pub static OPENS: Cell<u32> = const { Cell::new(0) };} pub fn show_party(){OPENS.with(|x|x.set(x.get()+1));} pub fn count()->u32{OPENS.with(|x| x.get())} }
pub mod voxel {pub fn benchmark_running()->bool{false} pub fn store_live_sensitivity(_:f64){} pub fn shows_touch_hud()->bool{true}}
mod pe_keys; mod pe_touch;
#[derive(Clone,Copy,Hash,Debug,Eq,PartialEq)] pub enum KeyCode{R,ShiftLeft}
#[derive(Default)] struct PadState;
#[derive(Default)] struct Pad { touch:touch::TouchControls, pe_keys:pe_keys::Keys<KeyCode>, touch_state:PadState, touch_loaded:bool }
struct Atlas; #[derive(Default)] struct Gui{atlas:HudAtlas} #[derive(Default)] struct HudAtlas;
struct HudBatch {width:f32,height:f32,scale:f32, fills:Vec<(f32,f32,f32,f32,u32)>, labels:Vec<(String,u32)>}
impl HudBatch {fn new()->Self{Self{width:700.,height:360.,scale:1.,fills:vec![],labels:vec![]}} fn fill(&mut self,_:&HudAtlas,x:f32,y:f32,w:f32,h:f32,c:u32){self.fills.push((x,y,w,h,c))} fn text_width(_:&HudAtlas,t:&str)->f32{t.len() as f32 * 4.} fn text(&mut self,_:&HudAtlas,t:&str,_:f32,_:f32,c:u32,_:bool){self.labels.push((t.into(),c))}}
mod seam {
use crate::*; use std::collections::HashSet; use std::time::Instant; use event::{Touch,TouchPhase}; use touch::{Area,Control,EditorButton,Layout,TouchButton,TouchSettings,OPACITIES,SIZES,icons};
#[derive(Default)] struct TestVisuals { free: Option<()> }
impl TestVisuals { fn free_position(&self)->Option<()> {self.free} }
struct Game { pad:Pad, physical_keys:HashSet<KeyCode>,keys:HashSet<KeyCode>, focused:bool,last_input:Instant, gui:Gui, visuals:TestVisuals, inventory:bool }
impl Game {
 fn new()->Self{Self{pad:Default::default(),physical_keys:Default::default(),keys:Default::default(),focused:true,last_input:Instant::now(),gui:Default::default(),visuals:Default::default(),inventory:false}}
 fn moving_in_inventory(&self)->bool{self.inventory} fn touch_playing(&self)->bool{true} fn screen_over_playing(&self)->bool{false} fn draw_mobile_input(&self)->bool{true}
 fn touch_safe(&self,w:f32,h:f32,_:f32)->Area{Area{x:44.,y:0.,w:w-88.,h:h-5.}} 
 fn layout(&self)->Layout{self.touch_controls_layout(700.,360.,self.touch_safe(700.,360.,1.))}
 fn pe_release_keys(&mut self,lost:bool){self.pad.pe_keys.clear(lost);} fn pe_keyboard(&mut self,k:KeyCode,down:bool){if down{self.keys.insert(k);}else{self.keys.remove(&k);}} fn look_turn(&mut self,_:f64,_:f64){}
 fn pe_draw_live_editor(&self,_:&mut HudBatch,_:&Layout,_:touch::EditorView){}
 // Only platform/event sourcing, scene state and unrelated widgets are stubbed. Real production methods are injected below.
 fn event(&mut self,phase:TouchPhase,at:(f32,f32))->Vec<()> {let touch=Touch{id:7,phase};let layout=self.layout();
 if self.pad.pe_keys.editor {__EDITOR_DISPATCH__ return Vec::new();}
 if touch.phase==TouchPhase::Started {__PENCIL__ __FRIEND_DISPATCH__ if self.pe_key_start(touch.id,layout.safe,at){return Vec::new();}}
 self.pad.touch.touch(&layout,touch.id,phase,at,Instant::now());Vec::new()}
 __METHODS__
 fn tap(&mut self,at:(f32,f32)){self.event(TouchPhase::Started,at);self.event(TouchPhase::Ended,at);}
 fn panel_tap(&mut self,action:PeEditAction){let l=self.layout();let s=self.pe_inspector_selection(&l,self.pad.touch.editor().unwrap());let a=self.pe_editor_panel(&l,s.as_ref()).into_iter().find(|(k,_)|*k==action).unwrap().1;self.tap(a.centre());}
}
fn fit(_:&HudAtlas,s:&str,_:f32)->String{s.into()}
__ITEMS__
#[test]
fn pencil_native_and_custom_round_trip_and_paint(){
 use PeEditAction::*; use std::fs; use touch::Control::Button;
 super::pe_touch::configure("Horizon 100");
 let p=super::logging::player_dir();fs::create_dir_all(&p).unwrap();
 let native=p.join(super::pe_touch::layout_file());let custom=p.join(super::pe_touch::keys_file());
 fs::write(&native,"jump=0.25,0.65,2.50,0.20,0\nsneak=0.61,0.9,1.35,0.63,0\n").unwrap();
 fs::write(&custom,"my-id\tr\tTest\t0.72\t0.62\t2.5\t0.2\t0\r\n# untouched\n").unwrap();
 let mut g=Game::new();g.touch_load();let l=g.layout();let edit=l.item(Button(TouchButton::Edit)).area.centre();
 g.tap(edit);assert!(g.pad.pe_keys.editor&&g.pad.touch.editing());
 let jump=g.layout().item(Button(TouchButton::Jump)).area.centre();g.tap(jump);assert_eq!(g.pad.touch.editor().unwrap().selected,Some(Button(TouchButton::Jump)));
 for _ in 0..27{g.panel_tap(SizeMore);} for _ in 0..4{g.panel_tap(Fade);}
 assert_eq!((g.pad.touch.editor().unwrap().placement.size,g.pad.touch.editor().unwrap().placement.opacity),(5.,0.));
 g.panel_tap(Opaque);g.panel_tap(Undo);assert_eq!(g.pad.touch.editor().unwrap().placement.opacity,0.);
 let l=g.layout();let at=g.pad.pe_keys.buttons[0].area(l.safe).centre();g.tap(at);assert_eq!(g.pad.pe_keys.live_selected,Some(0));
 for _ in 0..27 {g.panel_tap(SizeMore);} for _ in 0..4 {g.panel_tap(Fade);}
 let b=&g.pad.pe_keys.buttons[0];assert_eq!((b.size,b.opacity,b.hidden),(5.,0.,false));
 let mut preview=HudBatch::new();g.draw_touch_controls(&mut preview);let j=g.layout().item(Button(TouchButton::Jump)).area;
 assert!(preview.fills.iter().any(|&(x,y,w,h,c)|(x,y,w,h)==(j.x,j.y,j.w,j.h)&&c>>24>0&&c>>24<96));assert!(preview.labels.iter().any(|(s,c)|s=="Test"&&*c>>24>0&&*c>>24<100));
 g.panel_tap(Done);assert!(!g.pad.pe_keys.editor&&!g.pad.touch.editing());
 let mut q=Game::new();q.touch_load();let l=q.layout();
 let a=q.pad.touch.settings.placement(Button(TouchButton::Jump));assert_eq!((a.size,a.opacity,a.hidden),(5.,0.,false));
 let other=q.pad.touch.settings.placement(Button(TouchButton::Sneak));assert_eq!((other.size,other.opacity),(1.35,0.63));
 let b=&q.pad.pe_keys.buttons[0];assert_eq!((b.size,b.opacity,b.hidden),(5.,0.,false));
 assert!(fs::read_to_string(&custom).unwrap().ends_with("\r\n# untouched\n"));
 let j=l.item(Button(TouchButton::Jump)).area;let key=b.area(l.safe);
 q.event(TouchPhase::Started,j.centre());assert!(q.pad.touch.pressed(TouchButton::Jump));
 let mut play=HudBatch::new();q.draw_touch_controls(&mut play);
 assert!(!play.fills.iter().any(|&(x,y,w,h,_)|[(j.x,j.y,j.w,j.h),(key.x,key.y,key.w,key.h)].contains(&(x,y,w,h))));assert!(!play.labels.iter().any(|(s,_)|s=="Test"));
 q.event(TouchPhase::Ended,j.centre());assert!(!q.pad.touch.pressed(TouchButton::Jump));
 q.event(TouchPhase::Started,key.centre());assert!(q.pad.pe_keys.held(KeyCode::R)&&q.keys.contains(&KeyCode::R));
 q.pe_release_keys(true);q.tap(edit);q.tap(j.centre());assert_eq!(q.pad.touch.editor().unwrap().selected,Some(Button(TouchButton::Jump)));q.panel_tap(Opaque);q.panel_tap(SizeLess);q.panel_tap(Done);
 let mut q=Game::new();q.touch_load();let a=q.pad.touch.settings.placement(Button(TouchButton::Jump));assert_eq!((a.size,a.opacity),(4.9,0.1));
}
// The previous test uses the same on-disk fixture. Truncate only the sandbox fixture.
#[test]
fn pencil_friends_move_size_hide_reload_and_invite(){
 use PeEditAction::*; use std::fs; use std::time::Instant;
 super::pe_touch::configure("Horizon 100");
 let p=super::logging::player_dir();fs::create_dir_all(&p).unwrap();
 let native=p.join(super::pe_touch::layout_file());let custom=p.join(super::pe_touch::keys_file());
 fs::write(&native,"jump=0.11,0.82,1.3,0.7,0\n").unwrap();
 fs::write(&custom,"my-id\tr\tTest\t0.84\t0.2\t1\t1\t0\n").unwrap();
 let mut g=Game::new();g.touch_load();
 let l=g.layout();let a=l.item(Control::Friends).area;
 assert_eq!(l.item(Control::Friends).opacity,0.9);assert!(!l.item(Control::Friends).hidden);
 // Compare the unmodified B89 auto-search on the very same filtered layout.
 let overlap=|a:Area,b:Area|a.x<b.x+b.w+2.&&b.x<a.x+a.w+2.&&a.y<b.y+b.h+2.&&b.y<a.y+a.h+2.;
 let old=super::seam::legacy_anchor(l.safe, |a| overlap(a,Area{x:l.safe.x+4.,y:l.safe.y+4.,w:28.,h:20.})||
     l.items.iter().any(|i|i.control!=Control::Friends&&!i.hidden&&overlap(a,i.area))||
     g.pad.pe_keys.buttons.iter().any(|b|!b.hidden&&overlap(a,b.area(l.safe))));
 assert_eq!(Some(a),old);
 let start=super::friends::count();g.tap(a.centre());assert_eq!(super::friends::count(),start+1);
 let edit=l.item(Control::Button(TouchButton::Edit)).area.centre();
 g.tap(edit);assert!(g.pad.pe_keys.editor);
 let before=g.layout().item(Control::Friends).area.centre();g.event(TouchPhase::Started,before);
 assert_eq!(g.pad.touch.editor().unwrap().selected,Some(Control::Friends));
 let dest=(275.,230.);g.event(TouchPhase::Moved,dest);g.event(TouchPhase::Ended,dest);
 let chosen=g.layout().item(Control::Friends).area.centre();assert!((chosen.0-dest.0).abs()<0.001 && (chosen.1-dest.1).abs()<0.001);
 assert_eq!(super::friends::count(),start+1);
 let i=g.pe_inspector_selection(&g.layout(),g.pad.touch.editor().unwrap()).unwrap();
 assert_eq!(i.name,"horizon.touch.friends");assert!(i.resizable&&i.hideable);
 for _ in 0..42 {g.panel_tap(SizeMore);} for _ in 0..12{g.panel_tap(Fade);}
 let f=g.pad.touch.editor().unwrap().placement;assert_eq!((f.size,f.opacity,f.hidden),(5.,0.,false));
 assert!(f.centre.is_some());
 let face=g.layout().item(Control::Friends).area;assert_eq!(face.w,120.);
 let mut preview=HudBatch::new();g.draw_touch_controls(&mut preview);
 assert!(preview.fills.iter().any(|&(x,y,w,h,c)|(x,y,w,h)==(face.x,face.y,face.w,face.h)&&c>>24>0&&c>>24<80));
 g.panel_tap(Hide);assert!(g.pad.touch.editor().unwrap().placement.hidden);
 g.panel_tap(Undo);assert_eq!(g.pad.touch.editor().unwrap().placement,f);
 g.panel_tap(Done);
 let mut q=Game::new();q.touch_load();let l=q.layout();let a=l.item(Control::Friends).area;
 let saved=q.pad.touch.settings.placement(Control::Friends);
 assert_eq!((saved.size,saved.opacity,saved.hidden),(5.,0.,false));
 assert_eq!(q.pad.touch.settings.placement(Control::Button(TouchButton::Jump)).size,1.3);
 assert!(fs::read_to_string(&native).unwrap().contains(",5.00,0.00,0"));
 let mut play=HudBatch::new();q.draw_touch_controls(&mut play);
 assert!(!play.fills.iter().any(|&(x,y,w,h,_)|(x,y,w,h)==(a.x,a.y,a.w,a.h)));
 assert!(q.pe_friend_tile(&l).unwrap().contains(a.centre()));
 q.tap(a.centre());assert_eq!(super::friends::count(),start+2);
 q.tap(edit);q.tap(a.centre());assert_eq!(q.pad.touch.editor().unwrap().selected,Some(Control::Friends));
 q.panel_tap(Hide);q.panel_tap(Done);
 let mut q=Game::new();q.touch_load();let l=q.layout();assert!(l.item(Control::Friends).hidden);
 assert_eq!(q.pe_friend_tile(&l),None);
 q.tap(a.centre());assert_eq!(super::friends::count(),start+2);q.pad.touch.release_all();
 q.tap(edit);q.tap(a.centre());assert_eq!(q.pad.touch.editor().unwrap().selected,Some(Control::Friends));
 q.panel_tap(ResetSelected);q.panel_tap(Confirm);
 assert_eq!(q.pad.touch.editor().unwrap().placement,Control::Friends.default_placement());
 q.panel_tap(Done);
 let mut q=Game::new();q.touch_load();let l=q.layout();assert_eq!(q.pad.touch.settings.placement(Control::Friends),Control::Friends.default_placement());assert!(!l.item(Control::Friends).hidden);
 assert!(!fs::read_to_string(&native).unwrap().contains("friends="));
 q.tap(l.item(Control::Friends).area.centre());assert_eq!(super::friends::count(),start+3);
}
#[test]
fn friend_geometry_very_small_and_full_area_preserves_saved_percent(){
 for safe in [Area{x:44.,y:7.,w:125.,h:100.},Area{x:20.,y:3.,w:90.,h:70.}] {
 for center in ["0,1","1,0","0.5,0.5"] {
 let s=TouchSettings::parse(&format!("friends={center},6,-1,0\n"));
 let l=Layout::new(safe.w+88.,safe.h+10.,safe,&s);let a=l.item(Control::Friends).area;
 assert!(a.x>=safe.x&&a.y>=safe.y&&a.x+a.w<=safe.x+safe.w+0.001&&a.y+a.h<=safe.y+safe.h+0.001);
 assert_eq!((s.placement(Control::Friends).size,l.item(Control::Friends).opacity),(5.,0.));
 }
 let mut l=Layout::new(safe.w+88.,safe.h+10.,safe,&TouchSettings::default());
 l.place_friends(Control::Friends.default_placement(),true, |_| true);
 assert!(!l.item(Control::Friends).hidden);assert!(l.item(Control::Friends).area.w>0.);
 }
}
#[test]
fn c28_freecam_and_inventory_hide_friends_and_restore_original_geometry(){
 let mut g=Game::new(); let normal=g.layout();let friend=normal.item(Control::Friends).area;assert!(!normal.item(Control::Friends).hidden);
 g.visuals.free=Some(());let free=g.layout();
 for item in &free.items { if !item.hidden {assert!(matches!(item.control,Control::Button(TouchButton::Chat|TouchButton::Pause|TouchButton::Edit)));} }
 assert!(free.item(Control::Friends).hidden);assert!(g.pe_friend_tile(&free).is_none());
 let a=free.item(Control::Friends).area;assert_eq!((a.x,a.y,a.w,a.h),(friend.x,friend.y,friend.w,friend.h));
 g.visuals.free=None;g.inventory=true;let inventory=g.layout();
 for item in &inventory.items { if !item.hidden{assert!(matches!(item.control,Control::Stick|Control::Button(TouchButton::Jump|TouchButton::Sneak)));} }
 assert!(inventory.item(Control::Friends).hidden);g.inventory=false;let normal=g.layout();let a=normal.item(Control::Friends).area;
 assert!(!normal.item(Control::Friends).hidden);assert_eq!((a.x,a.y,a.w,a.h),(friend.x,friend.y,friend.w,friend.h));
}
#[test]
fn transparent_painting_and_safe_fit(){
 assert_eq!(pe_hud_alpha(false,0.,false),None);assert_eq!(pe_hud_alpha(false,0.,true),Some(0.25));assert_eq!(pe_hud_alpha(true,0.,false),None);
 for safe in [Area{x:44.,y:7.,w:240.,h:148.},Area{x:20.,y:3.,w:90.,h:70.}] {
 for center in ["0,1","1,0","0.5,0.5"] {
 let s=TouchSettings::parse(&format!("jump={center},6,-1,0\nstick={center},5,0,0\n"));
 let l=Layout::new(safe.w+88.,safe.h+10.,safe,&s); for c in [Control::Stick,Control::Button(TouchButton::Jump)] {let a=l.item(c).area;assert!(a.x>=safe.x&&a.y>=safe.y&&a.x+a.w<=safe.x+safe.w+0.001&&a.y+a.h<=safe.y+safe.h+0.001);assert_eq!(a.w,a.h);}
 assert!(l.stick_radius*4.4<=safe.w.min(safe.h)+0.01);
 assert_eq!(s.placement(Control::Button(TouchButton::Jump)).size,5.);
 }}
}
}
