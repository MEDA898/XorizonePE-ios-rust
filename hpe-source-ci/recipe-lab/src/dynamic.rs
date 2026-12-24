//! Read-only canonical recipe rule descriptions. No recipe execution or world
//! matching is exposed: actual old Game still owns every gameplay decision.
use super::*;
use sdk_api::{RecipeTemplate,RecipeTrimPattern,FireworkShape,FireworkShapeIngredient};
fn template(v:&Value,host:&dyn Host)->Result<RecipeTemplate,String>{
 if !(v.is_object()||v.is_string()){return Err("malformed dynamic result template".into());}
 let item=recipe_result_id(v).map(str::to_owned);
 if let Some(id)=&item{if id=="minecraft:air"||host.item_key(&Identifier::parse(id).map_err(|_|"invalid template item")?).is_none(){return Err("unknown/empty dynamic template item".into());}}
 let count=match v.get("count"){None=>1,Some(n)=>n.as_u64().filter(|n|(1..=99).contains(n)).ok_or("invalid template count")? as u32};
 let components=match v.get("components"){None=>None,Some(c) if c.is_object()=>Some(sdk_core::json_nbt::json_to_tag(c).map_err(|e|format!("template components refused: {e:?}"))?),Some(_)=>return Err("template components must be object".into())};
 Ok(RecipeTemplate::new(item,count,components))
}
fn bounds(v:Option<&Value>,default:(i64,i64),open:(i64,i64))->Result<(i64,i64),String>{
 let pair=match v{None=>default,Some(Value::Number(n))=>{let n=n.as_i64().ok_or("invalid rule bound")?;(n,n)},Some(Value::Object(o))=>(o.get("min").map(|x|x.as_i64().ok_or("invalid min")).transpose()?.unwrap_or(open.0),o.get("max").map(|x|x.as_i64().ok_or("invalid max")).transpose()?.unwrap_or(open.1)),_=>return Err("invalid rule bounds".into())};
 if pair.0>pair.1{return Err("inverted rule bounds".into());}Ok(pair)
}
fn known_potions(v:&Value)->Result<(),String>{
 let ids=match v{Value::String(s)=>vec![s.as_str()],Value::Array(a)=>a.iter().map(|x|x.as_str().ok_or("bad potion IDs")).collect::<Result<Vec<_>,_>>()?,_=>return Err("invalid potion input".into())};
 if ids.is_empty()||ids.iter().any(|id|pe_client_core::potions::potion(id).is_none()){return Err("unknown potion in actual old registry".into());}Ok(())
}
/// SDK retains raw data for the registered brewing serializer; do not make up
/// a fixed output or Ingredient for a potion predicate. Check the actual old
/// station path, supported old parser fields and existing item/potion registries.
fn brewing(name:&str,v:&Value,items:&Items,host:&dyn Host)->Result<(),String>{
 let id=recipe_sources::recipe_id(name);let local=id.strip_prefix("minecraft:brewing/").ok_or("not old brewing table path")?;
 if local.is_empty()||local.contains('/') {return Err("nested brewing source not in old station table".into());}
 for key in ["input","reagent"] {
  let fields=v[key].as_object().ok_or("brewing ingredient not an object")?;
  if fields.keys().any(|k|k!="item"&&k!="potion_contents"){return Err("unsupported brewing predicate".into());}
  ingredient(&v[key]["item"],items)?;
  if let Some(p)=fields.get("potion_contents") {let p=p.as_object().ok_or("malformed potion predicate")?;if p.len()!=1||!p.contains_key("potions"){return Err("unsupported potion predicate".into());}known_potions(&p["potions"])?;}
 }
 let output=&v["output"];result(output,host)?;
 let c=output["components"].as_object().ok_or("unknown brewing output components")?;
 let pc=c.get("minecraft:potion_contents").and_then(Value::as_object).ok_or("missing actual brewing output potion")?;
 if c.len()!=1||pc.len()!=1{return Err("old brewing decoder does not preserve these components".into());}
 known_potions(&pc["potion"])?;Ok(())
}
pub(super) fn project_dynamic(name:&str,v:&Value,items:&Items,host:&dyn Host)->Result<Option<Recipe>,String>{
 let kind=v["type"].as_str().ok_or("missing serializer")?;
 let ing=|key:&str|ingredient(&v[key],items);let tmpl=||template(&v["result"],host);
 let optional=|key:&str|v.get(key).map(|x|ingredient(x,items)).transpose();
 let (reported,rule)=match kind{
 "minecraft:smithing_transform"=>{let t=tmpl()?;if t.item.is_none()||t.count!=1||t.components.is_some(){return Err("old smithing transform uses exact result item only".into());}("minecraft:smithing",Some(RecipeRule::SmithingTransform{template:optional("template")?,base:ing("base")?,addition:optional("addition")?,result:t}))},
 "minecraft:smithing_trim"=>{let pattern=v["pattern"].as_str().ok_or("old smithing trim only accepts registry reference")?;Identifier::parse(pattern).map_err(|_|"invalid trim pattern reference")?;("minecraft:smithing",Some(RecipeRule::SmithingTrim{template:ing("template")?,base:ing("base")?,addition:ing("addition")?,pattern:RecipeTrimPattern::Reference(pattern.to_owned())}))},
 "minecraft:crafting_special_bannerduplicate"=>{let t=tmpl()?;if t.item.is_none()||t.count!=1||t.components.is_some(){return Err("old banner duplicate uses only exact item id".into());}("minecraft:crafting",Some(RecipeRule::BannerDuplicate{banner:ing("banner")?,result:t}))},
 "minecraft:crafting_special_shielddecoration"=>("minecraft:crafting",Some(RecipeRule::ShieldDecoration{banner:ing("banner")?,target:ing("target")?,result:tmpl()?})),
 "minecraft:crafting_transmute"=>{let (min,max)=bounds(v.get("material_count"),(1,1),(1,8))?;("minecraft:crafting",Some(RecipeRule::Transmute{input:ing("input")?,material:ing("material")?,min:min.clamp(1,8) as usize,max:max.clamp(1,8) as usize,add_count:v["add_material_count_to_result"].as_bool().unwrap_or(false),result:tmpl()?}))},
 "minecraft:crafting_dye"=>("minecraft:crafting",Some(RecipeRule::Dye{target:ing("target")?,dye:ing("dye")?,result:tmpl()?})),
 "minecraft:crafting_imbue"=>("minecraft:crafting",Some(RecipeRule::Imbue{source:ing("source")?,material:ing("material")?,result:tmpl()?})),
 "minecraft:crafting_special_bookcloning"=>{let (min,max)=bounds(v.get("allowed_generations"),(0,1),(0,2))?;("minecraft:crafting",Some(RecipeRule::BookCloning{source:ing("source")?,material:ing("material")?,min:i32::try_from(min).map_err(|_|"invalid generation min")?,max:i32::try_from(max).map_err(|_|"invalid generation max")?,result:tmpl()?}))},
 "minecraft:crafting_special_firework_rocket"=>("minecraft:crafting",Some(RecipeRule::FireworkRocket{shell:ing("shell")?,fuel:ing("fuel")?,star:ing("star")?,result:tmpl()?})),
 "minecraft:crafting_special_firework_star"=>{let shapes=v["shapes"].as_object().ok_or("invalid shape map")?.iter().map(|(name,data)|{let shape=FireworkShape::from_name(name);if shape.name()!=name{return Err("unknown shape name".into());}Ok(FireworkShapeIngredient::new(shape,ingredient(data,items)?))}).collect::<Result<Vec<_>,String>>()?;("minecraft:crafting",Some(RecipeRule::FireworkStar{dye:ing("dye")?,fuel:ing("fuel")?,trail:ing("trail")?,twinkle:ing("twinkle")?,shapes,result:tmpl()?}))},
 "minecraft:crafting_special_firework_star_fade"=>("minecraft:crafting",Some(RecipeRule::FireworkStarFade{dye:ing("dye")?,target:ing("target")?,result:tmpl()?})),
 "minecraft:crafting_special_mapextending"=>("minecraft:crafting",Some(RecipeRule::MapExtending{map:ing("map")?,material:ing("material")?,result:tmpl()?})),
 "minecraft:crafting_decorated_pot"=>("minecraft:crafting",Some(RecipeRule::DecoratedPot{back:ing("back")?,left:ing("left")?,right:ing("right")?,front:ing("front")?,result:tmpl()?})),
 "minecraft:crafting_special_repairitem"=>("minecraft:crafting",Some(RecipeRule::RepairItem)),
 "minecraft:brewing"=>{brewing(name,v,items,host)?;("minecraft:brewing",None)},
 _=>return Ok(None)
 };
 let mut r=Recipe::new(recipe_sources::recipe_id(name),reported,Arc::new(v.clone()));r.group=v["group"].as_str().unwrap_or("").to_owned();r.rule=rule;Ok(Some(r))
}
