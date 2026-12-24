//! Read-only, generic bridge for the exact old PE item registry into the
//! official SDK typed vocabulary. This is a local metadata adapter, NOT a
//! complete Game, world, drawing, recipe, settings, or server implementation.
//! All guest dispatch must be fenced with enabled_imports(); a default host
//! method is not a supported service. No native or mutating guest actions.
use pe_items::items::Items;
use sdk_api::{ClientHost, Host, Identifier, ItemKey};
use sdk_api::prelude::*;

pub const IMPLEMENTED_ITEM_IMPORTS: &[&str] = &[
    "Host::item_key", "Host::item_keys", "Host::max_stack_size", "Host::max_damage",
];
// Registration is real SDK registration only. Declaration of a channel does
// not grant transmission, gameplay, command or server authority.
pub const REGISTRATION_IMPORTS: &[&str] = &[
    "Registrar::add_typed_payload", "Registrar::register_key_mapping", "Registrar::register_setting",
];
pub fn enabled_imports() -> sdk_wasm::HpeHostAccess {
    sdk_wasm::HpeHostAccess::only(IMPLEMENTED_ITEM_IMPORTS.iter().chain(REGISTRATION_IMPORTS).map(|key| (*key).to_owned()))
}

/// The backend is borrowed, not copied/forged. The caller must complete the
/// real owning registration epoch before constructing this handle; the SDK's
/// own key resolver preserves opaque registered slots and validates missing
/// forward references. Old protocol IDs are never cast into ItemKey.
pub struct CatalogHost<'a> { items: &'a Items }
impl<'a> CatalogHost<'a> {
    pub fn from_completed_old_catalog(items: &'a Items) -> Result<Self,String> {
        let order:Vec<&str>=items.registry_order.iter().map(|id| &**id).collect();
        let unique:std::collections::BTreeSet<_>=order.iter().copied().collect();
        if order.is_empty() || unique.len()!=order.len() || unique.len()!=items.items.len() || order.iter().any(|id|items.get(id).is_none()) {
            return Err("old engine registry order is empty, duplicate, incomplete or unresolved".into());
        }
        sdk_api::__private::resolve_items(order.iter().copied()).map_err(|e|format!("typed SDK registry refused: {e:?}"))?;
        let keys=sdk_api::__private::item_keys();
        if keys.len()!=order.len() || keys.iter().zip(order).any(|(key,id)|sdk_api::__private::item_key_id(*key)!=Some(id)) {
            return Err("typed SDK registry publication differs from old engine order".into());
        }
        Ok(Self{items})
    }
}
impl ItemsHost for CatalogHost<'_> {
    fn item_key(&self, id: &Identifier) -> Option<ItemKey> {
        let k=sdk_api::__private::item_key_by_identifier(id)?;
        self.items.get(sdk_api::__private::item_key_id(k)?)?;
        Some(k)
    }
    fn max_stack_size(&self, item: ItemKey) -> Option<u32> {
        self.items.get(sdk_api::__private::item_key_id(item)?).map(|i|i.max_stack)
    }
    fn max_damage(&self, item: ItemKey) -> Option<u32> {
        self.items.get(sdk_api::__private::item_key_id(item)?).map(|i|i.max_damage)
    }
}
impl KeysHost for CatalogHost<'_> {
    fn item_keys(&self)->Vec<ItemKey>{ sdk_api::__private::item_keys() }
}

// Deliberately empty area implementations: these are SDK's named-refusal or
// unimplemented defaults and MUST NOT be called by guests. Only the exact four
// item-service names above and the genuine SDK registrar are allowed by
// enabled_imports(). The probe never publishes a fake world, typed handles,
// graphics, recipe tables or user settings.
macro_rules! unsupported_areas { ($($area:ident),* $(,)?) => { $(impl $area for CatalogHost<'_>{})* }; }
unsupported_areas!(BlockEntitiesHost,BlockStatesHost,ClientViewHost,ConfigHost,DiagnosticsHost,EntitiesHost,FluidsHost,ItemEntitiesHost,LevelsHost,LivingHost,MathHost,MobsHost,ModStateHost,PayloadTokensHost,PlayersHost,RecipePropertiesHost,RecipesHost,ResourcesHost,TagsHost,TextHost,
    ClientInputClientHost,ClientNarratorClientHost,ClientOptionsClientHost,ClientRenderClientHost,ClientTextClientHost,ClientViewClientHost,ConfigClientHost,DrawClientHost,EffectsClientHost,ExportClientHost,HudLayersClientHost,ItemParticlesClientHost,ItemsClientHost,MenusClientHost,MerchantsClientHost,NetworkClientHost,PayloadsClientHost,PlayersClientHost,RecipesClientHost,RecordingClientHost,RecordingsClientHost,ReplayClientHost,ScreensClientHost,ServicesClientHost,TitleRequestClientHost,WindowIconClientHost,WorldRequestClientHost);
impl Host for CatalogHost<'_> {}
impl ClientHost for CatalogHost<'_> {}

/// Validate only genuine old-engine items and modern registration identity.
/// No unsupported Host methods are invoked, and this is not a Game run.
pub fn check_old_registry(host:&CatalogHost<'_>, items:&Items)->Result<usize,String>{
    let host: &dyn ClientHost=host;
    let keys=host.item_keys();
    for (key,old_id) in keys.iter().zip(&items.registry_order) {
        let id=Identifier::parse(old_id).map_err(|_|format!("bad old item id {old_id}"))?;
        let actual=host.item_key(&id).ok_or_else(||format!("could not resolve old item {old_id}"))?;
        let info=items.get(old_id).ok_or_else(||format!("missing old item {old_id}"))?;
        if actual!=*key || host.max_stack_size(*key)!=Some(info.max_stack) || host.max_damage(*key)!=Some(info.max_damage) {
            return Err(format!("typed adapter differs for {old_id}"));
        }
    }
    if keys.len()!=items.registry_order.len() || host.item_key(&Identifier::parse("hpe_probe:unknown_item").unwrap()).is_some() {
        return Err("bad registry length or false unknown identity".into());
    }
    Ok(keys.len())
}
