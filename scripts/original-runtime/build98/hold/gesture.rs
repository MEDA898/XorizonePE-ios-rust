#![allow(dead_code)]
extern crate self as winit;
pub mod event { #[derive(Clone, Copy, PartialEq, Eq,Debug)]pub enum TouchPhase {Started,Moved,Ended,Cancelled} }
mod touch;
use touch::*;use event::TouchPhase::*;use std::time::{Duration,Instant};
#[test] fn repro_and_setting() {
 let layout=Layout::new(639.,295.,Area{x:44.,y:0.,w:551.,h:290.},&TouchSettings::default());
 let now=Instant::now();let at=|ms|now+Duration::from_millis(ms);
 let view=(400.,100.);let button=layout.item(Control::Button(TouchButton::Attack)).area.centre();
 for delay in [420,0] {
  voxel_delay(delay);let mut t=TouchControls::default(); t.touch(&layout,1,Started,view,now);
  assert!(!t.frame(&layout,at(419)).held.contains(&TouchButton::Attack));
  assert_eq!(t.frame(&layout,at(420)).held.contains(&TouchButton::Attack),delay!=0);
  assert_eq!(t.frame(&layout,at(10000)).held.contains(&TouchButton::Attack),delay!=0);
  t.touch(&layout,1,Ended,view,at(10000));assert!(!t.frame(&layout,at(10100)).held.contains(&TouchButton::Attack));
  let mut t=TouchControls::default();t.touch(&layout,2,Started,button,now);
  assert!(t.frame(&layout,now).held.contains(&TouchButton::Attack));
  assert!(t.frame(&layout,at(500)).held.contains(&TouchButton::Attack));t.touch(&layout,2,Ended,button,at(1000));
  assert!(!t.frame(&layout,at(1100)).held.contains(&TouchButton::Attack));
  let mut t=TouchControls::default(); t.touch(&layout,1,Started,view,now);t.touch(&layout,1,Moved,(428.,95.),at(40));
  let f=t.frame(&layout,at(600));assert_eq!(f.look,(28.,-5.));assert!(!f.held.contains(&TouchButton::Attack));
 }
 voxel_delay(300);
}
