//! Feature-gated headless lab only. Called by the actual old Game's normal
//! idle path, only once a genuine client world/player has entered. No fake
//! player, title toggle, resource modification, or external server connection.
use super::{Game,Screen,event_loop::EventLoopCtl};
use hpe_recipe_projection_lab::world_wire::{LiveEvidence,LiveStatic};
use horizon_client::{crafting::Recipe,stations::Smithing};
use std::{path::PathBuf,sync::atomic::{AtomicBool,Ordering}};
static RAN:AtomicBool=AtomicBool::new(false);
impl Game<'_>{
 pub(super) fn hpe_actual_world_probe(&mut self,ctl:&dyn EventLoopCtl)->bool{
  if !self.options.headless||!self.options.execution_role.is_client()||self.player.is_none()||self.screen!=Screen::Playing||self.title.is_some()||self.remote_loading(){return false;}
  if std::env::var_os("HPE_ACTUAL_WORLD_PROBE").as_deref()!=Some(std::ffi::OsStr::new("1")){return false;}
  if RAN.swap(true,Ordering::SeqCst){return false;}
  let result=self.hpe_collect_actual_recipe_tables();
  match result{
   Ok(())=>{println!("HPE_REAL_OLD_GAME_WORLD_PROBE_PASS");if let Err(error)=self.begin_closing_save(true){self.error=Some(error);ctl.exit();}},
   Err(error)=>{eprintln!("HPE_REAL_OLD_GAME_WORLD_PROBE_REFUSED: {error}");self.error=Some(error.into());ctl.exit();}
  }
  true
 }
 // Shared verified live table evidence, including for screen preparation.
 pub(super) fn hpe_live_recipe_evidence(&self)->Result<LiveEvidence,String>{
  // Controlled freshly generated local world has only baseline tables. If a
  // datapack/synced table exists it is NOT silently substituted by our probe.
  if self.world_tables.is_some()||self.synced_recipes().is_some(){return Err("actual Game has alternate world/synced data tables; this fixture only accepts baseline local world".into());}
  let mut e=LiveEvidence::default();let recipes=self.recipes();let stations=self.stations();
  for (id,recipe) in &recipes.crafting{
   match recipe{
    Recipe::Shaped{cells,result,..}=>{let stack=result.create();e.add_static("minecraft:crafting",id,LiveStatic{ingredients:cells.iter().flatten().map(|i|i.order.clone()).collect(),result_id:stack.item.to_string(),result_count:stack.count})?;},
    Recipe::Shapeless{ingredients,result}=>{let stack=result.create();e.add_static("minecraft:crafting",id,LiveStatic{ingredients:ingredients.iter().map(|i|i.order.clone()).collect(),result_id:stack.item.to_string(),result_count:stack.count})?;},
    Recipe::Special(_)=>e.add_id("minecraft:crafting",id)?,
   }
  }
  for recipe in &recipes.cooking{e.add_static(&recipe.kind,&recipe.id,LiveStatic{ingredients:vec![recipe.ingredient.order.clone()],result_id:recipe.result.item.to_string(),result_count:recipe.result.count})?;}
  for recipe in &stations.recipes.stonecutting{e.add_static("minecraft:stonecutting",&recipe.id,LiveStatic{ingredients:vec![recipe.input.order.clone()],result_id:recipe.result.item.to_string(),result_count:recipe.result.count})?;}
  for recipe in &stations.recipes.smithing{let id=match recipe{Smithing::Transform{id,..}|Smithing::Trim{id,..}=>id};e.add_id("minecraft:smithing",id)?;}
  for recipe in &stations.brewing.recipes{e.add_id("minecraft:brewing",&recipe.id)?;}
  if !recipes.custom.is_empty(){return Err("custom recipe tables are unsupported in fixture".into());}
  println!("Actual old Game client player exists, Screen::Playing, resource owned Items + Recipes + StationData; live IDs {:?}",e.ids.iter().map(|(k,v)|(k,v.len())).collect::<Vec<_>>());
  Ok(e)
 }
 fn hpe_collect_actual_recipe_tables(&self)->Result<(),String>{
  let e=self.hpe_live_recipe_evidence()?;
  let fixture=PathBuf::from(std::env::var_os("HPE_PROBE_HMOD").ok_or("local fixture missing")?);let sdk_std=PathBuf::from(std::env::var_os("HPE_PROBE_STD").ok_or("SDK std missing")?);
  hpe_recipe_projection_lab::world_wire::run_in_actual_game(&self.options.resources,self.items(),e,&fixture,&sdk_std)
 }
}
