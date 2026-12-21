import Foundation

/// Cloud-only grammar for public controls. The model, not this type, proposes
/// the order and values. Proof strings must cover the entire utterance in order.
/// Never serialize arbitrary words, current values, account/role or screen data.
struct AssistantPublicPlan {
    static var enabled: Bool { Bundle.main.object(forInfoDictionaryKey:"HorizonAssistantPublicPlanner") as? Bool == true }
    static let publicWords = """
    включи включить включай активируй вруби выключи выключить отключи отключить выключай убери
    поставь выставь установи задай выбери поменяй измени сделай подними снизь переключи
    нажми запусти начать стартуй открой зайди перейди покажи открыть хочу нужно пожалуйста мне
    promotion fps фпс кадры кадров частота частоту герц гц лимит режим
    рендер рендера рендеринг рендеринга масштаб разрешение процентов процент 50 65 75 100 60 120
    гироскоп гироскопа кнопки hud экранные управление настройки ресурсы каталог дополнения дополнение
    играть игру игра админ панель админпанель админ-панель главную права раздел вкладку кнопка кнопку
    в на во к до и а затем потом сначала после этого если у меня есть доступ только
    не без нельзя как что зачем почему ли или вместо включен выключен сейчас уже
    вид оформление облик стиль помощника ассистента пиксельную пиксельного кошку кота ириску пса собаку бублика
    полярный маяк звезду шар сферу глазастика пушистика пиксельный стеклянную светящийся
    память памяти атласа атлас кэш кеш звуков звука мб 16 32 64 128 256
    """
    static let lexicon = Set(publicWords.split(whereSeparator:\.isWhitespace).map(String.init))
    static let fill: Set<String> = ["и","а","затем","потом","сначала","после","этого"]
    private static let predicates: Set<String> = ["включи","включить","включай","активируй","вруби","выключи","выключить","отключи","отключить","выключай","убери","поставь","выставь","установи","задай","выбери","поменяй","измени","сделай","подними","снизь","переключи","нажми","запусти","начать","стартуй","открой","зайди","перейди","покажи","открыть"]
    private static let up: Set<String> = ["включи","включить","включай","активируй","вруби"]
    private static let down: Set<String> = ["выключи","выключить","отключи","отключить","выключай","убери"]
    private static let setValue: Set<String> = ["поставь","выставь","установи","задай","выбери","поменяй","измени","сделай","подними","снизь","переключи"]
    private static let open: Set<String> = ["открой","зайди","перейди","покажи","открыть","нажми"]
    private static let features: [String:Set<String>] = [
        "fps":["promotion","fps","фпс","кадров","кадры","гц","герц","частоту","частота"],
        "gyro":["гироскоп","гироскопа"], "render":["масштаб","рендер","рендера","рендеринг","рендеринга","разрешение"],
        "appearance":["вид","оформление","облик","стиль","кошку","кота","ириску","пса","собаку","бублика","маяк","звезду","шар","сферу","глазастика","пушистика"],
        "atlas":["атласа","атлас"],"audio":["кэш","кеш","звуков","звука"],
        "hud":["hud","экранные","кнопки"], "play":["играть","игру"],
        "settings":["настройки"],"controls":["управление"],"resources":["ресурсы"],
        "catalog":["каталог","дополнения","дополнение"],"admin":["админ","админпанель","админ-панель"],"rights":["права"]
    ]
    // Only public UI nouns, never a verb, destination identity, number,
    // admin surface, Play, or package name. Ambiguous near-matches stay unknown.
    private static let softLabels = ["promotion","гироскоп","дополнения","рендер","настройки","управление"]
    private static func spelling(_ word:String) -> String {
        if lexicon.contains(word) || !(6...13).contains(word.count) { return word }
        let a=Array(word)
        let matches=softLabels.filter { label in
            let b=Array(label)
            if a.count == b.count {
                let d=a.indices.filter { a[$0] != b[$0] }
                if d.count == 1 { return true }
                return d.count == 2 && d[1] == d[0]+1 && a[d[0]] == b[d[1]] && a[d[1]] == b[d[0]]
            }
            guard abs(a.count-b.count)==1 else { return false }
            var longer=a.count > b.count ? a : b
            let shorter=a.count > b.count ? b : a
            let first=shorter.indices.first(where:{shorter[$0] != longer[$0]}) ?? shorter.count
            longer.remove(at:first)
            return longer == shorter
        }
        return matches.count == 1 ? matches[0] : word
    }

    /// Keep a clarifying answer as data, not a second queued command. No
    /// transcript/history is sent. The original sanitized request + detail are
    /// re-planned by the model; the new proof must bind both exactly.
    func withDetail(_ reply:String) -> AssistantPublicPlan? {
        guard reply.count <= 70, let joined=Self(phrase+" "+reply) else { return nil }
        let detail=joined.phrase.dropFirst(phrase.count).split(separator:" ").map(String.init)
        guard (1...6).contains(detail.count),
              Set(detail).isDisjoint(with:Self.predicates.union(Self.fill).union(["не","без","если","играть","админ","права","или"])),
              !detail.allSatisfy({ ["на","до","во","меня","в","у","пожалуйста"].contains($0) })
        else { return nil }
        return joined
    }
    let phrase: String
    init?(_ raw:String) {
        guard raw.utf8.count <= 600, !raw.isEmpty,
              !raw.unicodeScalars.contains(where: { $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) }),
              raw.range(of:#"[^\p{L}0-9 ,.;!%‑-]"#,options:.regularExpression) == nil else { return nil }
        var s = raw.lowercased().replacingOccurrences(of:"ё",with:"е")
        // Normalize public proper nouns and unit spelling only, not a command, polarity, or value.
        for (pattern,word) in [
            (#"(?<![\p{L}0-9])(?:(?:про|pro|pal)[ ‑-]?(?:motion|моуш[еэ]н|моушн|ноушен|нолшен)|промоушн)(?![\p{L}0-9])"#,"promotion"),
            (#"(?<=[0-9])\s*(?:эф пи эс|фес|фпс|fps)(?!\p{L})"#," fps"),
            (#"(?<=[0-9])\s*%"#," процентов")
        ] { s = s.replacingOccurrences(of:pattern,with:word,options:.regularExpression) }
        let tokens = s.split(whereSeparator:{ $0.isWhitespace || ",.;!".contains($0) }).map { Self.spelling(String($0)) }
        guard (1...40).contains(tokens.count), tokens.allSatisfy(Self.lexicon.contains),
              !Set(tokens).isDisjoint(with:Self.features.values.reduce(into:Set<String>()) { $0.formUnion($1) }) else { return nil }
        phrase = tokens.joined(separator:" ")
        guard phrase.utf8.count <= 360 else { return nil }
    }

    /// The displayed confirmation never comes from model text; only these
    /// reversible settings/read-only destinations and a confirmed launch exist.
    func check(_ rows:[AssistantPlanWire.Step]) -> LauncherAssistantReply? {
        guard (1...8).contains(rows.count) else { return nil }
        let words = phrase.split(separator:" ").map(String.init)
        guard Set(words).isDisjoint(with:["не","без","нельзя","как","что","зачем","почему","ли","или","вместо","включен","выключен"]) else { return nil }
        var i = 0, items:[LauncherAssistantProposal] = []
        for row in rows {
            guard Set(row.keys) == ["kind","id","value","proof"], row["kind"] == "capability",
                  let id = row["id"], let value = row["value"], let proof = row["proof"] else { return nil }
            let part = proof.split(separator:" ").map(String.init)
            while i < words.count && Self.fill.contains(words[i]) && words[i] != part.first { i += 1 }
            guard !part.isEmpty, i+part.count <= words.count,
                  words[i..<i+part.count].elementsEqual(part) else { return nil }
            i += part.count
            let w = Set(part), verbs = part.filter(Self.predicates.contains)
            // A second goal cannot be hidden in the evidence of the first.
            guard verbs.count <= 1, Self.features.filter({ !$0.value.isDisjoint(with:w) }).map(\.key) == [id] else { return nil }
            let nums = part.compactMap(Int.init)
            if w.contains("если") || w.contains("доступ") {
                guard id == "admin", proof.hasSuffix("если у меня есть доступ") else { return nil }
            }
            let on = !w.isDisjoint(with:Self.up), off = !w.isDisjoint(with:Self.down)
            let set = !w.isDisjoint(with:Self.setValue)
            let action: LauncherAssistantAction
            let summary: String
            switch id {
            case "fps":
                guard let n=Int(value), [60,120].contains(n) else { return nil }
                if w.contains("promotion") && (on || off) {
                    // In "turn off ProMotion 120 FPS", 120 names the feature.
                    guard n == (on ? 120 : 60), nums.isEmpty || nums == [120],
                          !w.contains("процентов"), !w.contains("процент") else { return nil }
                } else {
                    guard (on || set) && !off, nums == [n], !w.contains("процентов"), !w.contains("процент") else { return nil }
                }
                action = .fps(n); summary = "Выбрать лимит \(n) FPS."
            case "render":
                guard set, let n=Int(value), nums == [n], [50,65,75,100].contains(n) else { return nil }
                action = .renderScale(n); summary = "Выбрать масштаб рендера \(n)%."
            case "appearance":
                let names:[AssistantStyle:Set<String>] = [.calico:["кошку","кота","ириску"],.terrier:["пса","собаку","бублика"],.beacon:["маяк"],.star:["звезду"],.sphere:["шар","сферу"],.eyes:["глазастика"],.pet:["пушистика"]]
                guard set, nums.isEmpty, let style=AssistantStyle(rawValue:value),
                      names.filter({ !$0.value.isDisjoint(with:w) }).map(\.key) == [style] else { return nil }
                action = .appearance(style); summary = "Выбрать облик «" + style.title + "»."
            case "atlas","audio":
                guard set, w.contains("мб"), let n=Int(value), nums == [n],
                      (id == "atlas" ? [64,128,256] : [16,32,64]).contains(n) else { return nil }
                action = id == "atlas" ? .atlas(n) : .audioCache(n)
                summary = (id == "atlas" ? "Память атласа · " : "Кэш звуков · ") + value + " МБ."
            case "gyro","hud":
                guard nums.isEmpty, on != off, value == (on ? "on" : "off") else { return nil }
                action = id == "gyro" ? .gyroEnabled(on) : .hud(on)
                summary = (on ? "Включить " : "Выключить ") + (id == "gyro" ? "гироскоп." : "кнопки HUD.")
            case "play":
                guard value == "start", nums.isEmpty, w.contains("играть") || w.contains("игру"),
                      verbs.isEmpty ? (part == ["играть"]) : !w.isDisjoint(with:["нажми","запусти","стартуй","начать"]) else { return nil }
                action = .launch; summary = "Нажать «Играть»."
            default:
                let pages:[String:LauncherAssistantSection] = ["settings":.settings,"controls":.controls,"resources":.resources,"catalog":.catalog,"admin":.admin,"rights":.adminRights]
                guard let page=pages[id], value == "open", !w.isDisjoint(with:Self.open), nums.isEmpty else { return nil }
                action = .open(page); summary = "Открыть «\(page.title)»."
            }
            if action == .open(.adminRights), items.last?.action == .open(.admin) {
                items.removeLast()  // The native rights deep link opens the same panel and tab.
            }
            items.append(.init(action:action,summary:summary))
        }
        guard i == words.count else { return nil }
        if let n=items.firstIndex(where:{ $0.action == .launch }), n < items.count-1 {
            let prefix = Array(items[...n])
            let rest = items[(n+1)...].map(\.summary).joined(separator:" ")
            let proposed:LauncherAssistantProposal
            if prefix.count == 1 { proposed = prefix[0] }
            else if case .propose(let p) = AssistantBatch.offer(prefix) { proposed = p } else { return nil }
            return .propose(.init(action:proposed.action,summary:proposed.summary + "\nПосле запуска лаунчер скрыт. Оставшиеся шаги не будут выполнены: " + rest + " Вернись из игры и попроси ещё раз. Выполнить только шаги до запуска включительно?"))
        }
        return items.count == 1 ? .propose(items[0]) : AssistantBatch.offer(items)
    }
}

/// A clarification binds only the missing catalogue field. Package names stay in
/// the existing one-turn query slot; this code never installs or creates a plan.
enum AssistantCatalogSlots {
    private static let tabs: [(String,String)] = [
        (#"текстур[ -]?пак|пак текстур|текстуры"#,"текстуры"),
        (#"мод|моды"#,"мод"),
        (#"шейдер|шейдеры"#,"шейдер")
    ]
    private static let prefix = #"(?i)^(?:(?:открой|зайди в|перейди в|включи раздел) [«„“"]?(?:дополнение|дополнения|каталог)[»“”"]?(?:,? и(?: затем)? |, | затем ))?"#
    private static func fields(_ raw:String) -> (String,String?)? {
        guard raw.count <= 200, !AssistantAdminIntent.isSensitive(raw), !raw.contains("?") else { return nil }
        let s = raw.trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
        for (aliases,category) in tabs {
            let suffix = #"(?:(?:самый )?перв(?:ый|ую|ые) )?(?:"# + aliases + #")$"#
            for verb in ["скачай","установи","загрузи","найди","поищи"] {
                if s.range(of:prefix+verb+" "+suffix, options:.regularExpression) != nil {
                    return (["найди","поищи"].contains(verb) ? "Найди " : "Установи ",category)
                }
            }
        }
        return nil
    }
    private static func namedWithoutTab(_ input:String) -> (String,String)? {
        // Only when the original request explicitly located the search in the
        // catalogue. A random string is not a request to install software.
        let pattern = #"(?i)^(?:открой|зайди в|перейди в) (?:дополнение|дополнения|каталог)(?:,? и(?: затем)? |, | затем )(найди|поищи|скачай|установи|загрузи) ([\p{L}\p{N}][\p{L}\p{N}_+' -]{0,71})$"#
        guard !AssistantAdminIntent.isSensitive(input),
              let re=try? NSRegularExpression(pattern:pattern),
              let match=re.firstMatch(in:input,range:NSRange(input.startIndex...,in:input)),
              let v=Range(match.range(at:1),in:input), let q=Range(match.range(at:2),in:input) else { return nil }
        let name=String(input[q]),verb=String(input[v]).lowercased()
        let invalid = #"(?i)(^| )(?:мод|моды|текстурпак|текстур-пак|текстуры|текстур|шейдер|шейдеры|первый|пакет|ресурс-пак|и|не|или|потом|если|в|затем|пароль|токен|ник|сообщение|открой|установи|запусти)( |$)"#
        guard name.range(of:invalid,options:.regularExpression) == nil else { return nil }
        // Keep established catalogue results for already-resolvable names.
        if case .propose(let p)? = AssistantPlan.parse(input), case .search = p.action { return nil }
        return (["найди","поищи"].contains(verb) ? "Найди " : "Установи ",name)
    }
    static func prompt(_ input:String) -> String? {
        if namedWithoutTab(input) != nil { return "В какой вкладке искать: моды, текстуры или шейдеры?" }
        guard let (_,tab) = fields(input) else { return nil }
        return tab == "текстуры" ? "Как называется текстурпак?" :
               tab == "мод" ? "Как называется мод?" : "Как называется шейдер?"
    }
    static func complete(_ input:String, reply:String) -> String? {
        let cleaned=reply.trimmingCharacters(in:CharacterSet(charactersIn:" «»"))
        if let (verb,name)=namedWithoutTab(input) {
            let pieces = cleaned.lowercased().components(separatedBy:",")
            guard pieces.count <= 2 else { return nil }
            if pieces.count == 2 {
                let repeated=pieces[1].trimmingCharacters(in:.whitespaces)
                let allowed=(verb == "Установи " ? ["установи ","скачай "] : ["найди ","поищи "]).map { $0 + name.lowercased() }
                guard allowed.contains(repeated) else { return nil }
            }
            let tab=pieces[0].replacingOccurrences(of:#"^(?:(?:в|во) (?:разделе|вкладке) )"#,with:"",options:.regularExpression)
                .trimmingCharacters(in:.whitespaces)
            let labels=["моды":"мод","мод":"мод","текстуры":"текстуры","шейдеры":"шейдер","шейдер":"шейдер"]
            guard let label=labels[tab] else { return nil }
            return verb + label + " " + name
        }
        guard let (verb,tab) = fields(input), let category=tab,
              (1...72).contains(cleaned.count),
              cleaned.range(of:#"^[\p{L}\p{N}][\p{L}\p{N} _+'-]*$"#,options:.regularExpression) != nil,
              cleaned.lowercased().range(of:#"(^| )(?:не|отмена|потом|или|вместо|затем|и|первый|любой|да|нет|открой|включи|выключи|зайди|отправь|напиши|установи|скачай|найди|запусти|поставь|пожалуйста|пароль|токен|ник)( |$)"#,options:.regularExpression) == nil,
              !AssistantAdminIntent.isSensitive(cleaned) else { return nil }
        return verb + category + " " + cleaned
    }
}
