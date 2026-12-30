#!/usr/bin/env python3
"""Exercise the candidate's actual projectile and Swing panel coordinates and poses
against existing B106 controls. Canvas/engine are stand-ins, not iPhone footage."""
from pathlib import Path
import subprocess,sys,tempfile,re
root=Path(sys.argv[1]).resolve();v=root/'engine/crates/horizon-client/src/game/visuals'
p=(v/'panels.rs').read_text();u=(v/'ui.rs').read_text();m=(v/'mod.rs').read_text();cfg=(v/'config.rs').read_text()
assert 'mod swing_motion;' in m and 'paths.observe(' in m and 'pause::take_return()' in m
assert 'self.flight_controls(c, x, y, w, f)' in p and 'self.swing_controls(c,x,y+41.,w)' in p
assert 'Fx::Swing=>8' in cfg and 'SwingTab(position) => self.swing_position=position' in u
assert 'legacy_glass' not in cfg and not (v/'liquid.rs').exists()
swing=p[p.index('    fn swing_controls('):p.index('    // Use existing profile actions')];flight=p[p.index('    fn flight_controls('):p.index('    pub(in super::super) fn site_index')]
ease=m[m.index('fn ease(t: f32)'):m.index('fn delta(a:',m.index('fn ease(t: f32)'))]
# Pull the actual parameter and preset arms rather than assume their lengths.
params=[]
param_source=u[u.index('fn params('):]
for f in ('Swing','View','Predict','Projectiles'):
    a=re.search(r'Fx::'+f+r' => &\[(.*?)\],',param_source,re.S);assert a, f;params.append('Fx::'+f+' => &['+a.group(1)+'],')
styles=re.search(r'Fx::Swing => &\[[^\n]+\],',u);assert styles
code='''#![allow(dead_code,unused_variables)]
use std::cell::RefCell;
type Rect=[f32;4];type Color=[u8;4];
const W:Color=[255;4];const MUTED:Color=[120;4];const INK:Color=[0;4];const ICE:Color=[200;4];const COLORS:[Color;7]=[[2;4];7];
#[derive(Copy,Clone,Debug,PartialEq,Eq)] enum Fx{Swing,View,NoBob,Predict,Projectiles}
#[derive(Copy,Clone,Debug,PartialEq,Eq)] enum Action{SwingTab(bool),Toggle(Fx),Slide(Option<Fx>,usize),Reset(Fx),Variant(Fx,usize),Flag(Fx,usize),Swatch(Fx,usize),Palette(Option<Fx>),Second(Fx),Background(Fx)}
use Action::*;
#[derive(Copy,Clone)]struct Settings{on:bool,flags:[bool;4],value:[f32;8],style:usize,color:usize,accent:usize,rgba:Option<Color>}
impl Settings{fn tint(&self)->Color{W}}
struct Profile{classic:bool}
#[derive(Default)]struct Canvas;
impl Canvas{fn panel(&mut self,_:Rect,_:f32,_:Color,_:bool){}fn line(&mut self,_:[f32;2],_:[f32;2],_:f32,_:Color){}fn text(&mut self,_:f32,_:f32,_:&str,_:f32,_:Color,_:f32){}}
fn center(_: &mut Canvas,_:Rect,_:&str,_:f32,_:Color){}
mod flight{use super::*;pub fn range(_:Settings)->f32{96.}}
mod scene{use super::*;pub fn flight_sample(_: &mut Canvas,_:Rect,_:Settings,_:bool,_:f32,_:bool){}}
struct State{zones:RefCell<Vec<(Rect,Action)>>,swing_position:bool,profile:Profile,notice:String,now:f32,h:f32}
impl State{fn get(&self,_:Fx)->Settings{Settings{on:false,flags:[false;4],value:[0.5;8],style:5,color:0,accent:1,rgba:None}}
fn cfg(&self)->&Profile{&self.profile}fn tr<'a>(&self,en:&'a str,_:&'a str)->&'a str{en}fn accent(&self,_:u8)->Color{W}fn zone(&self,r:Rect,a:Action){self.zones.borrow_mut().push((r,a));}
fn button(&self,_:&mut Canvas,r:Rect,_:&str,a:Action,_:bool){self.zone(r,a);}fn slider(&self,_:&mut Canvas,r:Rect,_:&str,_:f32,a:Action){self.zone(r,a);}fn layout(&self)->Rect{[0.,0.,600.,self.h]}
'''+swing+flight+'''\n}
fn params(f:Fx)->&'static[(&'static str,&'static str)]{match f{'''+''.join(params)+'''_=>&[]}}
fn styles(f:Fx)->&'static[&'static str]{match f{'''+styles.group(0)+'''_=>&[]}}
'''+ease+f'#[path="{v/"swing_motion.rs"}"] mod swing_motion;\n'+'''
fn state(h:f32,classic:bool,position:bool)->State{State{zones:RefCell::new(Vec::new()),swing_position:position,profile:Profile{classic},notice:String::new(),now:0.,h}}
fn check(s:&State,width:f32,top:f32,height:f32){let z=s.zones.borrow();for (i,&([x,y,w,h],a)) in z.iter().enumerate(){assert!(x>=0.&&y>=top&&w>0.&&h>0.&&x+w<=width+0.02&&y+h<=height+0.02,"outside {:?} {:?} width {} height {}",a,[x,y,w,h],width,height);for &([l,t,d,e],b) in &z[i+1..]{assert!((x+w).min(l+d)-x.max(l)<0.02 || (y+h).min(t+e)-y.max(t)<0.02,"overlap {:?} {:?} {:?} {:?}",a,b,[x,y,w,h],[l,t,d,e]);}}}
#[test]fn projectile_panels_on_old_menu(){for w in [300.,360.,440.,578.] {for h in [301.,347.,440.] {for classic in [false,true] {for f in [Fx::Predict,Fx::Projectiles]{let s=state(h,classic,false);s.flight_controls(&mut Canvas,0.,0.,w,f);check(&s,w,0.,h-75.);let z=s.zones.borrow();for a in [Palette(Some(f)),Second(f),Background(f),Flag(f,0),Flag(f,1),Slide(Some(f),0),Slide(Some(f),1)]{assert!(z.iter().any(|q|q.1==a));}assert!(z.iter().any(|q|q.1==if f==Fx::Predict{Flag(f,2)}else{Slide(Some(f),2)}));}}}}}
#[test]fn swing_controls_preserve_old_layout(){for w in [300.,360.,440.,578.] {for classic in [false,true]{for pos in [false,true]{let s=state(301.,classic,pos);s.swing_controls(&mut Canvas,0.,41.,w);check(&s,w,41.,226.);let z=s.zones.borrow();assert!(z.iter().any(|q|q.1==Toggle(Fx::NoBob)));if pos {for i in 0..7{assert!(z.iter().any(|q|q.1==Slide(Some(Fx::View),i)));}}else{for i in 0..8{assert!(z.iter().any(|q|q.1==Variant(Fx::Swing,i)));}assert!(z.iter().any(|q|q.1==Flag(Fx::Swing,0)));}}}}}
'''
with tempfile.TemporaryDirectory() as t:
 f=Path(t)/'check.rs';f.write_text(code);o=Path(t)/'test';subprocess.run(['rustc','--edition=2021','--test',str(f),'-o',str(o)],check=True);subprocess.run([str(o)],check=True)
