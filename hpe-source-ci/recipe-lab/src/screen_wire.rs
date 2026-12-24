//! Real stock screen event laboratory; the old Game calls these functions only
//! from its native screen callback with an actual screen and HUD batch.
//! No fake screen, menu/title, arbitrary host services or guest mutation.
pub use sdk_api as api;
use super::*;
use hpe_compat_host_probe::CatalogHost;
use pe_protocol::registry::Builtin;
use sdk_api::{ClientHost,DrawContext,ScreenView,PackageInfo,PackageKind,Side,EnchantmentInfo,ItemKey,PackType};
use sdk_api::prelude::*;
use sdk_package::{index::{self,Index},manifest::Package,mod_list::{self,ModList},selection::{LaunchArguments,ModSelectionContext}};
use sdk_wasm::{HpeHostAccess,HpeRegistryPin};
use sha2::{Digest,Sha256};
use std::{collections::HashMap,io::Read,path::PathBuf,sync::OnceLock,time::Instant};
pub type OldStack=pe_items::items::ItemStack;
type Tables=BTreeMap<String,Vec<String>>;
const MAX_LAB_ASSET:u64=4*1024*1024;
const MAX_LAB_ASSETS:u64=16*1024*1024;

/// No pack reload or external world in this local lab. The exact independently
/// verified installed HMOD's selected assets are read into memory once, before
/// the first hook, over the genuine old base resource root. No audio, opaque
/// bundles, private files, networking, or guest-supplied filesystem paths.
struct SelectedAssets{base:PathBuf,own:BTreeMap<String,Vec<u8>>,english:BTreeMap<String,String>}
fn allowed_asset(name:&str)->bool{
 name.starts_with("assets/")&&sdk_package::content::check_path(name).is_ok()&&
 matches!(Path::new(name).extension().and_then(|x|x.to_str()),Some("json"|"png"|"mcmeta"|"txt"|"properties"|"glsl"|"vsh"|"fsh"))
}
impl SelectedAssets{
 fn load(root:&Path,installed:&Path,pkg:&sdk_package::Manifest)->Result<Self,String>{
  let base=root.canonicalize().map_err(|e|e.to_string())?;
  let content=sdk_package::Content::read(installed,pkg)?;
  // Never materialize or execute the package's source, data or opaque files.
  let mut own=BTreeMap::new();let mut english=BTreeMap::new();let mut total=0u64;let mut reader=content.reader()?;
  for name in content.files.iter().filter(|n|allowed_asset(n)){
   let bytes=reader.read(name)?;
   if bytes.len() as u64>MAX_LAB_ASSET{return Err("local selected asset exceeds bound".into());}
   total=total.checked_add(bytes.len() as u64).ok_or("local assets overflow")?;
   if total>MAX_LAB_ASSETS{return Err("local selected asset aggregate exceeds bound".into());}
   if name.ends_with("/lang/en_us.json"){let lang:BTreeMap<String,String>=serde_json::from_slice(&bytes).map_err(|e|e.to_string())?;english.extend(lang);}
   own.insert(name.clone(),bytes);
  }
  println!("HPE_SCREEN_ASSET_SNAPSHOT files={} bytes={total}",own.len());
  Ok(Self{base,own,english})
 }
 fn resource(&self,kind:PackType,id:&Identifier)->Option<Vec<u8>>{
  if kind!=PackType::ClientResources{return None;}
  let name=format!("assets/{}/{}",id.namespace(),id.path());
  if !allowed_asset(&name){return None;}
  if let Some(b)=self.own.get(&name){return Some(b.clone());}
  // Resource stack of this fresh baseline world has no selected external
  // overrides. Refuse out-of-root/symlink/non-regular/oversize files.
  let p=self.base.join(&name);
  let canon=p.canonicalize().ok()?;
  if !canon.starts_with(&self.base)||canon!=p{return None;}
  let stat=std::fs::symlink_metadata(&p).ok()?;
  if !stat.is_file()||stat.len()>MAX_LAB_ASSET{return None;}
  let mut bytes=Vec::new();std::fs::File::open(canon).ok()?.take(MAX_LAB_ASSET+1).read_to_end(&mut bytes).ok()?;
  (bytes.len() as u64<=MAX_LAB_ASSET).then_some(bytes)
 }
}

/// Exactly the old and SDK NBT codecs, never transmuted types or protocol ids.
/// No game writes: conversion is for inspecting/drawing a detached value.
fn from_old_stack(host:&dyn Host,old:&OldStack)->Option<ItemStack>{
 let tag=pe_items::item_nbt::item_to_nbt(old);
 let bytes=pe_world::nbt::write_network(&tag,pe_world::nbt::Limits::default()).ok()?;
 let (tag,used)=sdk_core::nbt::read_network(&bytes,sdk_core::nbt::Limits::default()).ok()?;
 if used!=bytes.len(){return None;}
 let sdk_core::nbt::Tag::Compound(c)=tag else{return None;};
 ItemStack::from_nbt(host,&c)
}
pub fn old_draw_stack(items:&Items,stack:&ItemStack)->Option<OldStack>{
 use sdk_core::nbt::{Tag,JavaString};
 let id=sdk_api::__private::item_key_id(stack.item())?;
 if id=="minecraft:air"||items.get(id).is_none(){return None;}
 if stack.components().is_none()&&stack.damage_component().is_none(){return Some(OldStack::new(id,stack.count()));}
 // Preserve actual component patch and damage. An old codec that loses a
 // component refuses this detached draw/read rather than dropping it.
 let mut patch=stack.components().map(|p|p.as_nbt().clone()).unwrap_or_default();
 if let Some(damage)=stack.damage_component(){
  patch.insert(JavaString::from("minecraft:damage"),Tag::Int(i32::try_from(damage).ok()?));
 }
 let mut entries=vec![("id",Tag::String(id.into())),("count",Tag::Int(1))];
 if !patch.is_empty(){entries.push(("components",Tag::Compound(patch)));}
 let tag=Tag::compound(entries);
 let bytes=sdk_core::nbt::write_network(&tag,sdk_core::nbt::Limits::default()).ok()?;
 let (tag,used)=pe_world::nbt::read_network(&bytes,pe_world::nbt::Limits::default()).ok()?;
 if used!=bytes.len(){return None;}
 let mut old=pe_items::item_nbt::item_from_nbt(&tag)?;
 if &*old.item!=id{return None;}
 if pe_items::item_nbt::item_to_nbt(&old).get("components")!=tag.get("components"){return None;}
 old.count=stack.count();
 Some(old)
}
pub fn item_id(key:ItemKey)->Option<&'static str>{sdk_api::__private::item_key_id(key)}

/// Frame-borrowed actual game services. Its clock and hover/translation reads
/// are delegated back to the real old Game, not a synthetic client.
pub struct LiveScreenServices<'a>{
 pub items:&'a Items,
 pub hover_name:&'a dyn Fn(&OldStack)->String,
 pub translate:&'a dyn Fn(&str)->Option<String>,
 pub millis:&'a dyn Fn()->u64,
}
const JEI_SHA:&str="30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f";
const STD_SHA:&str="3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc";
/// Immutable actual registration snapshot, built only after the SDK resolves
/// every old item in its genuine registration order. Never cast protocol IDs.
struct ItemMeta{id:String,plain_name:Option<String>,max_stack:u32,max_damage:u32}
struct ItemIndex{by_key:HashMap<ItemKey,ItemMeta>,by_id:BTreeMap<Identifier,ItemKey>,keys:Vec<ItemKey>}
impl ItemIndex{
 fn load(items:&Items,mut plain_names:BTreeMap<String,String>)->Result<Self,String>{
  let keys=sdk_api::__private::item_keys();
  if keys.len()!=items.registry_order.len(){return Err("actual SDK item registry length differs".into());}
  let mut by_key=HashMap::with_capacity(keys.len());let mut by_id=BTreeMap::new();
  for (key,id) in keys.iter().copied().zip(&items.registry_order){
   let id:&str=id;
   let identifier=Identifier::parse(id).map_err(|_|"invalid old item registry identifier")?;
   if sdk_api::__private::item_key_id(key)!=Some(id)||sdk_api::__private::item_key_by_identifier(&identifier)!=Some(key){return Err("actual SDK item registry order differs".into());}
   let info=items.get(id).ok_or("missing actual old item")?;
   let plain_name=if id=="minecraft:air"{None}else{Some(plain_names.remove(id).ok_or("actual old item hover-name snapshot incomplete")?)};
   if by_id.insert(identifier,key).is_some()||by_key.insert(key,ItemMeta{id:id.to_owned(),plain_name,max_stack:info.max_stack,max_damage:info.max_damage}).is_some(){return Err("duplicate actual item identity".into());}
  }
  if !plain_names.is_empty(){return Err("actual old hover-name snapshot has extra items".into());}
  Ok(Self{by_key,by_id,keys})
 }
}
type TypedRegistries=BTreeMap<String,Option<Vec<Identifier>>>;
fn registry_index(tables:Tables)->TypedRegistries{
 tables.into_iter().map(|(registry,names)|{
  let mut seen=BTreeSet::new();
  let typed=names.into_iter().filter(|id|!id.is_empty()&&seen.insert(id.clone())).map(|id|Identifier::parse(&id).ok()).collect::<Option<Vec<_>>>();
  (registry,typed)
 }).collect()
}
struct Session{
 access:HpeHostAccess,allowed:BTreeSet<String>,id:String,jei:bool,
 _private:tempfile::TempDir, assets:SelectedAssets,
 registries:TypedRegistries,enchantments:Vec<EnchantmentInfo>,recipes:BTreeMap<String,Arc<[Recipe]>>,recipe_types:Arc<[String]>,item_index:ItemIndex,
}
static SESSION:OnceLock<Session>=OnceLock::new();
struct ScreenReadOnlyHost<'a>{live:&'a LiveScreenServices<'a>,session:&'static Session}
impl ItemsHost for ScreenReadOnlyHost<'_>{
 fn item_key(&self,id:&Identifier)->Option<ItemKey>{self.session.item_index.by_id.get(id).copied()}
 fn max_stack_size(&self,k:ItemKey)->Option<u32>{self.session.item_index.by_key.get(&k).map(|m|m.max_stack)}
 fn max_damage(&self,k:ItemKey)->Option<u32>{self.session.item_index.by_key.get(&k).map(|m|m.max_damage)}
 fn item_from_snbt(&self,snbt:&str)->Option<ItemStack>{
  if snbt.len()>2*1024*1024{return None;}
  let (tag,end)=pe_world::nbt::parse_snbt(snbt).ok()?;
  if !snbt.as_bytes().get(end..)?.iter().all(u8::is_ascii_whitespace){return None;}
  if let Some(count)=tag.get("count")&&pe_client_core::nbt_value::number(Some(count)).is_none_or(|n|!(1..=99).contains(&n)){return None;}
  // Old ItemStack.CODEC handles bare ids, canonical components and air.
  let old=pe_items::item_nbt::item_from_nbt(&tag)?;
  self.live.items.get(&old.item)?;
  from_old_stack(self,&old)
 }
}
impl KeysHost for ScreenReadOnlyHost<'_>{
 fn item_keys(&self)->Vec<ItemKey>{self.session.item_index.keys.clone()}
 fn registry_entries(&self,registry:&str)->Option<Vec<Identifier>>{self.session.registries.get(registry)?.clone()}
}
impl KeysBackend for ScreenReadOnlyHost<'_>{
 fn item_key_id(&self,k:ItemKey)->String{self.session.item_index.by_key.get(&k).expect("SDK validated item key").id.clone()}
}
sdk_api::impl_backend_areas!(ScreenReadOnlyHost<'_>,except(keys));
impl sdk_api::Backend for ScreenReadOnlyHost<'_>{}
impl ResourcesHost for ScreenReadOnlyHost<'_>{fn resource(&self,kind:PackType,id:&Identifier)->Option<Vec<u8>>{self.session.assets.resource(kind,id)}}
impl RecipesHost for ScreenReadOnlyHost<'_>{
 fn recipe_types(&self)->Arc<[String]>{self.session.recipe_types.clone()}
 fn recipes_of_type(&self,kind:&str)->Arc<[Recipe]>{self.session.recipes.get(kind).cloned().unwrap_or_default()}
}
impl ItemsClientHost for ScreenReadOnlyHost<'_>{
 fn enchantments(&self)->Vec<EnchantmentInfo>{self.session.enchantments.clone()}
 fn hover_name(&self,stack:&ItemStack)->String{
  if stack.components().is_none()&&stack.damage_component().is_none(){
   if let Some(name)=self.session.item_index.by_key.get(&stack.item()).and_then(|m|m.plain_name.as_ref()){return name.clone();}
  }
  old_draw_stack(self.live.items,stack).map(|old|(self.live.hover_name)(&old)).unwrap_or_default()
 }
}
impl ClientInputClientHost for ScreenReadOnlyHost<'_>{fn millis(&self)->u64{(self.live.millis)()}}
impl ConfigClientHost for ScreenReadOnlyHost<'_>{
 fn translate(&self,key:&str)->Option<String>{(self.live.translate)(key).or_else(||self.session.assets.english.get(key).cloned())}
}
sdk_api::impl_host_areas!(ScreenReadOnlyHost<'_>,except(items,keys,resources,recipes));
sdk_api::impl_client_host_areas!(ScreenReadOnlyHost<'_>,except(items,client_input,config));
impl Host for ScreenReadOnlyHost<'_>{fn backend(&self)->Option<sdk_api::BackendRef<'_>>{Some(sdk_api::__private::backend_ref(self))}}
impl ClientHost for ScreenReadOnlyHost<'_>{}
const READ_ONLY_IMPORTS:&[&str]=&[
 "DrawContext::size","DrawContext::fill","DrawContext::text","DrawContext::push_clip","DrawContext::pop_clip","DrawContext::text_width","DrawContext::item","DrawContext::item_stack",
 "Host::item_key","Host::item_keys","Host::max_stack_size","Host::max_damage","Host::item_from_snbt","Backend::item_key_id","Host::registry_entries","Host::resource","Host::recipe_types","Host::recipes_of_type",
 "ClientHost::enchantments","ClientHost::hover_name","ClientHost::millis","ClientHost::translate",
 // Real, declarative registrar only; no commands/give/payload send, mutable
 // settings, clipboard, private data files or world writes are implemented.
 "Registrar::add_typed_payload","Registrar::register_key_mapping","Registrar::register_setting",
];
pub fn initialized()->bool{SESSION.get().is_some()}
pub fn local_fixture()->bool{SESSION.get().is_some_and(|s|!s.jei)}
pub fn prepare_real_screen(root:&Path,items:&Items,fixture:&Path,std_path:&Path,jei_registry:Option<&Path>,live_registries:Option<Tables>,enchantments:Vec<EnchantmentInfo>,plain_names:BTreeMap<String,String>,evidence:super::world_wire::LiveEvidence)->Result<(),String>{
 if initialized(){return Err("screen lab already initialized".into());}
 let is_jei=jei_registry.is_some();let sha=if is_jei{JEI_SHA}else{crate::local_fixture_pins::SCREEN_SHA};
 let fail=|e:std::io::Error|e.to_string();let bytes=std::fs::read(fixture).map_err(fail)?;if format!("{:x}",Sha256::digest(&bytes))!=sha{return Err("screen fixture hash mismatch".into());}let std=std::fs::read(std_path).map_err(fail)?;
 let pkg=Package::read(fixture).map_err(|e|format!("{e}"))?.manifest;
 if is_jei {
  if pkg.id!="jei_horizon"||pkg.version!="0.4.9"{return Err("wrong published JEI".into());}
  let registry:Value=serde_json::from_slice(&std::fs::read(jei_registry.unwrap()).map_err(fail)?).map_err(|e|e.to_string())?;
  let mut project=registry["projects"].as_array().and_then(|a|a.iter().find(|p|p["id"]=="jei_horizon")).ok_or("JEI registry entry missing")?.clone();
  project["versions"]=serde_json::json!([project["versions"].as_array().and_then(|a|a.iter().find(|v|v["version"]=="0.4.9"&&v["file"]["sha256"]==JEI_SHA)).ok_or("exact official JEI pin missing")?]);
  let idx=Index::parse(&serde_json::json!({"schema":1,"generated":registry["generated"],"revoked":registry["revoked"],"projects":[project]}).to_string()).map_err(|e|format!("{e}"))?;let verified_project=idx.projects.first().ok_or("official SDK rejected pinned JEI project")?;let verified_version=verified_project.versions.first().ok_or("official SDK rejected pinned JEI version")?;if verified_project.id!="jei_horizon"||verified_version.version!="0.4.9"||verified_version.file.sha256!=JEI_SHA{return Err("official SDK registry identity mismatch".into());}index::check_file(&idx,verified_project,verified_version,fixture).map_err(|e|format!("{e}"))?;
 }else if pkg.id!="hpe_registry_probe"||pkg.version!="0.1.0"{return Err("wrong local screen fixture".into());}
 // Run the same bound-import path through actual Wasmtime host functions:
 // an unknown attempted service is denied before its absent frame, and
 // an allowed one still cannot bypass SDK frame validation.
 sdk_api::__private::initialize().map_err(str::to_owned)?;
 sdk_wasm::hpe_named_gate_probe()?;
 println!("HPE_BOUND_ACCESS_GATE_VERIFIED");
 let temp=tempfile::tempdir().map_err(fail)?;let private=temp.path();let dir=private.join(mod_list::DIR);std::fs::create_dir(&dir).map_err(fail)?;let installed=dir.join(format!("horizon-{}.hmod",pkg.id));std::fs::copy(fixture,&installed).map_err(fail)?;
 let assets=SelectedAssets::load(root,&installed,&pkg)?;
 let mut list=ModList::load(private);list.enabled.insert(pkg.id.clone());list.save(private);
 let launch=LaunchArguments{context:ModSelectionContext{game_dir:private.to_path_buf(),home:private.to_path_buf(),dev_mods:vec![]},rest:vec![]};let pin=BTreeMap::from([(pkg.id.clone(),HpeRegistryPin{version:pkg.version.clone(),sha256:sha.into()})]);
 // Same service allowlist for every installed guest in the experiment.
 // The existing capability/phase/ABI checks still run inside the SDK.
 let allowed:BTreeSet<String>=READ_ONLY_IMPORTS.iter().map(|s|(*s).to_owned()).collect();
 let access=HpeHostAccess::only(allowed.iter().cloned());
 let (mut loaded,_)=sdk_wasm::hpe_load_mobile_installed(&launch,private,&std,STD_SHA,&pin,access.clone())?;if !loaded.refused.is_empty()||loaded.mods.len()!=1{return Err(format!("screen module refused {:?}",loaded.refused));}
 let info=PackageInfo::new(pkg.id.clone(),pkg.version.clone(),PackageKind::Code,if is_jei{Side::Both}else{Side::Client},std::iter::once(pkg.id.clone()).chain(pkg.namespaces.iter().cloned()).collect(),vec![]);loaded.initialize(&[info.clone()]).map_err(|e|format!("{e:?}"))?;sdk_api::__private::install(std::mem::take(&mut loaded.mods).into());sdk_api::__private::install_packages(&[info],&[]);
 let builtin=Builtin::load(&root.join("registries.json")).map_err(|e|format!("{e}"))?;let builtin_tables:Tables=builtin.registries.into_iter().map(|(name,ids)|(name,ids.names)).collect();let registries=live_registries.unwrap_or_else(||builtin_tables.clone());
 use std::os::unix::ffi::OsStrExt;sdk_api::__private::install_registration_data(sdk_api::__private::RegistrationData::new(builtin_tables,BTreeMap::new(),sdk_api::InstanceDirectory::Unix(private.as_os_str().as_bytes().to_vec()),sdk_api::RuntimeEnvironment::new(sdk_api::Dist::Client,"26.3".into(),"HPE actual old client screen probe".into(),true)));
 let rules:Vec<_>=pe_client_core::gamerules::available_rules(false).collect();let category=|id:&str|rules.iter().any(|r|r.category==id.strip_prefix("minecraft:").unwrap_or(id));let position=|id:&str|rules.iter().position(|r|r.name==id.strip_prefix("minecraft:").unwrap_or(id)).and_then(|i|u32::try_from(i).ok());let schema=sdk_api::__private::RuleSchema{category:&category,position:&position,rule_count:rules.len().try_into().map_err(|_|"too many actual rules")?};sdk_api::__private::install_parts(sdk_api::__private::mods(),&schema,|_|false).map_err(|e|format!("{e:?}"))?;
 // Cache genuine active client recipe data BEFORE inventory opens; exact
 // live table equality is mandatory. The ordinary guest decode budget and
 // ABI remain unchanged. No artificial load/reload event is dispatched.
 let catalog=CatalogHost::from_completed_old_catalog(items)?;
 let name_count=plain_names.len();
 let item_index=ItemIndex::load(items,plain_names)?;
 let registries=registry_index(registries);
 let p=from_actual_sources(root,items,&catalog,&PackOverlay::NONE)?;
 super::world_wire::verify_actual_tables(&p,&evidence)?;
 let recipes:BTreeMap<String,Arc<[Recipe]>>=p.by_type.into_iter().map(|(k,v)|(k,v.into())).collect();
 let recipe_types:Arc<[String]>=recipes.keys().cloned().collect::<Vec<_>>().into();
 println!("HPE_SCREEN_LIVE_SNAPSHOT registries={} enchantments={} recipes={} names={}",registries.len(),enchantments.len(),recipes.values().map(|v|v.len()).sum::<usize>(),name_count);
 println!("HPE_ITEM_INDEX_VERIFIED keys={} names={} registries={}",item_index.keys.len(),name_count,registries.len());
 SESSION.set(Session{access,allowed,id:pkg.id,jei:is_jei,_private:temp,assets,registries,enchantments,recipes,recipe_types,item_index}).map_err(|_|"screen session already set".to_owned())?;Ok(())
}
fn screen(name:&ScreenView<'_>)->Result<(),String>{
 if !matches!(name.id,"inventory"|"creative")||name.title.is_some()||name.menu.is_some(){return Err("only actual own inventory/creative with no typed menu/title in this lab".into());}Ok(())
}
fn audited(live:&LiveScreenServices<'_>,hook:&str,call:impl FnOnce(&dyn ClientHost))->Result<(),String>{
 let s=SESSION.get().ok_or("screen lab not initialized")?;
 let host=ScreenReadOnlyHost{live,session:s};
 let _phase=sdk_api::__private::PhaseOwner::scope(sdk_api::__private::ModPhase::World);
 let before=s.access.observed();let start=Instant::now();
 call(&host);
 let us=start.elapsed().as_micros();let after=s.access.observed();let refusal=sdk_wasm::refusal(&s.id);
 let count=after.iter().map(|(k,v)|v.saturating_sub(before.get(k).copied().unwrap_or(0))).sum::<u64>();
 for (key,n) in after.iter().map(|(k,v)|(k,v.saturating_sub(before.get(k).copied().unwrap_or(0)))).filter(|(_,n)|*n>0).take(64){println!("HPE_SDK_HOOK_CALL hook={hook} service={key} count={n}");}
 let denied=after.iter().find(|(k,v)|!s.allowed.contains(*k)&&**v>before.get(*k).copied().unwrap_or(0)).map(|(k,_)|k.as_str()).unwrap_or("none");
 // The allowlist is from the generated SDK import identities, never guest
 // log text. The runner independently restricts public diagnostic labels.
 println!("HPE_SDK_HOOK_STATS hook={hook} result={} elapsed_us={us} calls={count} unsupported={denied}",if refusal.is_some(){"stopped"}else{"completed"});
 if refusal.is_some()||denied!="none"{return Err(format!("actual SDK {hook} stopped: {refusal:?}; unsupported {denied}"));}
 Ok(())
}
pub fn real_screen_foreground(live:&LiveScreenServices<'_>,draw:&mut dyn DrawContext,view:&ScreenView<'_>)->Result<(),String>{
 screen(view)?;audited(live,"foreground",|host|sdk_api::dispatch_screen_render_foreground(host,draw,view))
}
pub fn real_screen_post(live:&LiveScreenServices<'_>,draw:&mut dyn DrawContext,view:&ScreenView<'_>)->Result<(),String>{
 screen(view)?;audited(live,"post",|host|sdk_api::dispatch_screen_render_post(host,draw,view))
}
pub fn real_screen_closing(live:&LiveScreenServices<'_>,view:&ScreenView<'_>)->Result<(),String>{
 screen(view)?;audited(live,"closing",|host|sdk_api::dispatch_screen_closing(host,view))?;
 println!("Actual native screen_closing dispatched id={} SDK guest no refusal",view.id);Ok(())
}
