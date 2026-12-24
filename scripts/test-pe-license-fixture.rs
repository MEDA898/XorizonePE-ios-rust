// Synthetic regression for the public display-only licence field. No third-party mod code or assets.
#[test]
fn pe_publisher_license_text_is_inert() {
    let source = "id='fixture_license'\nname='Fixture'\nversion='1'\nlicense='CC-BY-NC-SA-4.0'\napi='0.2'\nside='both'\ncapabilities=['registries']\n";
    let manifest = horizon_mods::Manifest::parse(source).unwrap();
    assert_eq!(manifest.license.as_deref(), Some("CC-BY-NC-SA-4.0"));
    assert_eq!(manifest.api, "0.2");
    assert_eq!(manifest.capabilities, vec![horizon_mods::Capability::Registries]);
    assert!(horizon_mods::Manifest::parse(&source.replace("CC-BY-NC-SA-4.0", &"a".repeat(257))).is_err());
    assert!(horizon_mods::Manifest::parse(&format!("{source}executable_command='no'\n")).is_err());
}
