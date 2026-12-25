import Foundation

@main
struct LauncherLocalizationFixture {
    static var count = 0
    static func check(_ condition: @autoclosure () -> Bool, _ why: String) {
        guard condition() else { fatalError("localization assertion failed: \(why)") }
        count += 1
    }
    static func manifest(_ fields: [String: Any] = [:]) -> Data {
        var object: [String: Any] = ["schema": 1, "version": "0.24.99", "changes": ["Исправление теста"], "postURL": "https://t.me/HorizonePE/123"]
        for (k,v) in fields { object[k] = v }
        return try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
    static func main() throws {
        let language = HPELocalize.language
        let requested = ProcessInfo.processInfo.environment["HPE_FIXTURE_LANGUAGE"]
        if let requested {
            check(language == (requested.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first == "ru" ? "ru" : "en"), "forced fallback \(requested)")
        } else {
            let preferred = Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"
            check(language == (preferred.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first == "ru" ? "ru" : "en"), "production preferred language selection")
        }
        check(Set(Bundle.main.localizations) == Set(["en", "ru"]), "actual app resource localizations: \(Bundle.main.localizations)")
        check(Bundle.main.developmentLocalization == "en", "actual app fallback")
        guard let directory = Bundle.main.path(forResource: "en", ofType: "lproj") else { fatalError("missing real en.lproj in app bundle") }
        let table = try JSONDecoder().decode([String:String].self, from: Data(contentsOf: URL(fileURLWithPath: directory).appendingPathComponent("HPEInterface.json")))
        check(table.count == 1623, "complete exact resource key count")
        for (key,value) in table {
            check(HPELocalize.text(key) == (language == "en" ? value : key), "literal key \(key)")
        }
        check(HPELocalize.text("Играть") == (language == "en" ? "Play" : "Играть"), "main button")
        let originalName = "Играть {2} имя🙂"
        let originalMessage = "Играть {1} \nне переводить"
        let draft = "Открыть черновик ЛС для \(originalName): «\(originalMessage)»? Сообщение не будет отправлено."
        let rendered = HPELocalize.text(draft)
        check(rendered.contains(originalName) && rendered.contains(originalMessage), "interpolated user-owned content preserved")
        check(language == "en" ? rendered.hasPrefix("Open a DM draft for ") : rendered == draft, "trusted template rendered")
        let error = "Оригинальный мод остановлен безопасно (CLIENT_TICK_PRE)."
        check(HPELocalize.text(error) == (language == "en" ? "Original mod stopped safely (CLIENT_TICK_PRE)." : error), "native error template")
        let err2 = "Не удалось подтвердить содержимое каталога Horizon."
        check(HPELocalize.text(err2) == (language == "en" ? "Unable to verify the contents of the Horizon catalog." : err2), "native exact error")
        check(HPELocalize.text("{1} неизвестно") == "{1} неизвестно", "unknown text preserved")
        check(HPELocalize.text("Horizon_PE_123") == "Horizon_PE_123", "identifier preserved")
        check(HPELocalize.text("") == "", "empty text preserved")
        check(HPELocalize.text("Что нового · 0.24.38") == (language == "en" ? "What's new · 0.24.38" : "Что нового · 0.24.38"), "dynamic news")
        let original = ReleaseAnnouncement.decode(manifest())!
        check(original.changes(for: "en") == original.changes, "old manifest compatibility")
        let translated = ReleaseAnnouncement.decode(manifest(["localizedChanges": ["en": ["  Test fix  "], "ru": ["Тест"], "es": ["Ignorado"]]]))!
        check(translated.changes(for: "en") == ["Test fix"], "dynamic English notes and trim")
        check(translated.changes(for: "ru") == ["Тест"], "dynamic Russian notes")
        check(translated.changes(for: "es") == original.changes, "unsupported locale fallback")
        check(translated.changes == original.changes && translated.version == original.version && translated.postURL == original.postURL, "presentation only")
        let malformedVariants: [Any] = ["bad", ["en": ["one", "two"]], ["en": [""]], ["en": ["line\nfeed"]], ["en": [String(repeating: "a", count: 161)]], ["en": [1]]]
        for malformed in malformedVariants {
            let doc = ReleaseAnnouncement.decode(manifest(["localizedChanges": malformed]))
            check(doc?.changes(for: "en") == original.changes, "malformed optional translations ignored")
        }
        check(ReleaseAnnouncement.decode(manifest(["postURL": "https://example.invalid/123", "localizedChanges": ["en": ["New"]]])) == nil, "translation never bypasses URL validation")
        check(ReleaseAnnouncement.decode(manifest(["changes": [""], "localizedChanges": ["en": ["Valid"]]])) == nil, "translation never bypasses original changelog validation")
        check(ReleaseAnnouncement.decode(manifest(), currentVersion: "0.24.99") == nil, "version ordering preserved")
        let url = "https://t.me/HorizonePE/123"
        let rule: [String: Any] = ["format":1, "revision":2, "mode":"required", "latestBuild":99, "minimumBuild":90, "expiresAt":"2030-01-03T00:00:00Z", "downloadURL":url]
        let now = ISO8601DateFormatter().date(from: "2030-01-02T00:00:00Z")!.timeIntervalSince1970
        var cache = ReleaseGateCache()
        let required = manifest(["updatePolicy": rule, "localizedChanges": ["en": ["Required update"]]])
        check(cache.receive(required, now: now), "valid required rule accepted")
        check(cache.blocking(now: now+1, installedVersion: "0.24.98", installedBuild: 89)?.changes(for: "en") == ["Required update"], "blocking works and localized notes retained")
        check(cache.blocking(now: now+1, installedVersion: "0.24.98", installedBuild: 90) == nil, "minimum build unchanged")
        var hostile = rule; hostile["downloadURL"] = "https://example.invalid/hostile.ipa"
        check(ReleaseAnnouncement.decode(manifest(["updatePolicy": hostile, "localizedChanges": ["en": ["Safe text"]]])) == nil, "untrusted download still rejected")
        let optional: [String: Any] = ["format":1,"revision":3,"mode":"optional"]
        check(cache.receive(manifest(["updatePolicy":optional,"localizedChanges":["en": ["Optional update"]]]), now:now+2), "optional revocation still accepted")
        check(cache.blocking(now:now+3,installedVersion:"0.24.98",installedBuild:89) == nil, "optional update leaves launcher available")
        print("PASS \(count) Foundation localization/release assertions; language=\(language); fixture=\(requested ?? "production")")
    }
}
