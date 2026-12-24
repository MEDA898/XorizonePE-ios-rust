//! Canonical data-read projection only. Does not publish Host::recipes_of_type:
//! the SDK contract requires an active world and a complete actual RecipeManager.
//! Every projected Recipe keeps the exact selected/filtered JSON; unsupported
//! serializers/predicates do not get fake empty or approximate recipe rows.
mod dynamic;
use pe_items::{items::Items, recipe_sources};
use pe_world::loot::{PackOverlay,recipe_result_id};
use sdk_api::{Host,Identifier,Ingredient,ItemStack,Recipe,RecipeRule};
use serde_json::Value;
use std::{collections::{BTreeMap,BTreeSet},path::Path,sync::Arc};

#[derive(Debug)]
pub struct Refused {pub id:String,pub kind:String,pub reason:String}
pub struct Projection {pub by_type:BTreeMap<String,Vec<Recipe>>,pub refused:Vec<Refused>,pub source_count:usize}
impl Projection{
    pub fn count(&self)->usize { self.by_type.values().map(Vec::len).sum() }
    /// A diagnostic partial projection is never published as the in-force
    /// table. Active Game / world scope is an additional separate requirement.
    pub fn all_source_rows_projected(&self)->bool { self.refused.is_empty() && self.count()==self.source_count }
}
fn ingredient(v:&Value,items:&Items)->Result<Ingredient,String>{
    let strings=match v {Value::String(s)=>vec![s.as_str()],Value::Array(a)=>a.iter().map(|x|x.as_str().ok_or("non-string ingredient alternatives/predicate")).collect::<Result<Vec<_>,_>>()?,_=>return Err("unsupported custom or structured ingredient predicate".into())};
    let mut order=Vec::new();let mut seen=BTreeSet::new();
    for id in strings {
        if let Some(tag)=id.strip_prefix('#') {
            let members=items.item_tag_order.get(tag).ok_or_else(||format!("unknown actual tag {tag}"))?;
            let set=items.item_tags.get(tag).ok_or_else(||format!("tag membership unavailable {tag}"))?;
            if members.iter().collect::<BTreeSet<_>>()!=set.iter().collect::<BTreeSet<_>>() {return Err(format!("tag order differs from actual membership {tag}"));}
            for id in members {if items.get(id).is_none(){return Err(format!("unknown tag item {id}"));}if seen.insert(id.clone()){order.push(id.clone());}}
        }else{
            if items.get(id).is_none(){return Err(format!("unknown old registry item {id}"));}
            if seen.insert(id.to_owned()){order.push(id.to_owned());}
        }
    }
    if order.is_empty(){return Err("empty ingredient not accepted by pinned crafting parser".into());}
    Ok(Ingredient::of(order))
}
fn result(v:&Value,host:&dyn Host)->Result<ItemStack,String>{
    let id=recipe_result_id(v).ok_or("result has no actual item id")?;
    if id=="minecraft:air"{return Err("empty result".into());}
    let id=Identifier::parse(id).map_err(|_|"invalid result identifier")?;
    let key=host.item_key(&id).ok_or("result unknown in actual old registry")?;
    let count=match v.get("count"){None=>1,Some(n)=>n.as_u64().filter(|n|(1..=99).contains(n)).ok_or("invalid result count")? as u32};
    let mut stack=ItemStack::new(key,count).ok_or("invalid SDK stack")?;
    if let Some(c)=v.get("components") {
        let fields=c.as_object().ok_or("components must be object")?;
        let patch=sdk_core::json_nbt::json_to_compound(fields).map_err(|e|format!("canonical SDK component JSON refused: {e:?}"))?;
        // Official strict codec. The typed snapshot is read-only and no stack
        // enters inventories or crosses a game mutation boundary here.
        stack.set_components(patch).map_err(|e|format!("typed result components refused: {e:?}"))?;
    }
    Ok(stack)
}
fn project(name:&str,v:Value,items:&Items,host:&dyn Host)->Result<Recipe,String>{
    if let Some(r)=dynamic::project_dynamic(name,&v,items,host)? {return Ok(r);}
    let kind=v["type"].as_str().ok_or("missing recipe serializer")?;
    let reported=match kind {"minecraft:crafting_shaped"|"minecraft:crafting_shapeless"=>"minecraft:crafting","minecraft:smelting"|"minecraft:blasting"|"minecraft:smoking"|"minecraft:campfire_cooking"|"minecraft:stonecutting"=>kind,_=>return Err("serializer needs canonical dynamic/custom rule or independent station service".into())};
    let mut r=Recipe::new(recipe_sources::recipe_id(name),reported,Arc::new(v.clone()));
    r.group=v["group"].as_str().unwrap_or("").to_owned();
    match kind{
        "minecraft:crafting_shaped"=>{
            let pattern=v["pattern"].as_array().ok_or("missing shaped pattern")?;
            let key=v["key"].as_object().ok_or("missing shaped key")?;
            if pattern.is_empty()||pattern.len()>3 {return Err("unsupported pattern dimensions".into());}
            let mut width=None;let mut used=BTreeSet::new();
            // Old shrink removes only empty borders; nonempty flattened cell
            // order is identical. Validate full rectangular vanilla input.
            for row in pattern {
                let row=row.as_str().ok_or("non-string row")?;
                let n=row.chars().count();if n==0||n>3||width.is_some_and(|x|x!=n){return Err("ragged/invalid shape".into());}width=Some(n);
                for c in row.chars(){if c!=' ' {let c=c.to_string();used.insert(c.clone());r.ingredients.push(ingredient(key.get(&c).ok_or("pattern symbol missing")?,items)?);}}
            }
            if used.is_empty()||key.keys().any(|k|!used.contains(k)){return Err("empty/unused pattern symbols".into());}
            r.results.push(result(&v["result"],host)?);
        }
        "minecraft:crafting_shapeless"=>{
            let a=v["ingredients"].as_array().ok_or("missing shapeless ingredients")?;
            if a.is_empty()||a.len()>9{return Err("invalid shapeless size".into());}
            r.ingredients=a.iter().map(|x|ingredient(x,items)).collect::<Result<_,_>>()?;
            r.results.push(result(&v["result"],host)?);
        }
        "minecraft:stonecutting"=>{
            // Old station service creates a fixed result and ordered ingredient;
            // SDK puts these in the typed rule, not both lists.
            if v["result"].get("components").is_some(){return Err("old station result does not preserve component patch".into());}
            r.rule=Some(RecipeRule::Stonecutting{input:ingredient(&v["ingredient"],items)?,result:result(&v["result"],host)?});
        }
        _=>{
            r.ingredients.push(ingredient(&v["ingredient"],items)?);r.results.push(result(&v["result"],host)?);
            let time=match v.get("cookingtime"){None=>200,Some(x)=>x.as_u64().and_then(|n|u32::try_from(n).ok()).ok_or("invalid cookingtime")?};
            let experience=match v.get("experience"){None=>0.0,Some(x)=>x.as_f64().filter(|n|n.is_finite()&&*n>=0.0&&*n<=f32::MAX as f64).ok_or("invalid experience")? as f32};
            r.cooking_time=Some(time);r.experience=Some(experience);
        }
    }
    Ok(r)
}
pub fn from_actual_sources(root:&Path,items:&Items,host:&dyn Host,overlay:&PackOverlay)->Result<Projection,String>{
    let source=recipe_sources::sources(root,overlay).map_err(|e|format!("actual old source merger: {e}"))?;
    let mut out=Projection{by_type:BTreeMap::new(),refused:vec![],source_count:source.len()};let mut seen=BTreeSet::new();
    for(name,v)in source {
        let id=recipe_sources::recipe_id(&name);if !seen.insert(id.clone()){return Err(format!("duplicate merged recipe {id}"));}
        let kind=v["type"].as_str().unwrap_or("").to_owned();
        match project(&name,v,items,host){Ok(r)=>out.by_type.entry(r.kind.clone()).or_default().push(r),Err(reason)=>out.refused.push(Refused{id,kind,reason})}
    }
    if out.count()+out.refused.len()!=out.source_count{return Err("recipe accounting mismatch".into());}
    Ok(out)
}

#[cfg(feature="world-wire")]
pub mod world_wire;
#[cfg(feature="world-wire")]
pub mod screen_wire;
// Own test fixtures only. The CI lab generates this file exclusively from
// inspected official-builder artifacts, before compiling the optional world
// probe. No fallback to runtime-provided digests or published package pins.
#[cfg(feature="world-wire")]
pub(crate) mod local_fixture_pins {
    include!(concat!(env!("CARGO_MANIFEST_DIR"), "/src/local_fixture_pins.generated.rs"));
}

