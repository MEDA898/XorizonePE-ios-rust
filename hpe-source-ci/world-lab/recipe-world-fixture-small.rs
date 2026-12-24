//! Real-world read-only recipe wire fixture. A small query in an ordinary tick
//! uses unchanged SDK 100ms budget. The larger cache build belongs to a true
//! recipe load/reload event, not rendering or an arbitrary client tick.
use mod_api::{ClientHost,ClientTickPostEvent,RecipesReceivedEvent,Hooks,Identifier,RecipeRule};
#[derive(Default)]
struct Probe;
#[mod_api::horizon_mod]
impl Hooks for Probe {
 fn client_tick_post(&self,host:&mut dyn ClientHost,_:&mut ClientTickPostEvent){
  let kinds=host.recipe_types();assert_eq!(kinds.len(),8);
  let smoking=host.recipes_of_type("minecraft:smoking");assert_eq!(smoking.len(),9);
  let salmon=smoking.iter().find(|r|r.id=="minecraft:cooked_salmon_from_smoking").unwrap();assert_eq!(salmon.results[0].item(),host.item_key(&Identifier::parse("minecraft:cooked_salmon").unwrap()).unwrap());assert_eq!(salmon.results[0].count(),1);assert!(salmon.cooking_time.is_some());
  assert!(host.recipes_of_type("hpe_probe:unknown_recipe_type").is_empty());
 }
 fn recipes_received(&self,host:&mut dyn ClientHost,_:&mut RecipesReceivedEvent){
  let craft=host.recipes_of_type("minecraft:crafting");assert_eq!(craft.len(),1266);
  let stick=craft.iter().find(|r|r.id=="minecraft:stick").unwrap();assert_eq!(stick.results[0].count(),4);assert_eq!(stick.ingredients.len(),2);assert_eq!(stick.results[0].item(),host.item_key(&Identifier::parse("minecraft:stick").unwrap()).unwrap());
  let map=craft.iter().find(|r|r.id=="minecraft:map_extending").unwrap();assert!(matches!(&map.rule,Some(RecipeRule::MapExtending{result,..}) if result.item.is_none()));
  let smelting=host.recipes_of_type("minecraft:smelting");assert_eq!(smelting.len(),73);
  let cutting=host.recipes_of_type("minecraft:stonecutting");assert_eq!(cutting.len(),351);let slab=cutting.iter().find(|r|r.id=="minecraft:stone_slab_from_stone_stonecutting").unwrap();assert!(matches!(&slab.rule,Some(RecipeRule::Stonecutting{result,..}) if result.count()==2));
  let brew=host.recipes_of_type("minecraft:brewing");assert_eq!(brew.len(),279);assert!(brew.iter().all(|r|r.rule.is_none()&&r.ingredients.is_empty()&&r.results.is_empty()));
 }
}
