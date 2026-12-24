//! Real stock screen event laboratory; the old Game calls these functions only
//! from its native screen callback with an actual screen and HUD batch.
//! No fake screen, menu/title, arbitrary host services or guest mutation.
pub use sdk_api as api;
use super::*;
use hpe_compat_host_probe::CatalogHost;
use pe_protocol::registry::Builtin;
use sdk_api::{ClientHost,DrawContext,ScreenView,PackageInfo,PackageKind,Side};
use sdk_api::prelude::*;
use sdk_package::{index::{self,Index},manifest::Package,mod_list::{self,ModList},selection::{LaunchArguments,ModSelectionContext}};
use sdk_wasm::{HpeHostAccess,HpeRegistryPin};
use sha2::{Digest,Sha256};
use std::sync::OnceLock;
const JEI_SHA:&str="30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f";
const STD_SHA:&str="3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc";
struct Session{access:HpeHostAccess,id:String,jei:bool}
static SESSION:OnceLock<Session>=OnceLock::new();
struct ScreenReadOnlyHost;
macro_rules! unsupported{($($a:ident),* $(,)?)=>{$(impl $a for ScreenReadOnlyHost{})*};}
unsupported!(BlockEntitiesHost,BlockStatesHost,ClientViewHost,ConfigHost,DiagnosticsHost,EntitiesHost,FluidsHost,ItemEntitiesHost,ItemsHost,KeysHost,LevelsHost,LivingHost,MathHost,MobsHost,ModStateHost,PayloadTokensHost,PlayersHost,RecipePropertiesHost,RecipesHost,ResourcesHost,TagsHost,TextHost,ClientInputClientHost,ClientNarratorClientHost,ClientOptionsClientHost,ClientRenderClientHost,ClientTextClientHost,ClientViewClientHost,ConfigClientHost,DrawClientHost,EffectsClientHost,ExportClientHost,HudLayersClientHost,ItemParticlesClientHost,ItemsClientHost,MenusClientHost,MerchantsClientHost,NetworkClientHost,PayloadsClientHost,PlayersClientHost,RecipesClientHost,RecordingClientHost,RecordingsClientHost,ReplayClientHost,ScreensClientHost,ServicesClientHost,TitleRequestClientHost,WindowIconClientHost,WorldRequestClientHost);
impl Host for ScreenReadOnlyHost{}impl ClientHost for ScreenReadOnlyHost{}
pub fn initialized()->bool{SESSION.get().is_some()}
pub fn prepare_real_screen(root:&Path,items:&Items,fixture:&Path,std_path:&Path,jei_registry:Option<&Path>)->Result<(),String>{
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
 sdk_api::__private::initialize().map_err(str::to_owned)?;
 let temp=tempfile::tempdir().map_err(fail)?;let private=temp.path();let dir=private.join(mod_list::DIR);std::fs::create_dir(&dir).map_err(fail)?;std::fs::copy(fixture,dir.join(format!("horizon-{}.hmod",pkg.id))).map_err(fail)?;
 let mut list=ModList::load(private);list.enabled.insert(pkg.id.clone());list.save(private);
 let launch=LaunchArguments{context:ModSelectionContext{game_dir:private.to_path_buf(),home:private.to_path_buf(),dev_mods:vec![]},rest:vec![]};let pin=BTreeMap::from([(pkg.id.clone(),HpeRegistryPin{version:pkg.version.clone(),sha256:sha.into()})]);
 // Only these actual drawing primitives are bridged in old Game, and only
 // exact Registrar declarations (if JEI). Unknown services stop the guest.
 let mut allowed=vec!["DrawContext::size","DrawContext::fill","DrawContext::text","DrawContext::push_clip","DrawContext::pop_clip"];
 if is_jei{allowed.extend(["Registrar::add_typed_payload","Registrar::register_key_mapping","Registrar::register_setting"]);}
 let access=HpeHostAccess::only(allowed.into_iter().map(str::to_owned));
 let (mut loaded,_)=sdk_wasm::hpe_load_mobile_installed(&launch,private,&std,STD_SHA,&pin,access.clone())?;if !loaded.refused.is_empty()||loaded.mods.len()!=1{return Err(format!("screen module refused {:?}",loaded.refused));}
 let info=PackageInfo::new(pkg.id.clone(),pkg.version.clone(),PackageKind::Code,if is_jei{Side::Both}else{Side::Client},std::iter::once(pkg.id.clone()).chain(pkg.namespaces.iter().cloned()).collect(),vec![]);loaded.initialize(&[info.clone()]).map_err(|e|format!("{e:?}"))?;sdk_api::__private::install(std::mem::take(&mut loaded.mods).into());sdk_api::__private::install_packages(&[info],&[]);
 let builtin=Builtin::load(&root.join("registries.json")).map_err(|e|format!("{e}"))?;let registries=builtin.registries.into_iter().map(|(name,ids)|(name,ids.names)).collect();
 use std::os::unix::ffi::OsStrExt;sdk_api::__private::install_registration_data(sdk_api::__private::RegistrationData::new(registries,BTreeMap::new(),sdk_api::InstanceDirectory::Unix(private.as_os_str().as_bytes().to_vec()),sdk_api::RuntimeEnvironment::new(sdk_api::Dist::Client,"26.3".into(),"HPE actual old client screen probe".into(),true)));
 let rules:Vec<_>=pe_client_core::gamerules::available_rules(false).collect();let category=|id:&str|rules.iter().any(|r|r.category==id.strip_prefix("minecraft:").unwrap_or(id));let position=|id:&str|rules.iter().position(|r|r.name==id.strip_prefix("minecraft:").unwrap_or(id)).and_then(|i|u32::try_from(i).ok());let schema=sdk_api::__private::RuleSchema{category:&category,position:&position,rule_count:rules.len().try_into().map_err(|_|"too many actual rules")?};sdk_api::__private::install_parts(sdk_api::__private::mods(),&schema,|_|false).map_err(|e|format!("{e:?}"))?;
 let _actual_catalog=CatalogHost::from_completed_old_catalog(items)?;
 SESSION.set(Session{access,id:pkg.id,jei:is_jei}).map_err(|_|"screen session already set".to_owned())?;Ok(())
}
pub fn real_screen_post(draw:&mut dyn DrawContext,screen:&ScreenView<'_>)->Result<(),String>{
 let s=SESSION.get().ok_or("screen lab not initialized")?;
 if screen.id!="inventory"||screen.title.is_some()||screen.menu.is_some(){return Err("only actual own inventory screen with absent title/menu is supported by this lab".into());}
 let _phase=sdk_api::__private::PhaseOwner::scope(sdk_api::__private::ModPhase::World);
 let start=std::time::Instant::now();sdk_api::dispatch_screen_render_post(&ScreenReadOnlyHost,draw,screen);
 let seen=s.access.observed();let refused=sdk_wasm::refusal(&s.id);
 println!("Actual native screen_render_post id={} rect={:?} slots={} SDK guest {} calls {:?} refusal {:?} elapsed {:?}",screen.id,screen.rect,screen.slots,s.id,seen,refused,start.elapsed());
 if s.jei{return Err(format!("published JEI post-event reached; limited host refused={refused:?}; not a working JEI screen"));}
 if refused.is_some(){return Err(format!("local screen guest stopped {refused:?}"));}
 for key in ["DrawContext::fill","DrawContext::text","DrawContext::size","DrawContext::push_clip","DrawContext::pop_clip"]{if seen.get(key).copied().unwrap_or(0)==0{return Err(format!("actual screen guest did not call {key}"));}}
 Ok(())
}
pub fn real_screen_closing(screen:&ScreenView<'_>)->Result<(),String>{
 let s=SESSION.get().ok_or("screen lab not initialized")?;if s.jei||screen.id!="inventory"{return Err("unsupported closing probe".into());}
 let _phase=sdk_api::__private::PhaseOwner::scope(sdk_api::__private::ModPhase::World);sdk_api::dispatch_screen_closing(&ScreenReadOnlyHost,screen);
 if sdk_wasm::refusal(&s.id).is_some(){return Err("real closing hook refused".into());}
 println!("Actual native screen_closing dispatched id={} SDK local guest no refusal",screen.id);Ok(())
}
