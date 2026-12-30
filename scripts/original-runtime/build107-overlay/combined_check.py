#!/usr/bin/env python3
"""Small, offline UI contract tests. Run with the path to the post-patch B106 tree.
Only the supplied Rust sources are read. GPU, engine, special panels and native APIs are test doubles.
No private source is embedded in this harness. rustc 1.88+ (edition 2024) recommended."""
from pathlib import Path
import re,sys,subprocess,tempfile,os
root=Path(sys.argv[1]).resolve()
v=root/'engine/crates/horizon-client/src/game/visuals'
ui=(v/'ui.rs').read_text()
m=(v/'mod.rs').read_text()
cfg=(v/'config.rs').read_text()
pan=(v/'panels.rs').read_text()
canvas=(root/'engine/crates/horizon-client-render/src/gfx/visuals.rs').read_text()
def section(s,a,b):
    start=s.index(a)
    return s[start:s.index(b,start+len(a))]
def strip(s,a,b,extra=''):
    return s.replace(section(s,a,b),extra,1)
def path(name):return '"'+str(v/name)+'"'
config=section(cfg,'use std::collections','#[derive(Serialize, Deserialize)]\npub struct Store')
config=re.sub(r'#\[serde\([^\n]*\)\]','',config)
config=re.sub(r',\s*(Serialize|Deserialize)','',config)
common=section(ui,'pub(super) type Rect','    pub(super) fn draw(')
common=common.replace('#[derive(Clone, Copy, PartialEq)]','#[derive(Debug,Clone,Copy,PartialEq)]')
common=strip(common,'            Slide(Some(Fx::Tnt)','            Slide(Some(Fx::View), 0..=2)')
common=strip(common,'            Slide(Some(Fx::Fov)','            _ => format!("{:.0}%", 100. * val),')
common=common.replace('super::super::visual_text::anchor','anchor')
menu=section(ui,'    fn rail_position','    fn accept_config')+section(ui,'    fn profiles','    pub(super) fn cancel_native')
act=section(ui,'    fn act(&mut self,','    fn drag(&mut self,')
act=strip(act,'        match a {','        self.notice.clear();')
act=strip(act,'            PauseVisuals =>','            Open =>')
act=strip(act,'            PlaceAction(f, i)','            Reset(f)')
act=strip(act,'            MarkerPart(', '            Flag(f, n)') if '            MarkerPart(' in act else act
act=strip(act,'            Toggle(f) =>','            Bind(f) =>','            Toggle(f)=>{let on=!self.get(f).on;self.cfg_mut().set(f).on=on;}\n')
act=strip(act,'            Accept =>','            Setting(i) =>','            Accept=>{self.query=self.typing.take().unwrap();self.page=0;}\n')
drag=section(ui,'    fn drag(&mut self,','    fn stick(')
drag=strip(drag,'            ColumnRow(', '            Resize =>')
drag=strip(drag,'            ScriptSlider(', '            Slide(f, i)')
drag=strip(drag,'            Stick =>','            _ => {}')
touch=section(ui,"impl Game<'_> {\n    pub(in super::super) fn visuals_touch","\n#[cfg(test)]\nmod tests")
details=section(pan,'use super::*;', '    pub(in super::super) fn site_index')
details=strip(details,'            let style = blast::Style','            w - d - 12.')
details=strip(details,'            self.marker_settings', '            return;')
details=strip(details,'            self.assist_options','        if f == Fx::Swords','            return;\n        }\n')
details=strip(details,'            self.location_controls','            return;')
# retain integrated flight controls in the actual panel body
details=details.replace('!blast::Mode::from_index(s.style).custom()','matches!(s.style,0|2)')
details=details+section(pan,'    fn sword_controls(', '\n    }\n}')+'\n    }\n}'
mat=section(canvas,'    pub fn visual_material','    /// Count of already emitted')
prefix=r"""
#![allow(unused)]
mod visuals {
use std::{cell::RefCell,collections::HashMap,time::Instant};
mod config { @@CONFIG@@
pub fn exchange_label()->&'static str {"JSON"}
}
use config::*;
mod flight { use super::*; pub fn range(_:Settings)->f32{96.} }
mod scene {use super::*; pub fn flight_sample(_: &mut Canvas,_:Rect,_:Settings,_:bool,_:f32,_:bool){} }
@@EASE@@
#[path=@@SWING@@]mod swing_motion;
#[derive(Default)]struct Victim {name:String,hp:Option<f32>,max:f32,absorption:f32}
#[derive(Default)]struct Motion{stick:[f32;2],lift:f32,free:Option<()>,swing:Option<f32>}
#[derive(Default)]struct Aux{look:[f32;2],selected_widget:Option<(u32,u8)>,aimed:Option<()>}
impl Aux {
fn turn(&mut self,dx:f32,dy:f32){self.look=[dx,dy]} fn face(&mut self,_:Fx){}
fn pending(&self,_:Instant)->bool{false}
}
#[derive(Default)]struct Store{active:usize,profiles:Vec<Profile>}
use ui::{Action,Mode,Drag,Rect};
#[derive(Default)]struct State {
store:Store,category:usize,query:String,page:usize,detail:Option<Fx>,picker:Option<ui::palette::Picker>,
cards:RefCell<ui::liquid::CardCache>,safe:[f32;2],size:[f32;2],factor:f32,
mode:Mode,flipped:Option<(Action,f32)>,navigation:Option<(Action,f32)>,rail_from:(f32,f32),
segment:Option<(Fx,usize,f32)>,help:Option<(Fx,f32)>,typing:Option<String>,cyrillic:bool,
edit_text:Option<Fx>,native_text:Option<(u64,u32,u32)>,docs:Option<(u64,i32)>,pausing:Option<Instant>,
zones:RefCell<Vec<(Rect,Action)>>,drags:HashMap<u64,Drag>,now:f32,changed:f32,walk_ready:bool,camera_ready:bool,
swing_position:bool,notice:String,confirm_delete:Option<usize>,replace_profile:Option<Profile>,
confirm_pause:Aux,preview:Aux,deck:Aux,scripts:Aux,work:Aux,
just_closed:bool,main_left:bool,hud_lens:bool,motion:Motion,location:Place,selected_hud:Option<(Fx,bool)>,pin:bool,
}
impl State {
fn cfg(&self)->&Profile{&self.store.profiles[0]} fn cfg_mut(&mut self)->&mut Profile{&mut self.store.profiles[0]}
fn get(&self,f:Fx)->Settings{self.cfg().get(f)}
fn on(&self,f:Fx)->bool{self.get(f).on}
fn accessible(&self)->bool{true} fn save(&mut self){}
fn pinned(&self)->bool{self.pin}
fn column_home(&self)->bool{false} fn column_release(&mut self){}
@@TR@@
@@HAND@@
}
#[derive(Default,PartialEq)]enum Screen{#[default]Playing}
#[derive(PartialEq,Clone,Copy)]enum TouchPhase{Started,Moved,Ended}
#[derive(Default)]struct Surface{hide_gui:bool,touch:Aux}
impl Aux{fn editing(&self)->bool{false}fn release_all(&mut self){}fn visual_cue(&mut self,_:usize,_:f32){}}
struct Game<'a>{visuals:State,player:Option<&'a ()>,pad:Surface,screen:Screen,ui:Surface,audio:Aux}
impl Game<'_>{
fn private_photo_allowed(&self)->bool{true}fn visuals_walk(&self)->bool{false}fn visual_container(&self)->bool{false}
fn screen_over_playing(&self)->bool{false}fn pack_prompt_open(&self)->bool{false}fn reduced_debug_info(&self)->bool{false}
fn work_selection_target(&self)->Option<()>{None} fn transfer(&mut self,_:bool){}fn pe_release_keys(&mut self,_:bool){}
fn work_permitted(&self)->bool{false}
}
type Color=[u8;4];
#[derive(Default)]struct Canvas {
open:bool,opening:f32,glint_phase:f32,liquid:bool,opacity:f32,matte:bool,glass_grade:Option<(Color,f32,f32)>,hud_frost:bool,hud_lens:bool,
lenses:usize,avatars:usize,record:bool,out:Vec<String>,
}
impl Canvas{
@@MAT@@
fn rect(&mut self,r:Rect,c:Color,_:Rect,s:Rect) {
 if (2.5..3.5).contains(&s[3]) {self.lenses+=1;}
 if self.record && r[2]>0. && r[3]>0. {
   let mut c=c;c[3]=(c[3] as f32*self.opacity.clamp(0.,1.))as u8;
   self.out.push(format!("R {:?} {:?} {:?}",r,c,s));
 }
}
fn text(&mut self,x:f32,y:f32,s:&str,px:f32,col:Color,w:f32) {
 if self.record {self.out.push(format!("T {:?} {:?} {}",[x,y,px,w],col,s));}
}
fn width(s:&str,px:f32)->f32{s.chars().map(|ch|if ch.is_ascii(){0.54}else{0.59}).sum::<f32>()*px}
fn glow(&mut self,_:f32,_:f32,_:f32,_:Color){}
fn mark(&mut self,x:f32,y:f32,d:f32){let k=d*0.64;self.rect([x-k,y-k,2.*k,2.*k],[255;4],[0.,0.,1.,1.],[d,0.,0.,4.+self.glint_phase*0.49]);}
fn line(&mut self,a:[f32;2],b:[f32;2],d:f32,col:Color){
 if self.record {self.out.push(format!("L {:?} {:?} {}",[a[0],a[1],b[0],b[1]],col,d));}
}
fn nav_glyph(&mut self,x:f32,y:f32,d:f32,i:usize,state:f32,col:Color){
 self.rect([x-d*0.5,y-d*0.5,d,d],col,[0.,0.,1.,1.],[i as f32,state,0.,10.]);
}
fn hidden_edge(&mut self,_:Rect,_:f32){}fn exclude_background(&mut self){}
fn hud_checkpoint(&self)->usize{self.out.len()}
fn stretch_hud_since(&mut self,st:usize,from:Rect,to:Rect) {
 if self.record {self.out.insert(st,format!("G {:?} {:?} {}",from,[0,0,0,0],to[2]/from[2]));self.out.push("E".into());}
}
fn spectrum(&mut self,_:Rect,_:f32,_:bool){}fn sky_card(&mut self,_:Rect,_:usize,_:f32){}
}
mod ui {
use super::*;
pub(super) mod liquid {include!("PLACE");}
#[path=@@PALETTE@@]pub(super) mod palette;
#[path=@@BAR@@]mod editor_bar;
mod panels { @@PANELS@@ }
use palette::Picker;
mod scripts{#[derive(Debug,Clone,Copy,PartialEq)]pub enum Command{Push(u8)}}
mod markers{pub fn ore_caption(_:usize,_:bool)->&'static str{"Ore"}}
fn anchor(_:u64,_:Rect,_:[f32;2],_:bool){}
fn background(_:Settings)->Color{[30;4]}
@@COMMON@@
@@MENU@@
@@ACT@@
@@DRAG@@
@@TOOLS@@
fn opener(&self,c:&mut Canvas){let [w,h]=self.size; let cfg=self.cfg();@@ORB@@}

fn columns(&self,_:&mut Canvas,_:Rect){}
fn mannequin(&self,_:&Game<'_>,c:&mut Canvas,r:Rect){c.avatars+=1;if c.record {c.out.push(format!("A {:?} [0,0,0,0] skin",r));}}
fn draw_scripts(&self,_:&mut Canvas,_:Rect){}
fn badge_icon(&self,_:&mut Canvas,_:f32,_:f32,_:f32,_:Settings){}
fn sight(&self,_:&mut Canvas,_:f32,_:f32,_:bool){}
fn sword_slot(&self)->&'static str{"*"}
fn sword_model(&self,_:&str)->u8{0}
fn sword_label(&self)->String{String::new()}
}
impl Default for Mode{fn default()->Self {Mode::Menu}}
@@TOUCH@@
"""
prefix=prefix.replace('pub(super) mod liquid {include!("PLACE");}', '#[path='+path('liquid.rs')+'] pub(super) mod liquid;')
for key,val in dict(CONFIG=config,EASE=section(m,'fn ease(', 'fn delta('),SWING=path('swing_motion.rs'),
    TR=section(m,'    fn tr(&self,','    pub(super) fn detached('), HAND=section(m,'    pub(super) fn hand(','    pub(super) fn blast('),
    TOOLS=section(ui,'    fn editor_toolbar(', '    fn hud('), BAR=path('editor_bar.rs'), ORB=section(ui,'        let [x, y] = self.cfg().orb;', '        if self.on(Fx::Free) && self.motion.free.is_some()'),MAT=mat, PALETTE=path('palette.rs'), PANELS=details, COMMON=common,MENU=menu,ACT=act,DRAG=drag,TOUCH=touch).items():
    prefix=prefix.replace('@@'+key+'@@',val)
checks=r"""
fn game()->Game<'static> {
 let mut v=State::default();v.store.profiles.push(Profile::default());v.size=[865.,396.];v.factor=1.;
 v.camera_ready=true;v.walk_ready=true;v.now=3.;
 Game{visuals:v,player:Some(&()),screen:Screen::Playing,pad:Surface::default(),ui:Surface::default(),audio:Aux::default()}
}
fn render(g:&Game<'_>,record:bool)->Canvas {
 let s=&g.visuals;
 s.zones.borrow_mut().clear();
 let mut c=Canvas{record,opening:1.,opacity:1.,..Default::default()};
 let p=s.cfg();c.visual_material(p.classic,p.theme,p.glass_density,p.dark);
 s.menu(Some(g),&mut c);
 assert_eq!(c.lenses,if p.classic{0}else if p.legacy_glass || s.preview_rect().is_none(){1}else if s.detail.is_some(){3}else{2});
 assert_eq!(c.avatars,usize::from(s.preview_rect().is_some()));
 c
}
fn validate(g:&Game<'_>){
 let v=&g.visuals;let zones=v.zones.borrow();
 let info=||format!("{:?} {:?} {} {:?} {:?}",v.layout(),v.cfg().legacy_glass,v.category,v.detail,v.swing_position);
 for (i,&([x,y,w,h],a)) in zones.iter().enumerate(){
  assert!(x>=0. && y>=0. && w>0. && h>0. && x+w<=v.size[0]+0.01 && y+h<=v.size[1]+0.01,"outside {} {:?} {:?}",info(),a,[x,y,w,h]);
  for &([l,t,d,e],b) in &zones[i+1..] {
   let dw=(x+w).min(l+d)-x.max(l);let dh=(y+h).min(t+e)-y.max(t);
   assert!(dw<0.02 || dh<0.02,"overlap {} {:?} {:?} {:?} {:?}",info(),a,[x,y,w,h],b,[l,t,d,e]);
  }
 }
}
fn tap(g:&mut Game<'_>,a:Action){
 render(g,false);
 let [x,y,w,h]=g.visuals.zones.borrow().iter().find(|it|it.1==a).unwrap_or_else(||panic!("missing {:?}",a)).0;
 for phase in [TouchPhase::Started,TouchPhase::Ended] {
  assert!(g.visuals_touch(7,phase,x+w*0.5,y+h*0.5));
 }
 g.visuals.now+=0.32;
}
#[test]
fn navigation_and_touch(){
 let mut g=game();
 for a in [Cat(1),Detail(Fx::Swing),Variant(Fx::Swing,7),Flag(Fx::Swing,0),Toggle(Fx::NoBob),SwingTab(true),Toggle(Fx::View),Slide(Some(Fx::View),0)] {tap(&mut g,a);}
 assert!(g.visuals.get(Fx::NoBob).on && g.visuals.get(Fx::View).on);
 assert_eq!(g.visuals.get(Fx::Swing).style,7);
 assert!(g.visuals.get(Fx::Swing).flags[0]);
 for a in [Back,Cat(7),Setting(10),Setting(4),Setting(1),Setting(11)]{tap(&mut g,a);}
 assert!(!g.visuals.cfg().hud_frost);tap(&mut g,Setting(11));assert!(g.visuals.cfg().hud_frost);
 for a in [Cat(0),Page(1),Search,Key('~'),Key('о'),Key('б'),Key('з'),Key('о'),Key('р'),Accept,Detail(Fx::Look),Back] {tap(&mut g,a);}
 assert_eq!(g.visuals.query,"обзор");
 assert!(g.visuals.card_cache().items.contains(&Fx::Look));
 assert!(!g.visuals.card_cache().items.contains(&Fx::Free));
}
#[test]
fn screens(){
 let mut g=game();let mut frames=0;
 for (size,safe) in [([759.,347.],[91.,31.]),([850.,396.],[34.,9.]),([939.,396.],[45.,10.]),([865.,485.],[0.,0.]),([1200.,500.],[0.,0.])] {
  for scale in [[0.,0.],[0.74,0.65],[1.,1.]] {
   for style in [1,4,10] {
    for ru in [true,false] {
     {let s=&mut g.visuals;s.size=size;s.safe=safe;s.cfg_mut().menu_size=scale;s.cfg_mut().ru=ru;s.act(Setting(style),false,None);}
     for cat in 0..12 {
      g.visuals.act(Cat(cat),false,None);
      render(&g,false);validate(&g);frames+=1;
     }
     for &f in ALL {
      g.visuals.act(Cat(f.cat()),false,None);g.visuals.act(Detail(f),false,None);g.visuals.now+=0.3;
      render(&g,false);validate(&g);frames+=1;
      if f==Fx::Swing {g.visuals.swing_position=true;render(&g,false);validate(&g);frames+=1;}
     }
    }
   }
  }
 }
 println!("{} menu frames, {} catalog entries",frames,ALL.len());
}
#[test]
fn materials_and_hud(){
 let mut g=game();let v=&mut g.visuals;
 for classic in [false,true] {
  let mut c=Canvas::default();v.cfg_mut().classic=classic;
  c.visual_material(classic,v.cfg().theme,0.48,0.3);c.hud_frost=true;
  let mut n=0;
  for &f in ALL {if f.cat()!=4 && f!=Fx::Badge {
   let mut s=v.get(f);s.button_stretch=[1.6,0.65];
   for edit in [false,true] {
    v.zones.borrow_mut().clear();
    v.draw_bind(&mut c,f,s,edit);
    let z=v.zones.borrow();
    assert_eq!(z.len(),1);assert_eq!(z[0].1,if edit{Move(f,true,false)}else{Toggle(f)});
    assert!((z[0].0[3]-39.*s.button[2]*0.65).abs()<0.001);
    n+=1;
   }
  }}
  assert_eq!(c.lenses,if classic{0}else{n});
 }
 let mut c=Canvas::default();c.visual_material(false,[128;4],0.,0.5);
 let base=c.glass_color([30;4]);
 c.visual_material(false,[128;4],1.,0.5);
 assert!(c.glass_color([30;4])[3]>base[3]);
}
#[test]
fn profile_hand(){
 let mut g=game();let v=&mut g.visuals;
 for classic in [true,false] {
  let p=v.cfg_mut();p.classic=classic;p.legacy_glass=classic;
  p.set(Fx::Swing).style=7;p.set(Fx::View).value[0]=0.28;p.set(Fx::View).button_stretch=[1.8,0.6];
  p.sane();
  assert_eq!(p.classic,classic);
  assert!(!p.legacy_glass);
  assert_eq!(p.get(Fx::Swing).style,7);
  assert_eq!(p.get(Fx::View).value[0],0.28);
  assert_eq!(p.get(Fx::View).button_stretch,[1.8,0.6]);
 }
 v.cfg_mut().set(Fx::Swing).on=true;
 v.motion.swing=Some(v.now-0.1);
 let start=[0.,0.,0.,0.,0.,0.,1.];
 for main in [false,true] {
  v.main_left=main;
  v.cfg_mut().set(Fx::Swing).flags[0]=false;
  assert_ne!(v.hand(start,true,main),start);
  assert_eq!(v.hand(start,false,!main),start);
  v.cfg_mut().set(Fx::Swing).flags[0]=true;
  assert_ne!(v.hand(start,false,!main),start);
  assert_eq!(v.hand(start,false,main),start);
 }
}
#[test]
fn editor_edges(){
 let mut g=game();let mut c=Canvas::default();
 let mut cases=0;
 for (size,safe) in [([759.,347.],[91.,31.]),([865.,396.],[0.,0.]),([940.,420.],[46.,12.])] {
  for (w,h) in [(40.,21.),(81.,39.),(198.,64.),(210.,153.),(368.,252.)] {
   for x in [4.,safe[0]+4.,(size[0]-w)*0.5,size[0]-safe[0]-w-4.,size[0]-w-4.] {
    for y in [4.,safe[1]+4.,(size[1]-h)*0.5,size[1]-safe[1]-h-4.,size[1]-h-4.] {
     let v=&mut g.visuals;v.mode=Mode::Edit;v.safe=safe;v.size=size;v.zones.borrow_mut().clear();
     v.selected_hud=Some((Fx::Look,true));v.zone([x,y,w,h],Move(Fx::Look,true,false));
     v.editor_grid(&mut c);let save=v.editor_tools(&mut c);v.zone(save,Done);
     {
      let mut z=v.zones.borrow_mut();
      assert_eq!(z.len(),7);
      // Free positioning may leave part of the widget under the safe edge.
      // Only the actual controls have to stay in the safe area.
      z.remove(0);
      for &([a,b,r,d],action) in z.iter() {
       assert!(a>=safe[0] && b>=safe[1] && a+r<=size[0]-safe[0] && b+d<=size[1]-safe[1],"{:?} {:?} {:?} {:?}",size,[x,y,w,h],action,[a,b,r,d]);
      }
     }
     validate(&g);cases+=1;
    }
   }
  }
 }
 println!("{} edge/size cases",cases);
}
#[test]
fn drag_orb_resize_and_pin(){
 let mut g=game();
 g.visuals.mode=Mode::Play;
 let mut c=Canvas::default();
 g.visuals.opener(&mut c);
 let ([x,y,w,h],act)=g.visuals.zones.borrow()[0];
 assert_eq!(act,Open);assert_eq!([w,h],[50.,50.]);
 assert!(g.visuals_touch(2,TouchPhase::Started,x+25.,y+25.));
 assert!(g.visuals_touch(2,TouchPhase::Moved,716.,110.));
 assert!(g.visuals_touch(2,TouchPhase::Ended,716.,110.));
 assert_eq!(g.visuals.mode,Mode::Play);
 assert_eq!(g.visuals.cfg().orb,[716./865.,110./396.]);
 g.visuals.zones.borrow_mut().clear();g.visuals.opener(&mut c);
 for phase in [TouchPhase::Started,TouchPhase::Ended] {assert!(g.visuals_touch(3,phase,716.,110.));}
 assert_eq!(g.visuals.mode,Mode::Menu);
 render(&g,false);
 let [x,y,_,_]=g.visuals.zones.borrow().iter().find(|it|it.1==Resize).unwrap().0;
 let old=g.visuals.layout();
 for (phase,dx) in [(TouchPhase::Started,0.),(TouchPhase::Moved,-18.),(TouchPhase::Ended,-18.)] {assert!(g.visuals_touch(4,phase,x+7.+dx,y+7.));}
 assert!(g.visuals.layout()[2]<old[2]);assert_eq!(g.visuals.layout()[3],old[3]);
 g.visuals.pin=true;g.visuals.category=3;g.visuals.detail=Some(Fx::Hat);
 assert_eq!(render(&g,false).avatars,1);
 g.visuals.picker=Some(Picker::new(None,[104;4]));
 assert_eq!(render(&g,false).avatars,0);
}
#[test]
fn right_windows(){
 let mut g=game();
 for &f in ALL {
   if !State::compact(f){continue;}
   g.visuals.act(Cat(f.cat()),false,None);g.visuals.act(Detail(f),false,None);
   render(&g,false);validate(&g);
   let z=g.visuals.zones.borrow();
   assert!(has_color(f));
   for action in (0..styles(f).len()).map(|i|Variant(f,i)).chain((0..params(f).len()).map(|i|Slide(Some(f),i))).chain((0..COLORS.len()).map(|i|Swatch(f,i))).chain([Palette(Some(f)),Info(f),Reset(f),Bind(f),Toggle(f)]){
    assert!(z.iter().any(|z|z.1==action),"{:?} {:?}",f,action);
   }
 }
 for a in [Cat(0),Detail(Fx::Jump),Variant(Fx::Jump,3),Swatch(Fx::Jump,4),Slide(Some(Fx::Jump),1),Bind(Fx::Jump)]{
    tap(&mut g,a);render(&g,false);validate(&g);
 }
 assert_eq!(g.visuals.get(Fx::Jump).style,3);
 assert_eq!(g.visuals.get(Fx::Jump).color,4);
 assert!(g.visuals.get(Fx::Jump).bind);
 let [x,y,w,h]=g.visuals.preview_rect().unwrap();
 let r=g.visuals.zones.borrow().iter().find(|z|z.1==Rotate).unwrap().0;
 assert_eq!(r,[x,y,w,h]);
 for (phase,delta) in [(TouchPhase::Started,0.),(TouchPhase::Moved,20.),(TouchPhase::Ended,20.)]{
   assert!(g.visuals_touch(34,phase,x+w*0.5+delta,y+h*0.5));
 }
 assert_eq!(g.visuals.preview.look,[20.,0.]);
 tap(&mut g,Back);
 assert_eq!(render(&g,false).avatars,0);
 for &cat in &[0usize,1,2,3,4,8,10,11]{
   tap(&mut g,Cat(cat));
   let mut seen=Vec::new();
   loop{
     render(&g,false);
     for (_,a) in &*g.visuals.zones.borrow(){if let Detail(f)=a{seen.push(*f);}}
     if !g.visuals.zones.borrow().iter().any(|z|z.1==Page(1)){break}
     tap(&mut g,Page(1));if g.visuals.page==0{break}
   }
   for &f in ALL {if f.cat()==cat {assert!(seen.contains(&f),"{f:?}");}}
 }
}
#[test]
fn hud_capture(){
 let mut g=game();let v=&mut g.visuals;v.size=[865.,400.];v.mode=Mode::Play;
 v.cfg_mut().ru=true;
 let mut c=Canvas{record:true,opacity:1.,..Default::default()};
 c.visual_material(false,v.cfg().theme,0.5,0.33);c.hud_frost=true;
 let k=0.85;
 let a=[41.,46.,207.*k,160.*k];
 c.panel(a,11.*k,[20,18,33,178],true);
 v.effect_header(&mut c,a,k,[167,139,250,255]);
 for (i,line) in ["Скорость II   0:36","Огнестойкость I   4:11","Поглощение IV   1:11","Сила II   0:16","Сопротивление I   4:11","Спешка II   0:36"].iter().enumerate(){
   v.effect_row(&mut c,a,k,i,line);
   c.out.push(format!("P {:?} [0,0,0,0] {}",[a[0]+9.*k,a[1]+(30.+21.*i as f32)*k,15.*k,15.*k],i));
 }
 let b=[333.5,234.,198.,64.];
 c.panel(b,11.,[15,14,27,230],true);
 c.panel(b,11.,[8,8,16,94],false);
 v.target_text(&mut c,b,1.,&Victim{name:"Vesper".into(),hp:Some(14.),max:20.,absorption:0.});
 c.panel([b[0]+8.,b[1]+9.,46.,46.],7.,[152,114,250,88],false);
 c.out.push(format!("H {:?} [0,0,0,0] head",[b[0]+11.,b[1]+12.,40.,40.]));
 c.panel([b[0]+63.,b[1]+51.,124.,4.],2.,[18,14,29,214],false);
 c.panel([b[0]+63.,b[1]+51.,124.*0.7,4.],2.,[199,170,255,255],false);
 for (i,f) in [Fx::Look,Fx::Free].into_iter().enumerate(){
  let mut s=v.get(f);s.button=[0.833,0.32+i as f32*0.10,0.86];s.on=i==0;
  v.draw_bind(&mut c,f,s,false);
 }
 v.opener(&mut c);
 assert!(c.out.iter().any(|s|s.ends_with("14.0 HP   ·   70%")));
 assert!(c.out.iter().any(|s|s.ends_with("0:36")));
 assert!(c.out.iter().any(|s|s.ends_with("Эффекты")));
 if let Ok(folder)=std::env::var("HV_CAPTURE"){std::fs::write(format!("{}/hud.log",folder),c.out.join("\n")).unwrap();}
}
fn tap_point(g:&mut Game<'_>,x:f32,y:f32,expect:Action){
 render(g,false);
 let hits:Vec<_>=g.visuals.zones.borrow().iter().filter(|(r,_)|contains(*r,[x,y])).map(|(_,a)|*a).collect();
 assert_eq!(hits,[expect]);
 for phase in [TouchPhase::Started,TouchPhase::Ended]{
  assert!(g.visuals_touch(92,phase,x*g.visuals.factor,y*g.visuals.factor));
 }
 g.visuals.now+=0.3;
}
#[test]
fn trailing_strip_and_gear(){
 for (size,safe) in [([759.,347.],[91.,31.]),([865.,400.],[34.,12.]),([1200.,500.],[0.,0.])] {
  for (classic,legacy) in [(false,false),(true,false),(false,true)] {
   for f in [Fx::Jump,Fx::Predict]{
    let mut g=game(); g.visuals.size=size; g.visuals.safe=safe;
    g.visuals.cfg_mut().classic=classic;g.visuals.cfg_mut().legacy_glass=legacy;
    for docked in [false,true]{
     if legacy && docked {continue;}
     g.visuals.detail=if docked{Some(Fx::Jump)}else{None};
     render(&g,false);validate(&g);
     let zone=|a|g.visuals.zones.borrow().iter().rev().find(|v|v.1==a).unwrap().0;
     let [l,t,tw,th]=zone(Detail(f));let [x,y,w,h]=zone(Toggle(f));
     assert!(l+tw<x && w>=39.99 && h==th && t==y,"{:?} {:?} {:?} {:?}",f,size,[l,t,tw,th],[x,y,w,h]);
     for (dx,dy) in [(0.,0.5),(1.,0.2),(w-3.,0.83),(w*0.5,0.5)]{
      let old=g.visuals.get(f).on; let detail=g.visuals.detail;
      tap_point(&mut g,x+dx,y+dy*h,Toggle(f));
      assert_ne!(g.visuals.get(f).on,old);assert_eq!(g.visuals.detail,detail);
     }
     for (u,v) in [(l+10.,y+h*0.3),(l+11.,y+h*0.72),(x-10.,y+h*0.5),(x-0.01,y+h*0.5)]{
      g.visuals.detail=if docked{Some(Fx::Jump)}else{None};
      let old=g.visuals.get(f).on;
      tap_point(&mut g,u,v,Detail(f));assert_eq!(g.visuals.detail,Some(f));assert_eq!(g.visuals.get(f).on,old);
     }
    }
   }
  }
 }
}
#[test]
fn help_and_binds_on_cards(){
 for id in [1,4,10] {
   let mut g=game();g.visuals.act(Setting(id),false,None);
   tap(&mut g,Detail(Fx::Jump));tap(&mut g,Info(Fx::Jump));
   assert_eq!(g.visuals.help.unwrap().0,Fx::Jump);
   tap(&mut g,Detail(Fx::Jump));assert!(g.visuals.help.is_none());
   tap(&mut g,Cat(5));
   let f=Fx::Jump;
   let on=g.visuals.get(f).on;
   let old=g.visuals.get(f).bind;
   tap(&mut g,Bind(f));
   assert_ne!(g.visuals.get(f).bind,old);
   assert_eq!(g.visuals.get(f).on,on);
   tap(&mut g,Detail(f));assert_eq!(g.visuals.detail,Some(f));
 }
}
#[test]
fn glass_routes() {
 let mut g=game();
 for cat in [10,8,5,6,7,0] {tap(&mut g,Cat(cat));assert_eq!(g.visuals.category,cat);validate(&g);}
 let p=g.visuals.cfg().theme;assert!(p[1]>=90);
 tap(&mut g,Setting(0));assert!(!g.visuals.cfg().ru);
 tap(&mut g,Setting(0));assert!(g.visuals.cfg().ru);
 for d in [1,-1] { tap(&mut g,Page(d));assert_eq!(g.visuals.page,usize::from(d>0)); }
 tap(&mut g,Detail(Fx::Jump));
 let c=render(&g,true);validate(&g);
 assert_eq!((c.lenses,c.avatars),(3,1));
 assert!(!c.out.iter().any(|l|l.ends_with(" Скин")||l.ends_with(" Skin")));
 assert!(g.visuals.zones.borrow().iter().filter(|it|it.1==Rotate).count()==1);
 for &id in &[20,30,28,25,26,27,33,34,35,36]{
   let tail=format!("[{}.0, ",id);assert!(c.out.iter().any(|l|l.ends_with(", 0.0, 10.0]") && l.contains(&tail)),"art {id}");
 }
 tap(&mut g,Back);tap(&mut g,Edit);
 assert_eq!(g.visuals.mode,Mode::Edit);
}
#[test]
fn bubble_budget() {
 let mut g=game();
 let v=&mut g.visuals;
 v.mode=Mode::Play;
 for (classic,blur) in [(false,true),(false,false),(true,true)] {
  v.cfg_mut().classic=classic;
  let mut c=Canvas{record:true,opacity:1.,..Default::default()};
  c.visual_material(classic,v.cfg().theme,0.5,0.33);c.hud_frost=blur;
  v.zones.borrow_mut().clear();
  v.opener(&mut c);
  for f in [Fx::Look,Fx::Free]{v.draw_bind(&mut c,f,v.get(f),false);}
  assert_eq!(c.lenses,if blur && !classic{3}else{0});
  assert_eq!(c.hud_lens,blur && !classic);
  assert_eq!(v.zones.borrow().len(),3);
 }
}
#[test]
fn integrated_projectile_controls(){
 for (size,safe) in [([759.,347.],[91.,31.]),([865.,400.],[34.,12.]),([1200.,500.],[0.,0.])] {
  for (classic,legacy) in [(false,false),(true,false),(false,true)] {
   for f in [Fx::Predict,Fx::Projectiles] {
    let mut g=game(); g.visuals.size=size; g.visuals.safe=safe;
    g.visuals.cfg_mut().classic=classic;g.visuals.cfg_mut().legacy_glass=legacy;
    g.visuals.detail=Some(f);render(&g,false);validate(&g);
    let zones=g.visuals.zones.borrow();
    for a in [Palette(Some(f)),Second(f),Background(f),Flag(f,0),Flag(f,1),Slide(Some(f),0),Slide(Some(f),1)] {assert!(zones.iter().any(|z|z.1==a),"missing {:?}",a);}
    if f==Fx::Predict{assert!(zones.iter().any(|z|z.1==Flag(f,2)));}else{assert!(zones.iter().any(|z|z.1==Slide(Some(f),2)));}
   }
  }
 }
}
#[test]
fn demo(){
 let Ok(folder)=std::env::var("HV_CAPTURE") else{return};
 let mut g=game();g.visuals.size=[865.,400.];g.visuals.safe=[34.,12.];g.visuals.cfg_mut().ru=true;
 for (name,cat,detail,classic) in [("catalog",0,Some(Fx::Jump),false),("clean",0,None,false),("classic",0,Some(Fx::Jump),true),("motion",1,Some(Fx::Swing),false),("matte",7,None,true)]{
  let v=&mut g.visuals;v.cfg_mut().classic=classic;v.category=cat;v.detail=detail;
  for f in [Fx::Swing,Fx::Jump,Fx::Hit,Fx::View,Fx::Tnt]{v.cfg_mut().set(f).on=true;}
  v.cfg_mut().set(Fx::Swing).style=4;v.cfg_mut().set(Fx::Jump).style=2;v.cfg_mut().set(Fx::Jump).value[0]=0.65;v.cfg_mut().set(Fx::Jump).value[1]=0.40;
  let c=render(&g,true);
  std::fs::write(format!("{}/{}.log",folder,name),c.out.join("\n")).unwrap();
 }
}
}}
"""
with tempfile.TemporaryDirectory() as tmp:
    t=Path(tmp)
    if os.environ.get('RUSTC_BOOTSTRAP')=='1':prefix='#![feature(let_chains)]\n'+prefix
    (t/'checks.rs').write_text(prefix+checks)
    subprocess.run(['rustc','--edition=2024','--test',str(t/'checks.rs'),'-o',str(t/'checks')],check=True)
    subprocess.run([str(t/'checks'),'--nocapture'],check=True)

