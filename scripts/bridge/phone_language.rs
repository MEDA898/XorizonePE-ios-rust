//! Resolve iPhone BCP-47 preferences against the active Horizon pack.
pub fn choose(tag: &str, choices: &[String], saved: &str, marker: &str) -> String {
    // An options.txt brought over without a marker belongs to the player.
    // The marker also distinguishes manually choosing the current auto value.
    if marker == "manual" || (!saved.is_empty() && marker.strip_prefix("auto:") != Some(saved)) {
        return saved.to_owned();
    }
    let normalized = tag.to_ascii_lowercase().replace('-', "_");
    let mut parts = normalized.split('_');
    let language = parts.next().unwrap_or("");
    let region = parts.find(|s| s.len() == 2 || s.len() == 3 && s.bytes().all(|c| c.is_ascii_digit()));
    let desired = match (language,region) {
        ("zh", _) if normalized.contains("hant") => "zh_tw".to_owned(),
        ("zh", _) if normalized.contains("hans") => "zh_cn".to_owned(),
        ("nb",_) => "no_no".to_owned(),
        (_,Some(country)) => format!("{language}_{country}"),
        _ => normalized.clone(),
    };
    let default = match language {
        "en" => "en_us", "ru" => "ru_ru", "fr" => "fr_fr", "es" => "es_es",
        "de" => "de_de", "pt" => "pt_br", "zh" => "zh_cn", _ => "",
    };
    for key in [&desired[..],default] {
        if choices.iter().any(|s| s == key) { return key.to_owned(); }
    }
    choices.iter().find(|code| code.split('_').next() == Some(language))
        .cloned().unwrap_or_else(|| "en_us".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn follows_phone_until_explicit_choice() {
        let codes = ["en_us","ru_ru","en_gb","zh_tw"].map(String::from);
        assert_eq!(choose("ru-RU",&codes,"",""),"ru_ru");
        assert_eq!(choose("ru-KZ",&codes,"",""),"ru_ru");
        assert_eq!(choose("en-US",&codes,"ru_ru","auto:ru_ru"),"en_us");
        assert_eq!(choose("en-GB",&codes,"",""),"en_gb");
        assert_eq!(choose("zz-ZZ",&codes,"",""),"en_us");
        assert_eq!(choose("zh-Hant-HK",&codes,"",""),"zh_tw");
        assert_eq!(choose("ru-RU",&codes,"en_us","manual"),"en_us");
        assert_eq!(choose("en-US",&codes,"ru_ru",""),"ru_ru");
        assert_eq!(choose("ru-RU",&codes,"en_gb","auto:ru_ru"),"en_gb");
    }
}
