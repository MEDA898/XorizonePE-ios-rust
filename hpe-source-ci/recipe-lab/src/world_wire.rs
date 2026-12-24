//! Isolated old Game proof boundary. This function is called only from the
//! headless real Game's active local client world; it refuses incomplete or
//! different live tables before any guest is installed. No other game services
//! are enabled. Do not treat this laboratory as a production renderer/loader.
use super::*;
use hpe_compat_host_probe::CatalogHost;
use pe_protocol::registry::Builtin;
use sdk_api::{ClientHost,PackageInfo,PackageKind,Side};
use sdk_api::prelude::*;
use sdk_package::{manifest::Package,mod_list::{self,ModList},selection::{LaunchArguments,ModSelectionContext}};
use sdk_wasm::{HpeHostAccess,HpeRegistryPin};
use sha2::{Digest,Sha256};
const FIXTURE_SHA:&str="e6f2fc717cf933e617e41ca4e4f20afa0be7621490227e15c5ceba2d15ecca30";
const SMALL_FIXTURE_SHA:&str="daf90d68cdeb68aec03c43eb3a19e147167260bd6e509b86e2e7b732925c4813";
const STD_SHA:&str="3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc";
/// Actual rows read from old Game's live table: no constructors for a world,
/// no invented data. Game owns lifecycle and excludes packs/sync in this test.
#[derive(Debug,Default)]
pub struct LiveEvidence {pub ids:BTreeMap<String,BTreeSet<String>>,pub static_rows:BTreeMap<String,LiveStatic>}
#[derive(Debug)]
pub struct LiveStatic {pub ingredients:Vec<Vec<String>>,pub result_id:String,pub result_count:u32}
impl LiveEvidence{
 pub fn add_id(&mut self,kind:&str,id:&str)->Result<(),String>{if !self.ids.entry(kind.to_owned()).or_default().insert(recipe_sources::recipe_id(id)){return Err(format!("duplicate live Game recipe {id}"));}Ok(())}
 pub fn add_static(&mut self,kind:&str,id:&str,row:LiveStatic)->Result<(),String>{self.add_id(kind,id)?;if self.static_rows.insert(recipe_sources::recipe_id(id),row).is_some(){return Err(format!("duplicate live static {id}"));}Ok(())}
}
struct RealWorldRecipeHost<'a>{catalog:CatalogHost<'a>,recipes:BTreeMap<String,Arc<[Recipe]>>}
impl ItemsHost for RealWorldRecipeHost<'_>{fn item_key(&self,id:&Identifier)->Option<sdk_api::ItemKey>{self.catalog.item_key(id)}}
impl RecipesHost for RealWorldRecipeHost<'_>{fn recipe_types(&self)->Arc<[String]>{self.recipes.keys().cloned().collect::<Vec<_>>().into()}fn recipes_of_type(&self,kind:&str)->Arc<[Recipe]>{self.recipes.get(kind).cloned().unwrap_or_default()}}
macro_rules! unsupported{($($a:ident),* $(,)?)=>{$(impl $a for RealWorldRecipeHost<'_>{})*};}
unsupported!(BlockEntitiesHost,BlockStatesHost,ClientViewHost,ConfigHost,DiagnosticsHost,EntitiesHost,FluidsHost,ItemEntitiesHost,KeysHost,LevelsHost,LivingHost,MathHost,MobsHost,ModStateHost,PayloadTokensHost,PlayersHost,RecipePropertiesHost,ResourcesHost,TagsHost,TextHost,ClientInputClientHost,ClientNarratorClientHost,ClientOptionsClientHost,ClientRenderClientHost,ClientTextClientHost,ClientViewClientHost,ConfigClientHost,DrawClientHost,EffectsClientHost,ExportClientHost,HudLayersClientHost,ItemParticlesClientHost,ItemsClientHost,MenusClientHost,MerchantsClientHost,NetworkClientHost,PayloadsClientHost,PlayersClientHost,RecipesClientHost,RecordingClientHost,RecordingsClientHost,ReplayClientHost,ScreensClientHost,ServicesClientHost,TitleRequestClientHost,WindowIconClientHost,WorldRequestClientHost);
impl Host for RealWorldRecipeHost<'_>{}impl ClientHost for RealWorldRecipeHost<'_>{}
fn verify_actual_tables(p:&Projection,e:&LiveEvidence)->Result<(),String>{
 if !p.all_source_rows_projected(){return Err("selected source projection refused at least one recipe".into());}
 let ids=p.by_type.iter().map(|(kind,rs)|(kind.clone(),rs.iter().map(|r|r.id.clone()).collect::<BTreeSet<_>>())).collect::<BTreeMap<_,_>>();
 if ids!=e.ids {let differences:Vec<_>=ids.iter().map(|(k,a)|(k,a.len(),e.ids.get(k).map(BTreeSet::len),a.difference(e.ids.get(k).unwrap_or(&BTreeSet::new())).take(4).cloned().collect::<Vec<_>>())).collect();return Err(format!("actual Game table differs from selected projection: {differences:?}"));}
 let mut seen=BTreeSet::new();
 for rs in p.by_type.values(){for r in rs{
    let typed=if let Some(RecipeRule::Stonecutting{input,result})=&r.rule {Some((vec![input.order.clone()],result))}else if let Some(result)=r.results.first(){Some((r.ingredients.iter().map(|i|i.order.clone()).collect::<Vec<_>>(),result))}else{None};
    if let Some((ingredients,result))=typed {
      let old=e.static_rows.get(&r.id).ok_or_else(||format!("live static evidence unavailable {}",r.id))?;
      if ingredients!=old.ingredients||sdk_api::__private::item_key_id(result.item())!=Some(old.result_id.as_str())||result.count()!=old.result_count{return Err(format!("actual Game static recipe fields differ {}",r.id));}seen.insert(r.id.clone());
    }
 }}
 if seen.len()!=e.static_rows.len(){return Err("unmatched live static rows".into());}
 println!("Actual old Game live table evidence matches {} rows and {} static ingredient/result records",p.source_count,seen.len());Ok(())
}
/// Only used by the feature-gated real Game hook after actual world entry.
/// The test wrapper starts the entire headless Game on the SDK guest stack.
pub fn run_in_actual_game(root:&Path,items:&Items,e:LiveEvidence,fixture:&Path,std_path:&Path)->Result<(),String>{
 let small=std::env::var_os("HPE_PROBE_SMALL").as_deref()==Some(std::ffi::OsStr::new("1"));let pin_sha=if small{SMALL_FIXTURE_SHA}else{FIXTURE_SHA};let fail=|e:std::io::Error|e.to_string();let bytes=std::fs::read(fixture).map_err(fail)?;if format!("{:x}",Sha256::digest(&bytes))!=pin_sha{return Err("world fixture hash mismatch".into());}let std=std::fs::read(std_path).map_err(fail)?;
 let pkg=Package::read(fixture).map_err(|e|format!("{e}"))?.manifest;if pkg.id!="hpe_registry_probe"||pkg.version!="0.1.0"{return Err("wrong local fixture".into());}
 sdk_api::__private::initialize().map_err(str::to_owned)?;
 let temp=tempfile::tempdir().map_err(fail)?;let private=temp.path();let dir=private.join(mod_list::DIR);std::fs::create_dir(&dir).map_err(fail)?;std::fs::copy(fixture,dir.join("horizon-hpe_registry_probe.hmod")).map_err(fail)?;
 let mut list=ModList::load(private);list.enabled.insert(pkg.id.clone());list.save(private);
 let launch=LaunchArguments{context:ModSelectionContext{game_dir:private.to_path_buf(),home:private.to_path_buf(),dev_mods:vec![]},rest:vec![]};
 let pin=BTreeMap::from([(pkg.id.clone(),HpeRegistryPin{version:pkg.version.clone(),sha256:pin_sha.into()})]);
 let access=HpeHostAccess::only(["Host::recipe_types","Host::recipes_of_type","Host::item_key"].map(str::to_owned));
 let (mut loaded,_)=sdk_wasm::hpe_load_mobile_installed(&launch,private,&std,STD_SHA,&pin,access.clone())?;
 if !loaded.refused.is_empty()||loaded.mods.len()!=1{return Err(format!("fixture refused {:?}",loaded.refused));}
 let info=PackageInfo::new(pkg.id.clone(),pkg.version.clone(),PackageKind::Code,Side::Client,std::iter::once(pkg.id.clone()).chain(pkg.namespaces.iter().cloned()).collect(),vec![]);
 loaded.initialize(&[info.clone()]).map_err(|e|format!("{e:?}"))?;sdk_api::__private::install(std::mem::take(&mut loaded.mods).into());sdk_api::__private::install_packages(&[info],&[]);
 let builtin=Builtin::load(&root.join("registries.json")).map_err(|e|format!("{e}"))?;let registries=builtin.registries.into_iter().map(|(name,ids)|(name,ids.names)).collect();
 use std::os::unix::ffi::OsStrExt;
 sdk_api::__private::install_registration_data(sdk_api::__private::RegistrationData::new(registries,BTreeMap::new(),sdk_api::InstanceDirectory::Unix(private.as_os_str().as_bytes().to_vec()),sdk_api::RuntimeEnvironment::new(sdk_api::Dist::Client,"26.3".into(),"HPE actual old client world probe".into(),true)));
 let rules:Vec<_>=pe_client_core::gamerules::available_rules(false).collect();let category=|id:&str|rules.iter().any(|r|r.category==id.strip_prefix("minecraft:").unwrap_or(id));let position=|id:&str|rules.iter().position(|r|r.name==id.strip_prefix("minecraft:").unwrap_or(id)).and_then(|i|u32::try_from(i).ok());let schema=sdk_api::__private::RuleSchema{category:&category,position:&position,rule_count:rules.len().try_into().map_err(|_|"too many real rules")?};
 sdk_api::__private::install_parts(sdk_api::__private::mods(),&schema,|_|false).map_err(|e|format!("{e:?}"))?;
 let catalog=CatalogHost::from_completed_old_catalog(items)?;let p=from_actual_sources(root,items,&catalog,&PackOverlay::NONE)?;verify_actual_tables(&p,&e)?;
 let mut host=RealWorldRecipeHost{catalog,recipes:p.by_type.into_iter().map(|(k,v)|(k,v.into())).collect()};
 let _phase=sdk_api::__private::PhaseOwner::scope(sdk_api::__private::ModPhase::World);
 let diagnostic=std::env::var_os("HPE_PROBE_DIAGNOSTIC_LOAD_BUDGET").as_deref()==Some(std::ffi::OsStr::new("1"));
 if small&&diagnostic{return Err("the small ordinary-hook test must keep default budget".into());}
 let started=std::time::Instant::now();
 // Upstream test-only isolated-process instrumentation, finite 30 s. It is
 // restored immediately and never used for rendering or in a real launcher.
 let (_,copies)=if diagnostic{sdk_wasm::copy_probe::with_load_budget(||sdk_wasm::copy_probe::measure(||sdk_api::dispatch_client_tick_post(&mut host)))}else{sdk_wasm::copy_probe::measure(||sdk_api::dispatch_client_tick_post(&mut host))};
 println!("Actual recipe guest elapsed {:?}, copied to_guest={} from_guest={}, budget={} ms, isolated diagnostic={diagnostic}",started.elapsed(),copies.to_guest_bytes,copies.from_guest_bytes,if diagnostic{30_000}else{100});
 let seen=access.observed();println!("Actual world guest SDK service calls {seen:?}; refusal={:?}",sdk_wasm::refusal("hpe_registry_probe"));
 if sdk_wasm::refusal("hpe_registry_probe").is_some()||seen.len()!=3||seen.get("Host::item_key")!=Some(&1)||seen.get("Host::recipe_types")!=Some(&1)||seen.get("Host::recipes_of_type")!=Some(&(if small{2}else{5})){return Err("guest real world recipe wire proof did not complete".into());}
 println!("PASS actual old Game world recipe service guest ABI (read only; no JEI UI or renderer claim)");Ok(())
}
