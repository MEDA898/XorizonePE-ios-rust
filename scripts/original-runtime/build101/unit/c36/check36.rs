#![allow(dead_code)]
mod config;
mod armor_choice;
#[test]
fn profiles(){
 use config::{Profile,Fx::*};
 let mut p=Profile::default();
 p.mods.remove(&AutoArmor);
 p.sane();
 assert!(!p.get(AutoArmor).on);
 assert!(!p.get(AutoArmor).bind);
 for i in 0..3 {assert!(!Profile::preset(i,true).get(AutoArmor).on);}
 let s=p.set(AutoArmor);s.on=true;s.value[0]=0.36;s.value[1]=0.8;s.flags[0]=true;
 let raw=serde_json::to_string(&p).unwrap();
 let mut result:Profile=serde_json::from_str(&raw).unwrap();result.sane();
 let s=result.get(AutoArmor);
 assert!(s.on && s.flags[0] && s.value[0]==0.36 && s.value[1]==0.8);
}
