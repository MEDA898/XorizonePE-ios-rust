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
    private static let conversational = "можешь давай прошу пожалуйста переключить отключай отруби выруби деактивируй активировать снижай поменять изменить сделаем выберем вернуть верни откройте покажите перейти откроем врубить вырубить находится отличается чем включаем выключаем активируем деактивируем переключимся бы мне надо нужен нужна нужно короче этот эту просто сделать неа нет точнее передумал погоди стоп отмена отменяю ой поясни объясни подскажи расскажи узнать работает работаете умеешь умеет зачем нужен нужна где найти правильно показать значит означает лучше подробнее коротко повтори еще раз больше меньше чуть для чего"
    private static let neutral: Set<String> = ["привет", "здравствуй", "здравствуйте", "спасибо", "благодарю", "пока", "добрый", "день", "вечер", "доброе", "утро", "приветствую", "что", "можешь", "умеешь", "умеет", "как", "работает", "подскажи", "расскажи", "мне", "пожалуйста", "еще", "раз", "поясни", "объясни", "коротко", "понятно", "ясно", "давай", "помощник", "ассистент", "а", "почему", "зачем", "это", "значит", "такое", "подробнее", "проще", "приведи", "пример", "?"]
    static let lexicon = Set((publicWords + " " + conversational).split(whereSeparator:\.isWhitespace).map(String.init)).union(neutral)
    static let fill: Set<String> = ["и", "а", "затем", "потом", "сначала", "после", "этого"]
    private static let up: Set<String> = ["включи", "включить", "включай", "активируй", "вруби", "активировать", "врубить", "включаем", "активируем"]
    private static let down: Set<String> = ["выключи", "выключить", "отключи", "отключить", "выключай", "убери", "отключай", "отруби", "выруби", "деактивируй", "вырубить", "выключаем", "деактивируем"]
    private static let setValue: Set<String> = ["поставь", "выставь", "установи", "задай", "выбери", "поменяй", "измени", "сделай", "подними", "снизь", "переключи", "переключить", "поменять", "изменить", "сделаем", "выберем", "вернуть", "верни", "снижай", "сделать", "переключимся"]
    private static let open: Set<String> = ["открой", "зайди", "перейди", "покажи", "открыть", "нажми", "откройте", "покажите", "перейти", "откроем", "показать"]
    private static let play: Set<String> = ["нажми", "запусти", "стартуй", "начать"]
    private static let noPlan: Set<String> = ["?", "не", "без", "нельзя", "как", "что", "зачем", "почему", "ли", "или", "вместо", "включен", "выключен", "неа", "нет", "точнее", "передумал", "погоди", "стоп", "отмена", "отменяю", "ой", "поясни", "объясни", "подскажи", "расскажи", "узнать", "где", "найти", "значит", "означает", "больше", "меньше", "чего", "приведи"]
    private static let predicates = up.union(down).union(setValue).union(open).union(play)
    private static func meaningful(_ words:Set<String>) -> Bool {
        features.values.contains { !$0.isDisjoint(with:words) }
    }
    var readOnly: Bool {
        Self.isReadOnly(speechEvidence?.tokens ?? phrase.split(separator:" ").map(String.init))
    }
    private static func isReadOnly(_ tokens:[String]) -> Bool {
        let w = Set(tokens)
        let first = tokens.firstIndex(where:Self.predicates.contains)
        return !w.isDisjoint(with:Self.noPlan) || !Self.meaningful(w) || tokens.indices.contains { i in
            if tokens[i] == "после" { return i+1 >= tokens.count || tokens[i+1] != "этого" || first.map({ i < $0 }) != false }
            if tokens[i] == "сначала", let first { return i > first }
            return false
        }
    }
    private static let features: [String:Set<String>] = [
        "fps":["promotion","fps","фпс","кадров","кадры","гц","герц","частоту","частота"],
        "gyro":["гироскоп","гироскопа"], "render":["масштаб","рендер","рендера","рендеринг","рендеринга","разрешение"],
        "appearance":["вид","оформление","облик","стиль","кошку","кота","ириску","пса","собаку","бублика","маяк","звезду","шар","сферу","глазастика","пушистика"],
        "atlas":["атласа","атлас"],"audio":["кэш","кеш","звуков","звука"],
        "hud":["hud","экранные","кнопки"], "play":["играть","игру"],
        "settings":["настройки"],"controls":["управление"],"resources":["ресурсы"],
        "catalog":["каталог","дополнения","дополнение"],"admin":["админ","админпанель","админ-панель"],"rights":["права"]
    ]
    private static let hints: [String:[String]] = [
        "гироскоп":["гироскоп"], "promotion":["промоушен","про моушн"], "fps":["эф пи эс"], "hud":["хад","худ"],
        "рендер":["рендер"], "60":["шисат","шисят","шестьдесят"], "120":["сто двадцать","сто двацать"],
        "потом":["потом"], "затем":["затем"], "убери":["убери"], "поставь":["поставь"], "выставь":["выставь"],
        "включи":["включи"], "выключи":["выключи"], "вруби":["вруби"], "выруби":["выруби"], "отключи":["отключи"]
    ]
    private static let fuzzy: Set<String> = ["гироскоп","promotion","рендер"]
    private static let speechHead: Set<String> = ["пожалуйста","давай","прошу","можешь","сначала"]
    private static let speechTail: Set<String> = ["пожалуйста","на","до","лимит","режим","этот"]
    private static let speechJoin: Set<String> = ["и","а","потом","затем"]
    private static let speechIDs = ["fps","gyro","hud","render","play"]
    private static let speechNumbers: Set<String> = ["50","60","65","75","100","120","процент","процентов"]
    private static let fpsUnits: Set<String> = ["fps","фпс","кадры","кадров","гц","герц","частота","частоту"]
    private static let fpsValues: Set<String> = ["60","120"]

    private static func fpsAlternative(_ words:[String]) -> Int? {
        guard let i=words.firstIndex(of:"или"), i>0, i+1<words.count,
              words.lastIndex(of:"или")==i,
              fpsValues.contains(words[i-1]), fpsValues.contains(words[i+1]), words[i-1] != words[i+1],
              words.filter({ Int($0) != nil }).count==2 else { return nil }
        let w=Set(words)
        guard !w.isDisjoint(with:fpsUnits), !w.isDisjoint(with:setValue), !w.contains("promotion") else { return nil }
        return i
    }

    private struct SpeechEvidence {
        struct Span: Hashable { let start:Int; let end:Int; let key:String }
        let spans:[Span]
        var tokens:[String] { spans.map(\.key) }
        func slice(_ from:Int,_ to:Int) -> [String]? {
            guard let start=spans.firstIndex(where:{ $0.start==from }),
                  let end=spans.firstIndex(where:{ $0.end==to }), end>=start else { return nil }
            return spans[start...end].map(\.key)
        }
    }

    private static func sound(_ input:String) -> [Character] {
        let w=input.map { c -> Character in
            switch c {
            case "о": "а"
            case "ё","е","э","ы": "и"
            default: c
            }
        }.filter { !" ъь".contains($0) }
        return w.last == "ф" ? Array(w.dropLast()) + ["в"] : w
    }

    private static func oneEdit(_ a:[Character],_ b:[Character]) -> Bool {
        guard abs(a.count-b.count)<=1 else { return false }
        if a.count == b.count {
            let d=a.indices.filter { a[$0] != b[$0] }
            return d.count == 1 || d.count == 2 && d[1] == d[0]+1 && a[d[0]] == b[d[1]] && a[d[1]] == b[d[0]]
        }
        let (short,long) = a.count < b.count ? (a,b) : (b,a)
        let i=short.indices.first(where:{ short[$0] != long[$0] }) ?? short.count
        return short.dropFirst(i).elementsEqual(long.dropFirst(i+1))
    }

    /// Keep only uniquely public sound fragments in an ordinary settings
    /// context. The projection bounds what may leave the phone and later
    /// verifies evidence with the Worker; it never creates or sends a plan.
    private static func validateSpeech(_ raw:[String]) -> SpeechEvidence? {
        guard (2...28).contains(raw.count), !raw.contains(where:{
            $0.range(of:#"^(?:парол|порол|токен|ник|почт|логин|сообщ|личн|пасворд|код|ссыл|адрес|скай|профил|аккаунт|игрок)"#,options:.regularExpression) != nil
        }) else { return nil }
        var i=0, changed=0, spans:[SpeechEvidence.Span]=[]
        while i<raw.count {
            if lexicon.contains(raw[i]) { spans.append(.init(start:i,end:i+1,key:raw[i])); i+=1; continue }
            var exact=Set<SpeechEvidence.Span>(), near=Set<SpeechEvidence.Span>()
            for n in 1...min(3,raw.count-i) {
                let piece=raw[i..<i+n]
                guard piece.allSatisfy({ $0.range(of:#"^[а-яё]{2,14}$"#,options:.regularExpression) != nil }),
                      piece.allSatisfy({ !noPlan.contains($0) && !fill.contains($0) && !predicates.contains($0) }) else { break }
                let f=sound(piece.joined())
                for (key,alternatives) in hints {
                    for alt in alternatives {
                        let a=sound(alt), span=SpeechEvidence.Span(start:i,end:i+n,key:key)
                        if f==a { exact.insert(span) }
                        else if n==1, f.count>=6, fuzzy.contains(key), oneEdit(f,a) { near.insert(span) }
                    }
                }
            }
            let possible=exact.isEmpty ? near : exact
            guard possible.count==1, let span=possible.first else { return nil }
            changed+=1
            guard changed<=10 else { return nil }
            spans.append(span); i=span.end
        }
        let result=SpeechEvidence(spans:spans), t=result.tokens
        guard changed>0, Set(t).isDisjoint(with:noPlan.subtracting(["или"])), let first=t.first, let last=t.last,
              !speechJoin.contains(first), !speechJoin.contains(last) else { return nil }
        func clause(_ part:[String])->Bool {
            let useful=part.filter { !speechHead.contains($0) && !speechTail.contains($0) }
            guard let head=useful.first else { return false }
            let labels=speechIDs.filter { !(features[$0] ?? []).isDisjoint(with:useful) }
            guard labels.count==1, let id=labels.first else { return false }
            if id=="play" { return [["играть"],["нажми","играть"],["запусти","игру"],["начать","игру"]].contains(useful) }
            guard up.contains(head) || down.contains(head) || setValue.contains(head) else { return false }
            let alternative = id=="fps" && fpsAlternative(useful) != nil
            return useful.dropFirst().allSatisfy { features[id]?.contains($0)==true || speechNumbers.contains($0) ||
                ($0=="или" && alternative) }
        }
        var group:[String]=[], groups=0
        for word in t {
            if speechJoin.contains(word) {
                if !group.isEmpty {
                    guard clause(group) else { return nil }
                    groups+=1; group=[]
                }
            } else { group.append(word) }
        }
        guard groups<6, clause(group) else { return nil }
        return result
    }

    private struct ValueSlot {
        let kind:String
        let range:Range<Int>
        let uncertain:Bool
        let alternative:Bool
    }
    private var valueSlot:ValueSlot? {
        let raw=phrase.split(separator:" ").map(String.init)
        let spans=speechEvidence?.spans ?? raw.enumerated().map { .init(start:$0.offset,end:$0.offset+1,key:$0.element) }
        let projected=spans.map(\.key)
        if Self.isReadOnly(projected.filter({ $0 != "или" })) { return nil }
        var groups:[[SpeechEvidence.Span]]=[], group:[SpeechEvidence.Span]=[]
        for span in spans {
            if Self.speechJoin.contains(span.key) {
                if !group.isEmpty { groups.append(group); group=[] }
            } else { group.append(span) }
        }
        if !group.isEmpty { groups.append(group) }
        let slots=groups.compactMap { g -> ValueSlot? in
            let t=g.map(\.key), w=Set(t)
            let labels=Self.features.filter { !$0.value.isDisjoint(with:w) }.map(\.key)
            guard labels.count==1, let kind=labels.first, ["fps","render"].contains(kind), let end=g.last?.end,
                  !w.isDisjoint(with:Self.setValue) else { return nil }
            if kind=="fps" && (!w.isDisjoint(with:Self.up) || !w.isDisjoint(with:Self.down) || !w.isDisjoint(with:Self.play) ||
                               !w.isDisjoint(with:["процент","процентов","мб"])) { return nil }
            let digits=g.filter { Int($0.key) != nil }
            if digits.isEmpty && !w.contains("или") {
                return .init(kind:kind,range:end..<end,uncertain:false,alternative:false)
            }
            guard kind=="fps", !w.isDisjoint(with:Self.fpsUnits), !w.contains("promotion") else { return nil }
            if let i=Self.fpsAlternative(t) {
                return .init(kind:kind,range:g[i-1].start..<g[i+1].end,uncertain:false,alternative:true)
            }
            if let digit=digits.first, digits.count==1, !w.contains("или"), Self.fpsValues.contains(digit.key),
               !raw[digit.start..<digit.end].elementsEqual([digit.key]) {
                return .init(kind:kind,range:digit.start..<digit.end,uncertain:true,alternative:false)
            }
            return nil
        }
        let required=slots.filter { !$0.uncertain }
        let best=required.isEmpty ? slots : required
        guard best.count==1, let slot=best.first,
              !readOnly || (slot.alternative && projected.filter({$0=="или"}).count==1) else { return nil }
        return slot
    }
    var acceptsSpokenValue:Bool { valueSlot != nil }
    var noisy:Bool { speechEvidence != nil }

    /// Keep a clarifying answer as data, not a second queued command. No
    /// transcript/history is sent. The original sanitized request + detail are
    /// re-planned by the model; the new proof must bind both exactly.
    func withDetail(_ reply:String) -> AssistantPublicPlan? {
        guard reply.count <= 70 else { return nil }
        if let slot=valueSlot {
            let simple=reply.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
            let isFPS=slot.kind=="fps"
            let pattern = isFPS ? #"^(?:на )?(60|120|шестьдесят|сто двадцать|сто двацать|шисат|шысят|шысат)(?: ?(?:fps|фпс|гц|эфпээс|эф пи эс))?$"# :
                #"^(?:на )?(50|65|75|100)(?: ?(?:%|процент|процентов))?$"#
            guard let hit=simple.range(of:pattern,options:.regularExpression), hit==simple.startIndex..<simple.endIndex else { return nil }
            let normalized=simple.replacingOccurrences(of:pattern,with:"$1",options:.regularExpression)
            let value = Int(normalized) ?? (["сто двадцать","сто двацать"].contains(normalized) ? 120 : 60)
            var words=phrase.split(separator:" ").map(String.init)
            // Only an explicit user's reply fills or replaces this numeric
            // slot; other action words and their order remain unchanged.
            if isFPS { words.replaceSubrange(slot.range,with:[String(value)]) }
            else {
                let end=slot.range.upperBound
                let segment=(end>0 && ["на","до"].contains(words[end-1]) ? [] : ["на"]) + [String(value),"процентов"]
                words.insert(contentsOf:segment,at:end)
            }
            guard let joined=Self(words.joined(separator:" ")), !joined.readOnly else { return nil }
            return joined
        }
        guard !readOnly, !noisy, let joined=Self(phrase+" "+reply), !joined.readOnly else { return nil }
        let detail=joined.phrase.dropFirst(phrase.count).split(separator:" ").map(String.init)
        guard (1...6).contains(detail.count),
              Set(detail).isDisjoint(with:Self.predicates.union(Self.fill).union(["не","без","если","играть","админ","права","или"])),
              !detail.allSatisfy({ ["на","до","во","меня","в","у","пожалуйста"].contains($0) })
        else { return nil }
        return joined
    }
    /// One follow-up to a public help answer. Bind only short, known
    /// clarification words to the previous safe question, not model text,
    /// private history, or any old action.
    func withHelpFollowUp(_ raw:String) -> AssistantPublicPlan? {
        guard readOnly, raw.utf8.count <= 80,
              Self.meaningful(Set(phrase.split(separator:" ").map(String.init))) else { return nil }
        let allowed: Set<String> = ["а","почему","зачем","что","это","значит","подробнее","проще","коротко",
                                    "приведи","пример","объясни","поясни","еще","раз","пожалуйста"]
        let cues: Set<String> = ["почему","зачем","значит","подробнее","проще","пример","объясни","поясни"]
        let follow = raw.lowercased().replacingOccurrences(of:"ё",with:"е")
          .split(whereSeparator:{ $0.isWhitespace || ",.;!?".contains($0) }).map(String.init)
        guard (1...6).contains(follow.count), follow.allSatisfy(allowed.contains),
              !Set(follow).isDisjoint(with:cues),
              !raw.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl })
        else { return nil }
        let earlier = phrase.hasSuffix(" ?") ? String(phrase.dropLast(2)) : phrase
        return Self(earlier + " " + follow.joined(separator:" ") + "?")
    }
    let phrase: String
    private let speechEvidence: SpeechEvidence?
    init?(_ raw:String) {
        guard raw.utf8.count <= 600, !raw.isEmpty,
              !raw.unicodeScalars.contains(where: { $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) }),
              raw.range(of:#"[^\p{L}0-9 ,.;:!?%«»„“”"‑-]"#,options:.regularExpression) == nil else { return nil }
        let query = raw.trimmingCharacters(in:.whitespaces)
        let question = query.hasSuffix("?")
        if query.dropLast(question ? 1 : 0).contains("?") { return nil }
        var s = query.lowercased().replacingOccurrences(of:"ё",with:"е")
        // Normalize public proper nouns and unit spelling only, not a command, polarity, or value.
        for (pattern,word) in [
            (#"(?<![\p{L}0-9])(?:(?:про|pro|pal)[ ‑-]?(?:motion|моуш[еэ]н|моушн|ноушен|нолшен)|промоушн)(?![\p{L}0-9])"#,"promotion"),
            (#"(?<=[0-9])\s*(?:эф пи эс|фес|фпс|fps)(?!\p{L})"#," fps"),
            (#"(?<=[0-9])\s*%"#," процентов"),
            (#"(?<![\p{L}0-9])шестьдесят(?![\p{L}0-9])"#,"60"),
            (#"(?<![\p{L}0-9])сто двадцать(?![\p{L}0-9])"#,"120")
        ] { s = s.replacingOccurrences(of:pattern,with:word,options:.regularExpression) }
        var tokens = s.split(whereSeparator:{ $0.isWhitespace || ",.;:!?«»„“”\"".contains($0) }).map(String.init)
        guard !tokens.isEmpty else { return nil }
        if question { tokens.append("?") }
        guard tokens.count<=40 else { return nil }
        if tokens.allSatisfy(Self.lexicon.contains) {
            guard Self.meaningful(Set(tokens)) || tokens.allSatisfy(Self.neutral.contains) else { return nil }
            speechEvidence=nil
        } else {
            guard let evidence=Self.validateSpeech(tokens) else { return nil }
            speechEvidence=evidence
        }
        phrase = tokens.joined(separator:" ")
        guard phrase.utf8.count <= 360 else { return nil }
    }

    /// The displayed confirmation never comes from model text; only these
    /// reversible settings/read-only destinations and a confirmed launch exist.
    func check(_ rows:[AssistantPlanWire.Step]) -> LauncherAssistantReply? {
        guard (1...8).contains(rows.count), !readOnly else { return nil }
        let words = phrase.split(separator:" ").map(String.init)
        guard let last = (speechEvidence?.tokens ?? words).last, !Self.fill.contains(last) else { return nil }
        var i = 0, items:[LauncherAssistantProposal] = []
        for row in rows {
            guard Set(row.keys) == ["kind","id","value","proof"], row["kind"] == "capability",
                  let id = row["id"], let value = row["value"], let proof = row["proof"] else { return nil }
            guard !proof.isEmpty, proof.utf8.count <= 400,
                  !proof.unicodeScalars.contains(where: {
                      $0.properties.generalCategory == .format ||
                      (CharacterSet.controlCharacters.contains($0) && ![9,10,13].contains($0.value))
                  }) else { return nil }
            let formatting = CharacterSet(charactersIn:"«»„“”\"'.,;:!?")
            let matched = proof.lowercased().replacingOccurrences(of:"ё",with:"е")
                .split(whereSeparator:\.isWhitespace)
                .map { $0.trimmingCharacters(in:formatting) }.filter { !$0.isEmpty }
            while i < words.count && words[i] != matched.first {
                if let speechEvidence {
                    guard let next=speechEvidence.spans.first(where:{ $0.start == i }), Self.fill.contains(next.key) else { break }
                    i=next.end
                } else {
                    guard Self.fill.contains(words[i]) else { break }
                    i+=1
                }
            }
            guard !matched.isEmpty, i+matched.count <= words.count,
                  words[i..<i+matched.count].elementsEqual(matched) else { return nil }
            let validated:[String]
            if let speechEvidence {
                guard let slice=speechEvidence.slice(i,i+matched.count) else { return nil }
                validated=slice
            } else { validated=matched }
            i += matched.count
            guard let first=validated.firstIndex(where:{ !Self.fill.contains($0) }),
                  let last=validated.lastIndex(where:{ !Self.fill.contains($0) }) else { return nil }
            let part = Array(validated[first...last])
            let w = Set(part), verbs = part.filter(Self.predicates.contains)
            // A second goal cannot be hidden in the evidence of the first.
            guard verbs.count <= 1, Self.features.filter({ !$0.value.isDisjoint(with:w) }).map(\.key) == [id] else { return nil }
            let nums = part.compactMap(Int.init)
            if w.contains("если") || w.contains("доступ") {
                guard id == "admin", part.joined(separator:" ").hasSuffix("если у меня есть доступ") else { return nil }
            }
            let on = !w.isDisjoint(with:Self.up), off = !w.isDisjoint(with:Self.down)
            let set = !w.isDisjoint(with:Self.setValue)
            let percent = w.contains("процентов") || w.contains("процент"), mb = w.contains("мб")
            let action: LauncherAssistantAction
            let summary: String
            switch id {
            case "fps":
                guard let n=Int(value), String(n) == value, [60,120].contains(n), !percent, !mb else { return nil }
                if w.contains("promotion") && (on || off) {
                    // In "turn off ProMotion 120 FPS", 120 names the feature.
                    guard n == (on ? 120 : 60), nums.isEmpty || nums == [120] else { return nil }
                } else {
                    guard (on || set) && !off, nums == [n] else { return nil }
                }
                action = .fps(n); summary = "Выбрать лимит \(n) FPS."
            case "render":
                guard set, !mb, let n=Int(value), String(n) == value, nums == [n], [50,65,75,100].contains(n) else { return nil }
                action = .renderScale(n); summary = "Выбрать масштаб рендера \(n)%."
            case "appearance":
                let names:[AssistantStyle:Set<String>] = [.calico:["кошку","кота","ириску"],.terrier:["пса","собаку","бублика"],.beacon:["маяк"],.star:["звезду"],.sphere:["шар","сферу"],.eyes:["глазастика"],.pet:["пушистика"]]
                guard set, nums.isEmpty, !percent, !mb, let style=AssistantStyle(rawValue:value),
                      names.filter({ !$0.value.isDisjoint(with:w) }).map(\.key) == [style] else { return nil }
                action = .appearance(style); summary = "Выбрать облик «" + style.title + "»."
            case "atlas","audio":
                guard set, mb, !percent, let n=Int(value), String(n) == value, nums == [n],
                      (id == "atlas" ? [64,128,256] : [16,32,64]).contains(n) else { return nil }
                action = id == "atlas" ? .atlas(n) : .audioCache(n)
                summary = (id == "atlas" ? "Память атласа · " : "Кэш звуков · ") + value + " МБ."
            case "gyro","hud":
                guard nums.isEmpty, !percent, !mb, on != off, value == (on ? "on" : "off") else { return nil }
                action = id == "gyro" ? .gyroEnabled(on) : .hud(on)
                summary = (on ? "Включить " : "Выключить ") + (id == "gyro" ? "гироскоп." : "кнопки HUD.")
            case "play":
                guard value == "start", nums.isEmpty, !percent, !mb,
                      !w.isDisjoint(with:Self.play) || [["играть"],["хочу","играть"],["давай","играть"]].contains(part) else { return nil }
                action = .launch; summary = "Нажать «Играть»."
            default:
                let pages:[String:LauncherAssistantSection] = ["settings":.settings,"controls":.controls,"resources":.resources,"catalog":.catalog,"admin":.admin,"rights":.adminRights]
                guard let page=pages[id], value == "open", !w.isDisjoint(with:Self.open), nums.isEmpty, !percent, !mb else { return nil }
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
