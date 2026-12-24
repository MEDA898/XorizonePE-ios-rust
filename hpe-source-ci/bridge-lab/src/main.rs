//! Standalone probe only: genuine old Items::catalog and built-in registry
//! metadata, modern SDK typed item bridge; optional exact JEI registration.
//! No Game, screen, DrawContext, world handles, network, player or payloads.
use hpe_compat_host_probe::{CatalogHost,check_old_registry,enabled_imports,IMPLEMENTED_ITEM_IMPORTS,REGISTRATION_IMPORTS};
use pe_items::items::Items;
use pe_world::loot::PackOverlay;
use pe_protocol::registry::Builtin;
use sdk_api::{PackageInfo,PackageKind,Side};
use sdk_package::{index::{self,Index},manifest::Package,mod_list::{self,ModList},selection::{LaunchArguments,ModSelectionContext}};
use sdk_wasm::HpeRegistryPin;
use std::{collections::BTreeMap,path::{Path,PathBuf}};
use sha2::{Digest,Sha256};
const PACKAGE_SHA:&str="30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f";
const STD_SHA:&str="3c647d91c7c943ffb65a31ec406392de328daa7a6d2779e44e71c3561068b7dc";
fn main(){
 let a:Vec<_>=std::env::args_os().collect();assert!(a.len()==2||a.len()==5,"usage: probe NONAUDIO_RESOURCES [JEI_PACKAGE SDK_STD REGISTRY_JSON | --fixture LOCAL_PACKAGE SDK_STD | --deny-fixture LOCAL_PACKAGE SDK_STD]");
 let r=PathBuf::from(&a[1]);
 sdk_stack::run_on_guest_stack(move ||run(&r,&a));
}
fn run(resources:&Path,a:&[std::ffi::OsString]){
 let items=Items::catalog(resources,&PackOverlay::NONE).expect("exact old engine Items::catalog from PE resources");
 let builtin=Builtin::load(&resources.join("registries.json")).expect("old protocol Builtin::load");
 let builtin_items=builtin.get("minecraft:item").unwrap();
 assert!(items.registry_order.iter().all(|id|builtin_items.id(id).is_some()));
 let registries:BTreeMap<String,Vec<String>>=builtin.registries.into_iter().map(|(name,ids)|(name,ids.names)).collect();
 println!("Actual old engine catalog: {} ordered items, {} builtin registries",items.registry_order.len(),registries.len());
 sdk_api::__private::initialize().unwrap();
 let private=tempfile::tempdir().unwrap(); let root=private.path();
 let fixture=a.len()==5 && (a[2]=="--fixture" || a[2]=="--deny-fixture");
 let deny=fixture && a[2]=="--deny-fixture";
 let access=if deny { sdk_wasm::HpeHostAccess::only(IMPLEMENTED_ITEM_IMPORTS.iter().chain(REGISTRATION_IMPORTS).filter(|key|**key!="Host::max_damage").map(|key|(*key).to_owned())) } else { enabled_imports() };
 let inventory=if fixture {
  let published=PathBuf::from(&a[3]); let std=std::fs::read(&a[4]).unwrap();
  let bytes=std::fs::read(&published).unwrap(); let hash=format!("{:x}",Sha256::digest(&bytes));
  let pkg=Package::read(&published).unwrap().manifest; assert_eq!(pkg.id,"hpe_registry_probe");assert_eq!(pkg.version,"0.1.0");
  let dir=root.join(mod_list::DIR);std::fs::create_dir(&dir).unwrap();let target=dir.join("horizon-hpe_registry_probe.hmod");std::fs::copy(&published,&target).unwrap();
  let mut list=ModList::load(root);list.enabled.insert(pkg.id.clone());list.save(root);
  let launch=LaunchArguments{context:ModSelectionContext{game_dir:root.to_path_buf(),home:root.to_path_buf(),dev_mods:vec![]},rest:vec![]};
  // The locally built fixture is self-authored and deliberately not presented as a published registry mod.
  let pins=BTreeMap::from([(pkg.id.clone(),HpeRegistryPin{version:pkg.version.clone(),sha256:hash})]);
  let (mut loaded,_)=sdk_wasm::hpe_load_mobile_installed(&launch,root,&std,STD_SHA,&pins,access.clone()).unwrap();
  assert!(loaded.refused.is_empty(),"{:?}",loaded.refused);assert_eq!(loaded.mods.len(),1);
  let info=PackageInfo::new(pkg.id.clone(),pkg.version.clone(),PackageKind::Code,Side::Client,std::iter::once(pkg.id.clone()).chain(pkg.namespaces.iter().cloned()).collect(),vec![]);
  loaded.initialize(&[info.clone()]).unwrap();sdk_api::__private::install(std::mem::take(&mut loaded.mods).into());
  vec![info]
 }else if a.len()==5 {
  let published=PathBuf::from(&a[2]); let std=std::fs::read(&a[3]).unwrap();
  let registry:serde_json::Value=serde_json::from_slice(&std::fs::read(&a[4]).unwrap()).unwrap();
  let bytes=std::fs::read(&published).unwrap();assert_eq!(format!("{:x}",Sha256::digest(&bytes)),PACKAGE_SHA);
  let mut project=registry["projects"].as_array().unwrap().iter().find(|p|p["id"]=="jei_horizon").unwrap().clone();
  project["versions"]=serde_json::json!([project["versions"].as_array().unwrap().iter().find(|v|v["version"]=="0.4.9"&&v["file"]["sha256"]==PACKAGE_SHA).unwrap()]);
  let idx=Index::parse(&serde_json::json!({"schema":1,"generated":registry["generated"],"revoked":registry["revoked"],"projects":[project]}).to_string()).unwrap();
  let proj=&idx.projects[0];let ver=&proj.versions[0];index::check_file(&idx,proj,ver,&published).unwrap();
  let dir=root.join(mod_list::DIR);std::fs::create_dir(&dir).unwrap();let target=dir.join("horizon-jei_horizon.hmod");std::fs::copy(&published,&target).unwrap();
  let mut list=ModList::load(root);list.enabled.insert(proj.id.clone());list.save(root);
  let launch=LaunchArguments{context:ModSelectionContext{game_dir:root.to_path_buf(),home:root.to_path_buf(),dev_mods:vec![]},rest:vec![]};
  let pins=BTreeMap::from([(proj.id.clone(),HpeRegistryPin{version:ver.version.clone(),sha256:PACKAGE_SHA.into()})]);
  let (mut loaded,_)=sdk_wasm::hpe_load_mobile_installed(&launch,root,&std,STD_SHA,&pins,access.clone()).unwrap();
  assert!(loaded.refused.is_empty(),"{:?}",loaded.refused);assert_eq!(loaded.mods.len(),1);
  let pkg=Package::read(&target).unwrap().manifest;
  let info=PackageInfo::new(pkg.id.clone(),pkg.version.clone(),PackageKind::Code,Side::Both,std::iter::once(pkg.id.clone()).chain(pkg.namespaces.iter().cloned()).collect(),vec![]);
  loaded.initialize(&[info.clone()]).unwrap();
  sdk_api::__private::install(std::mem::take(&mut loaded.mods).into());
  vec![info]
 }else{sdk_api::__private::install(Vec::new().into());vec![]};
 sdk_api::__private::install_packages(&inventory,&[]);
 use std::os::unix::ffi::OsStrExt;
 sdk_api::__private::install_registration_data(sdk_api::__private::RegistrationData::new(registries,BTreeMap::new(),sdk_api::InstanceDirectory::Unix(root.as_os_str().as_bytes().to_vec()),sdk_api::RuntimeEnvironment::new(sdk_api::Dist::Client,"26.3".into(),"HPE old data compatibility probe (not a game)".into(),true)));
 // The old engine's actual available game rules. No unsupported dimensions.
 let rules:Vec<_>=pe_client_core::gamerules::available_rules(false).collect();
 let category=|id:&str|rules.iter().any(|r|r.category==id.strip_prefix("minecraft:").unwrap_or(id));
 let position=|id:&str|rules.iter().position(|r|r.name==id.strip_prefix("minecraft:").unwrap_or(id)).and_then(|i|u32::try_from(i).ok());
 let schema=sdk_api::__private::RuleSchema{category:&category,position:&position,rule_count:rules.len().try_into().unwrap()};
 sdk_api::__private::install_parts(sdk_api::__private::mods(),&schema,|_|false).unwrap();
 if !inventory.is_empty() && !fixture{
  let keys=sdk_api::__private::key_mappings().iter().filter(|(id,_)|*id=="jei_horizon").count();
  let settings=sdk_api::__private::settings().iter().filter(|(id,_)|*id=="jei_horizon").count();
  println!("Actual SDK JEI registration with old PE metadata: {keys} key mappings, {settings} settings; audited {:?}",access.observed());
  assert_eq!((keys,settings),(24,27));assert!(sdk_wasm::refusal("jei_horizon").is_none());
 }
 let mut host=CatalogHost::from_completed_old_catalog(&items).unwrap();
 let count=check_old_registry(&host,&items).unwrap();
 println!("PASS actual old data via SDK typed ClientHost: {count} item ids/order and max_stack/max_damage exact; unknown refused. No guest draw/recipe/world claims.");
 if fixture {
  // This is a local metadata-only hook test, not a Game startup. The SDK's
  // official dispatch applies owner, subscription and phase guards.
  let _setup=sdk_api::__private::PhaseOwner::scope(sdk_api::__private::ModPhase::Setup);
  sdk_api::dispatch_client_setup(&mut host);
  let seen=access.observed();
  println!("Actual local fixture guest ABI service calls: {seen:?}; refusal={:?}",sdk_wasm::refusal("hpe_registry_probe"));
  if deny {
   assert!(matches!(sdk_wasm::refusal("hpe_registry_probe"),Some(sdk_wasm::Refusal::Stopped)));
   assert_eq!(seen.get("Host::max_damage"),Some(&1));
   assert_eq!(seen.get("Host::max_stack_size"),Some(&2));
  }else{
   assert!(sdk_wasm::refusal("hpe_registry_probe").is_none());
   for (key,n) in [("Host::item_keys",1),("Host::item_key",3),("Host::max_stack_size",2),("Host::max_damage",2)] {assert_eq!(seen.get(key),Some(&n));}
   assert_eq!(seen.len(),IMPLEMENTED_ITEM_IMPORTS.len());
  }
  println!("PASS independent guest ABI {}; fail-closed gate kept",if deny {"denial"}else{"read-only bridge"});
 }
}
