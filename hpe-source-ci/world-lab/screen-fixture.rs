//! Real-world read-only recipe wire fixture. A small query in an ordinary tick
//! uses unchanged SDK 100ms budget. The larger cache build belongs to a true
//! recipe load/reload event, not rendering or an arbitrary client tick.
use mod_api::{ClientHost,ClientTickPostEvent,RecipesReceivedEvent,ScreenRenderForegroundEvent,ScreenRenderPostEvent,ScreenClosingEvent,Hooks,Identifier,RecipeRule};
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
 // Independent real pre-tooltip event and genuine active read-only services:
 // no JEI code or hardcoded/fabricated host items/recipes copied here.
 fn screen_render_foreground(&self,host:&dyn ClientHost,e:&mut ScreenRenderForegroundEvent){
  assert_eq!(e.screen.id,"inventory");assert!(e.screen.title.is_none()&&e.screen.menu.is_none());
  let key=host.item_key(&Identifier::parse("minecraft:stick").unwrap()).unwrap();
  assert_eq!(key.id(host),"minecraft:stick");assert_eq!(host.max_stack_size(key),Some(64));
  assert!(host.item_keys().contains(&key));
  let menus=host.registry_entries("minecraft:menu").expect("actual menu registry");assert!(!menus.is_empty());
  assert!(host.registry_entries("hpe_probe:unknown_registry").is_none());
  assert!(host.enchantments().iter().any(|e|e.id=="minecraft:sharpness"&&e.max_level==5));
  assert!(host.resource(mod_api::PackType::ClientResources,&Identifier::parse("minecraft:models/block/stone.json").unwrap()).is_some_and(|b|!b.is_empty()));
  let stack=host.item_from_snbt(r#"{id:"minecraft:stick",count:2}"#).unwrap();assert_eq!(stack.item(),key);assert_eq!(stack.count(),2);
  assert!(host.item_from_snbt(r#"{id:"minecraft:stick",count:100}"#).is_none());
  assert!(host.item_from_snbt(r#"{id:"minecraft:stick"}trailing"#).is_none());
  assert!(!host.hover_name(&stack).is_empty());assert!(host.translate("item.minecraft.stick").is_some());
  let now=host.millis();assert!(host.millis()>=now);
  let smoking=host.recipes_of_type("minecraft:smoking");assert_eq!(smoking.len(),9);
  assert!(e.draw.text_width("HPE")>0.0);
  e.draw.fill([8.0,46.0,16.0,12.0],0xff00ffff);
  assert!(e.draw.item(key,[72.0,8.0],16.0));assert!(e.draw.item_stack(&stack,[92.0,8.0],16.0));
 }
 fn screen_render_post(&self,_host:&dyn ClientHost,e:&mut ScreenRenderPostEvent){
  assert_eq!(e.screen.id,"inventory");assert!(e.screen.title.is_none()&&e.screen.menu.is_none());assert!(e.screen.rect[2]>0.0&&e.screen.slots>=36);
  let size=e.draw.size();assert!(size[0]>80.0&&size[1]>60.0);
  e.draw.fill([8.0,8.0,24.0,16.0],0xffff00ff);
  e.draw.push_clip([40.0,8.0,10.0,10.0]).unwrap();
  e.draw.push_clip([42.0,10.0,8.0,8.0]).unwrap();
  e.draw.fill([36.0,4.0,20.0,20.0],0xff00ff00);
  e.draw.pop_clip().unwrap();e.draw.pop_clip().unwrap();
  e.draw.text("HPE",[8.0,28.0],0xffffffff,true);
 }
 fn screen_closing(&self,_host:&dyn ClientHost,e:&mut ScreenClosingEvent){assert_eq!(e.screen.id,"inventory");}

}
