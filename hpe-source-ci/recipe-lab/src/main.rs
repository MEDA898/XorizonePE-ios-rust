use hpe_compat_host_probe::CatalogHost;
use hpe_recipe_projection_lab::from_actual_sources;
use pe_items::{items::Items,recipe_sources};
use pe_world::loot::PackOverlay;
use sdk_api::{RecipeRule,Identifier};
use sdk_api::prelude::ItemsHost;
use std::{collections::BTreeMap,path::Path};
fn main(){
 let arg=std::env::args_os().nth(1).expect("resource dir");let root=Path::new(&arg);
 let items=Items::catalog(root,&PackOverlay::NONE).unwrap();
 sdk_api::__private::initialize().unwrap();sdk_api::__private::install(Vec::new().into());
 let private=tempfile::tempdir().unwrap();
 use std::os::unix::ffi::OsStrExt;
 sdk_api::__private::install_packages(&[],&[]);sdk_api::__private::install_registration_data(sdk_api::__private::RegistrationData::new(BTreeMap::new(),BTreeMap::new(),sdk_api::InstanceDirectory::Unix(private.path().as_os_str().as_bytes().to_vec()),sdk_api::RuntimeEnvironment::new(sdk_api::Dist::Client,"26.3".into(),"HPE recipe projection (no world)".into(),true)));
 // No content packages: no fabricated mod declarations or Game registration.
 let category=|_:&str|false;let position=|_:&str|None;
 let schema=sdk_api::__private::RuleSchema{category:&category,position:&position,rule_count:0};
 sdk_api::__private::install_parts(sdk_api::__private::mods(),&schema,|_|false).unwrap();
 let host=CatalogHost::from_completed_old_catalog(&items).unwrap();
 let p=from_actual_sources(root,&items,&host,&PackOverlay::NONE).unwrap();
 let original=recipe_sources::sources(root,&PackOverlay::NONE).unwrap();let orig:BTreeMap<_,_>=original.into_iter().map(|(name,v)|(recipe_sources::recipe_id(&name),v)).collect();
 assert_eq!(p.source_count,orig.len());
 for (kind,rs) in &p.by_type {println!("{kind} {} typed snapshots",rs.len());for r in rs {assert_eq!(r.json.as_ref(),&orig[&r.id]);assert_eq!(&r.kind,kind);}}
 println!("Actual merged source count {} projected {} refused {} source_rows_projected={}",p.source_count,p.count(),p.refused.len(),p.all_source_rows_projected());
 let mut reasons=BTreeMap::<(String,String),usize>::new();for r in &p.refused{*reasons.entry((r.kind.clone(),r.reason.clone())).or_default()+=1;}for ((kind,reason),n) in reasons{println!("REFUSED {kind} {n}: {reason}");}
 assert_eq!(p.source_count,2042);
 assert!(p.all_source_rows_projected(),"pin-specific source row coverage required, no world readiness claim");
 let mut patches=0;let mut dynamic=0;let mut raw=0;
 for rs in p.by_type.values(){for r in rs{
  if r.kind=="minecraft:brewing"{assert!(r.rule.is_none()&&r.ingredients.is_empty()&&r.results.is_empty());raw+=1;}
  if r.rule.is_some()&&r.kind!="minecraft:stonecutting"{assert!(r.ingredients.is_empty()&&r.results.is_empty());dynamic+=1;}
  if let Some(c)=r.json["result"].get("components").and_then(|x|x.as_object()){
    if let Some(result)=r.results.first(){let expected=sdk_core::json_nbt::json_to_compound(c).unwrap();assert_eq!(result.components().unwrap().as_nbt(),&expected);patches+=1;}
  }
 }}
 assert_eq!((dynamic,raw,patches),(94,279,17));println!("Typed dynamic rules {dynamic}; official raw brewing rows {raw}; exact typed component patches {patches}");
 // The actual SDK Wire codec, same Arc<[Recipe]> return shape as generated
 // Host::recipes_of_type. This is native codec validation, not a guest call
 // and not a fake active-world Host implementation.
 use sdk_api::wire::{Reader,Writer,Wire};
 let mut wire_decoded=0;let mut wire_bytes=0;
 let mut decoded=BTreeMap::new();
 for (kind,rs) in &p.by_type{
  let value:std::sync::Arc<[sdk_api::Recipe]>=rs.clone().into();let mut w=Writer::new();w.limit(32*1024*1024);value.put(&mut w);assert!(w.error().is_none());
  let bytes=w.into_bytes();let back:std::sync::Arc<[sdk_api::Recipe]>=Reader::decode(&bytes).unwrap();assert_eq!(back.len(),value.len());
  for (a,b) in value.iter().zip(back.iter()){
   assert_eq!((&a.id,&a.kind,&a.group,a.cooking_time,a.experience),(&b.id,&b.kind,&b.group,b.cooking_time,b.experience));assert_eq!(&a.ingredients,&b.ingredients);assert_eq!(&a.results,&b.results);assert_eq!(&a.json,&b.json);assert_eq!(a.rule.as_ref().map(std::mem::discriminant),b.rule.as_ref().map(std::mem::discriminant));
  }
  assert!(Reader::decode::<std::sync::Arc<[sdk_api::Recipe]>>(&bytes[..bytes.len()-1]).is_err());let mut trailing=bytes.clone();trailing.push(0);assert!(Reader::decode::<std::sync::Arc<[sdk_api::Recipe]>>(&trailing).is_err());
  wire_decoded+=back.len();wire_bytes+=bytes.len();println!("SDK wire codec {kind} {} rows {} bytes, truncated/trailing refused",back.len(),bytes.len());decoded.insert(kind.clone(),back);
 }
 assert_eq!(wire_decoded,2042);println!("PASS actual SDK recipe return-value wire codec: {wire_decoded} rows, {wire_bytes} total bytes across 8 actual kinds; no guest or active world claim");
 let lookup=|kind:&str,id:&str|decoded[kind].iter().find(|r|r.id==id).unwrap();
 let stick=lookup("minecraft:crafting","minecraft:stick");assert_eq!(stick.results[0].count(),4);assert_eq!(stick.ingredients.len(),2);assert_eq!(stick.results[0].item(),host.item_key(&Identifier::parse("minecraft:stick").unwrap()).unwrap());
 let sc=p.by_type["minecraft:stonecutting"].iter().find(|r|r.id=="minecraft:stone_slab_from_stone_stonecutting").unwrap();assert!(sc.ingredients.is_empty()&&sc.results.is_empty());assert!(matches!(&sc.rule,Some(RecipeRule::Stonecutting{input,result}) if input.items.contains("minecraft:stone")&&result.count()==2));
 let bundle=lookup("minecraft:crafting","minecraft:purple_bundle");assert!(matches!(&bundle.rule,Some(RecipeRule::Transmute{input,material,min:1,max:1,add_count:false,result}) if input.items.contains("minecraft:bundle")&&material.items.contains("minecraft:purple_dye")&&result.item.as_deref()==Some("minecraft:purple_bundle")));
 let rocket=lookup("minecraft:crafting","minecraft:firework_rocket");assert!(matches!(&rocket.rule,Some(RecipeRule::FireworkRocket{shell,fuel,star,result}) if shell.items.contains("minecraft:paper")&&fuel.items.contains("minecraft:gunpowder")&&star.items.contains("minecraft:firework_star")&&result.count==3));
 let map=lookup("minecraft:crafting","minecraft:map_extending");assert!(matches!(&map.rule,Some(RecipeRule::MapExtending{result,..}) if result.item.is_none()&&result.count==1));
 for r in &p.by_type["minecraft:smithing"]{if let Some(RecipeRule::SmithingTrim{pattern:sdk_api::RecipeTrimPattern::Reference(pattern),..})=&r.rule{let (ns,path)=pattern.split_once(':').unwrap();assert!(root.join("data").join(ns).join("trim_pattern").join(format!("{path}.json")).is_file());}}
 let smith=lookup("minecraft:smithing","minecraft:netherite_chestplate_smithing");assert!(matches!(&smith.rule,Some(RecipeRule::SmithingTransform{base,addition,template:Some(t),result}) if base.items.contains("minecraft:diamond_chestplate")&&addition.as_ref().is_some_and(|a|a.items.contains("minecraft:netherite_ingot"))&&t.items.contains("minecraft:netherite_upgrade_smithing_template")&&result.item.as_deref()==Some("minecraft:netherite_chestplate")));
 let brew=lookup("minecraft:brewing","minecraft:brewing/potion_strong_healing_gunpowder");assert_eq!(brew.json["output"]["id"],"minecraft:splash_potion");assert_eq!(brew.json["input"]["potion_contents"]["potions"],"minecraft:strong_healing");
 println!("PASS actual dynamic role checks: transmute, rocket, inherited map, 18 trim references, smithing template, raw brewing");
 // Actual overlay semantics: two ordered replacement bytes from local synthetic
 // fixture, malformed new file ignored by same old merger, condition missing
 // mod refused; those are explicitly tests, not published game recipes.
 let files=[("recipe/minecraft:stick".to_owned(),vec![br#"{"type":"minecraft:crafting_shapeless","ingredients":["minecraft:oak_planks"],"result":{"id":"minecraft:stick","count":1}}"#.to_vec(),br#"{"type":"minecraft:crafting_shapeless","ingredients":["minecraft:oak_planks"],"result":{"id":"minecraft:stick","count":2}}"#.to_vec()]),("recipe/hpe_probe:malformed".to_owned(),vec![b"not json".to_vec()]),("recipe/hpe_probe:unknown_result".to_owned(),vec![br#"{"type":"minecraft:crafting_shapeless","ingredients":["minecraft:stone"],"result":{"id":"hpe_probe:not_registered"}}"#.to_vec()]),("recipe/hpe_probe:missing_mod".to_owned(),vec![br#"{"type":"minecraft:crafting_shapeless","ingredients":["minecraft:stone"],"result":{"id":"minecraft:stone"},"neoforge:conditions":[{"type":"neoforge:mod_loaded","modid":"hpe_probe_absent"}]}"#.to_vec()]),("recipe/hpe_probe:bad_transmute".to_owned(),vec![br#"{"type":"minecraft:crafting_transmute","input":"minecraft:stone","material":"hpe_probe:missing","result":{"id":"minecraft:stone"}}"#.to_vec()]),("recipe/minecraft:brewing/hpe_bad_potion".to_owned(),vec![br#"{"type":"minecraft:brewing","input":{"item":"minecraft:potion","potion_contents":{"potions":"hpe_probe:unknown"}},"reagent":{"item":"minecraft:gunpowder"},"output":{"id":"minecraft:splash_potion","components":{"minecraft:potion_contents":{"potion":"minecraft:water"}}}}"#.to_vec()]),("recipe/hpe_probe:custom".to_owned(),vec![br#"{"type":"hpe_probe:crusher","input":"minecraft:stone","result":{"id":"minecraft:stone"}}"#.to_vec()])];
 let over=PackOverlay{files:&files};let o=from_actual_sources(root,&items,&host,&over).unwrap();let s=o.by_type["minecraft:crafting"].iter().find(|r|r.id=="minecraft:stick").unwrap();assert_eq!(s.results[0].count(),2);assert!(o.refused.iter().any(|r|r.id=="hpe_probe:unknown_result"));assert!(!o.refused.iter().any(|r|r.id=="hpe_probe:malformed"));assert_eq!(o.source_count,p.source_count+4);assert!(!o.all_source_rows_projected());assert_eq!(o.refused.len(),4);for id in ["hpe_probe:unknown_result","hpe_probe:bad_transmute","minecraft:brewing/hpe_bad_potion","hpe_probe:custom"]{assert!(o.refused.iter().any(|r|r.id==id));}assert!(!o.refused.iter().any(|r|r.id=="hpe_probe:missing_mod"));println!("PASS condition skip, unknown dynamic item, unknown brewing potion, unregistered custom serializer refused");
 println!("PASS actual old merged recipe projection, raw JSON identity, typed static result/ingredients, stonecutting rule, overlay-last and unknown/malformed refusal. Not an active-world RecipeManager or executable recipe bridge.");
}
