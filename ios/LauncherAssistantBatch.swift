import Foundation

/// Only operations with a synchronous, observable result may have successors.
/// External work, pickers and additional confirmations are terminal barriers.
enum AssistantBatch {
    static func canContinue(after action:LauncherAssistantAction) -> Bool {
        switch action {
        case .open(.admin),.open(.adminRights),.open(.adminBlocks),.open(.chat),.quickProfile(nil): return false
        case .open, .home, .appearance, .controlsPage, .skins, .addon, .quickProfile(.some),
             .showGyroscope, .gyroEnabled, .deadzone, .renderScale, .fps, .memory,
             .atlas, .audioCache, .hud, .sensitivity100, .benchmark(false), .alex: return true
        default: return false
        }
    }

    static func valid(_ actions:[LauncherAssistantAction]) -> Bool {
        guard !actions.isEmpty, actions.dropLast().allSatisfy(canContinue) else { return false }
        return actions.allSatisfy {
            switch $0 {
            case .telegram, .neighborNews, .openChatPlayer, .chatWindow, .batch, .installSelected, .adminBlock, .adminUnblock, .open(.admin), .open(.adminRights), .open(.adminBlocks): false
            default: true
            }
        }
    }

    // Only validated cloud plans reach this allowlist. Any unknown or protected
    // action keeps confirmation for the entire batch; never execute a prefix.
    static func mayAutoRunGemma(_ action:LauncherAssistantAction) -> Bool {
        switch action {
        case .batch(let actions):
            return valid(actions) && actions.allSatisfy(mayAutoRunGemma)
        case .open(let section):
            return [.settings,.controls,.graphics,.resources,.catalog,.news,.assistant].contains(section)
        case .home, .controlsPage, .appearance, .fps, .renderScale, .hud,
             .showGyroscope, .gyroEnabled, .deadzone, .sensitivity100, .addon,
             .benchmark(start:false), .search:
            // .search routes to the catalog; the actual .installSelected action
            // is separately confirmed after checking the exact package/source.
            return true
        default:
            return false
        }
    }

    static func offer(_ items:[LauncherAssistantProposal]) -> LauncherAssistantReply {
        let actions = items.map(\.action)
        guard valid(actions) else {
            return .clarify("Для одного из шагов нужен отдельный результат. Выполнить его последним?",[])
        }
        if items.count == 1 { return .propose(items[0]) }
        let details = items.enumerated().map { index,item in
            let label: String
            if case .quickProfile(let name?) = item.action, index < items.count - 1 {
                label = "Сохранить игровой ник «" + name + "» штатной галочкой."
            } else { label = item.summary }
            return String(index+1) + ". " + label
        }
        return .propose(.init(action:.batch(actions),summary:details.joined(separator:"\n")))
    }

    static func parts(_ input:String) -> [String] {
        let lower = input.lowercased()
        guard input.utf8.count <= 8192, !input.contains("?"), !input.contains("\n"),
              !["отправ","напиши","сообщени","лс ","админ","заблокир","префикс","пароль","токен","секрет"].contains(where:lower.contains)
        else { return [input] }
        if case .propose = AssistantPlan.parse(input) { return [input] }
        // «Нажми играть» is one action, unlike «и играть» after a setting.
        let parts = input.replacingOccurrences(
            of:#"(?:,\s*|;\s*|(?<!нажми)(?<!\s)\s+)(?:(?:а затем|а потом|и|затем|потом|после этого)\s+)*(?=(?:задай|подними|снизь|вруби|активируй|включи|отключи|выключи|поставь|выставь|смени|измени|поменяй|открой|покажи|перейди|зайди|войди|загляни|нажми|запусти|проверь|сделай|найди|введи|установи|выбери|скачай|загрузи|вернись|играть|поищи)(?:\s|$))"#,
            with:"\n",options:[.regularExpression,.caseInsensitive]).components(separatedBy:"\n")
        guard parts.count > 1 else { return [input] }
        var result:[String] = []
        var i = 0
        while i < parts.count {
            var length = min(4,parts.count-i)
            while length > 1 {
                let phrase = parts[i..<i+length].joined(separator:", ")
                if case .propose = AssistantPlan.parse(phrase) { break }
                length -= 1
            }
            result.append(parts[i..<i+length].joined(separator:", "))
            i += length
        }
        return result.count == 1 ? [input] : result
    }

    static func local(_ text:String) -> LauncherAssistantReply? {
        let clauses = parts(text)
        guard clauses.count > 1 else { return nil }
        var items:[LauncherAssistantProposal] = []
        for clause in clauses {
            let resolved = LauncherAssistantCore.resolveSingle(clause)
            guard case .propose(let item) = resolved else {
                if case .clarify = resolved { return resolved }
                return .clarify("Не понял шаг " + String(items.count + 1) + ". Какое действие требуется?",[])
            }
            items.append(item)
        }
        return offer(items)
    }

    static func ambiguousName(_ part:String) -> Bool {
        part.range(of:#"^(?:смени|измени|поменяй) (?:имя|ник) на "#,options:[.regularExpression,.caseInsensitive]) != nil
    }
    static func invalidGameName(_ part:String) -> Bool {
        guard let start = part.range(of:#"^(?:смени|измени|поменяй) (?:игровой ник|игровое имя|ник игрока|ник в игре) на "#,options:[.regularExpression,.caseInsensitive]) else { return false }
        let name = part[start.upperBound...].trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
        return name.range(of:#"^[A-Za-z0-9_]{3,24}$"#,options:.regularExpression) == nil
    }

    // Accept an explicit replacement only. Never silently erase spaces in a nickname.
    static func clarify(_ original:String, with reply:String) -> String? {
        var clauses = parts(original)
        if let index = clauses.firstIndex(where:invalidGameName),
           reply.range(of:#"^(?:игров(?:ой|ое)(?: ник| имя)? )?[A-Za-z0-9_]{3,24}$"#,options:[.regularExpression,.caseInsensitive]) != nil,
           let corrected = reply.split(separator:" ").last {
            clauses[index] = "Поменяй ник игрока на " + corrected
            return clauses.joined(separator:", ")
        }
        guard let index = clauses.firstIndex(where:ambiguousName) else { return nil }
        let title = reply.lowercased()
        let name = clauses[index].split(separator:" ").dropFirst(3).joined(separator:" ")
        if ["игровой","игровое","в игре","игрока","игровое имя"].contains(title) {
            clauses[index] = "Поменяй ник игрока на " + name
        } else if ["в чате","чат","чата","ник чата"].contains(title) {
            clauses[index] = "Поменяй ник чата на " + name
        } else if reply.range(of:#"^игров(?:ой|ое)(?: ник| имя)? [A-Za-z0-9_]{3,24}$"#,options:[.regularExpression,.caseInsensitive]) != nil,
                  let exact = reply.split(separator:" ").last {
            clauses[index] = "Поменяй ник игрока на " + exact
        } else { return nil }
        return clauses.joined(separator:", ")
    }
}

extension LauncherAssistantAction {
    var steps: [LauncherAssistantAction] {
        if case .batch(let actions) = self { return actions }
        return [self]
    }
}

// Normalize only complete public clauses before either resolver sees them.
// Keep the original transcript for display and never rewrite a message body.
enum AssistantDictation {
    enum Preflight {
        case proceed(String, corrected: Bool)
        case clarify(String)
    }

    private static let correction = try! NSRegularExpression(
        pattern:#"(?i)(?<![\p{L}\p{N}_])(?:нет(?:[ \-‑–—]+нет)*|точнее|вернее|(?:я )?передумал(?:а)?|отмена)(?![\p{L}\p{N}_])"#)
    private static let quotation = try! NSRegularExpression(pattern:#"«[^»]*»|“[^”]*”|„[^“”]*[“”]|"[^"]*""#)
    private static let commandStart = #"(?i)^(?:пожалуйста[, ]+)?(?:включи|активируй|отключи|выключи|вруби|поменяй|измени|смени|выбери|поставь|выставь|установи|задай|нажми|открой|перейди|зайди|покажи|запусти|сделай|начни|проверь|прогони|найди|поищи|введи|скачай|загрузи|вернись|играть|отправь|напиши|подготовь|заблокируй|разблокируй)(?:\s|$)"#
    private static let conflictingFPSUnit = #"(?i)^(?:пожалуйста[, ]+)?(?:включи|активируй|вруби|поставь|выставь|установи|задай|выбери|поменяй|измени)\s+(?:лимит(?:\s+(?:fps|фпс|кадров|частоты кадров))?|частоту кадров|(?:pro|про)\s?(?:motion|моушен|моушн))\s+(?:на\s+)?(?:[0-9]+(?:[.,][0-9]+)?|[а-яё]+(?:\s+[а-яё]+){0,3})\s*(?:%|процент(?:а|ов)?)(?:[.!]|$)"#

    static func preflight(_ raw:String) -> Preflight {
        guard raw.utf8.count <= 8192 else { return .proceed(raw,corrected:false) }
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:",;.?!…:—–-"))
        let whole = NSRange(raw.startIndex...,in:raw)
        let quoted = quotation.matches(in:raw,range:whole).map(\.range)
        let candidates = correction.matches(in:raw,range:whole).compactMap { match -> Range<String.Index>? in
            guard !quoted.contains(where:{ NSLocationInRange(match.range.location,$0) }),
                  let range = Range(match.range,in:raw) else { return nil }
            let before = String(raw[..<range.lowerBound])
            let after = String(raw[range.upperBound...]).trimmingCharacters(in:trim)
            let start = before.trimmingCharacters(in:trim).isEmpty
            let pause = before.trimmingCharacters(in:.whitespacesAndNewlines).last.map { ",;.!?…:—–".contains($0) } ?? false
            let followsAction = before.trimmingCharacters(in:trim).range(of:commandStart,options:.regularExpression) != nil
            let replacesWithAction = after.range(of:commandStart,options:.regularExpression) != nil
            return start || (followsAction && (pause || after.isEmpty || replacesWithAction)) ? range : nil
        }
        var text = raw
        var corrected = false
        if let last = candidates.last {
            let lower = raw.lowercased()
            let replacement = String(raw[last.upperBound...]).trimmingCharacters(in:trim)
            let protected = AssistantAdminIntent.isSensitive(raw) ||
                ["напиши","отправ","сообщен","лс ","черновик","пароль","токен","личн","секрет","https:","http:","@"].contains(where:lower.contains)
            let uncertain = raw.contains("?") ||
                raw.unicodeScalars.contains(where:{ $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) }) ||
                lower.range(of:#"(?<![а-яё])(?:если|иначе|когда|пока|кроме)(?![а-яё])"#,options:.regularExpression) != nil
            guard !protected, !uncertain,
                  replacement.range(of:commandStart,options:.regularExpression) != nil else {
                return .clarify("Какую команду нужно выполнить в итоге? Повтори только окончательный вариант.")
            }
            text = replacement
            corrected = true
        }
        if !text.contains("?"), AssistantBatch.parts(text).contains(where: {
            $0.trimmingCharacters(in:.whitespaces).range(of:conflictingFPSUnit,options:.regularExpression) != nil
        }) {
            return .clarify("FPS измеряются в кадрах в секунду, не в процентах. Повтори цепочку и укажи 60 или 120 FPS.")
        }
        return .proceed(normalize(text),corrected:corrected)
    }

    // Whole public destinations only. Never autocorrect slot contents or infer a write.
    private static let destinations = [
        (#"дополнени(?:е|я|й|ю|ям|ях)|каталог(?:у|е)?(?: дополнений)?|аддоны|addons"#, "дополнения"),
        (#"настрой(?:ки|кам|ках|ке)|параметр(?:ы|ам)|settings"#, "настройки"),
        (#"управлени(?:е|я|ю|и)|controls"#, "управление"),
        (#"ресурс(?:ы|ам|ах)|resources"#, "ресурсы"),
        (#"график(?:а|у|е|и)|graphics"#, "графику"),
        (#"помощник(?:у|а)?|ассистент(?:у|а)?"#, "помощника")
    ]

    private static func navigation(_ value:String) -> String? {
        let prefix = #"^(?:открой|открыть|открои|покажи|перейди|перейти|зайди|зайти|войди|загляни|переключись|нажми|open)(?: мне)? (?:пожалуйста )?(?:(?:в|во|на|к|ко) )?(?:(?:раздел|разделу|вкладку|вкладке|страницу|кнопку) )?[„“«"]?"#
        guard let start = value.range(of:prefix, options:.regularExpression) else { return nil }
        let target = String(value[start.upperBound...])
        for (pattern,label) in destinations {
            if target.range(of:"^(?:" + pattern + #")[“”»"]?(?:,? пожалуйста)?$"#,options:.regularExpression) != nil {
                return "Открой " + label
            }
        }
        // One missed, extra, substituted or transposed letter in a single
        // long public label. Never use fuzzy matching for values or commands.
        guard (6...12).contains(target.count),
              target.range(of:"^[а-яё]+$",options:.regularExpression) != nil else { return nil }
        let candidates = destinations.map { $0.1 }.filter { label in
            let typed = Array(target), known = Array(label)
            if abs(typed.count-known.count) == 1 {
                var longer = typed.count > known.count ? typed : known
                let shorter = typed.count > known.count ? known : typed
                let first = shorter.indices.first { shorter[$0] != longer[$0] } ?? shorter.count
                longer.remove(at:first)
                return longer == shorter
            }
            guard typed.count == known.count else { return false }
            let diff = typed.indices.filter { typed[$0] != known[$0] }
            if diff.count == 1 { return true }
            guard diff.count == 2, diff[0]+1 == diff[1] else { return false }
            return typed[diff[0]] == known[diff[1]] && typed[diff[1]] == known[diff[0]]
        }
        guard candidates.count == 1 else { return nil }
        return "Открой " + candidates[0]
    }

    static func normalize(_ raw:String) -> String {
        let lower = raw.lowercased()
        guard raw.utf8.count <= 8192, !raw.contains("?"),
              lower.range(of:#"(?<![а-я])(?:не|без|нельзя)(?![а-я])"#,options:.regularExpression) == nil,
              !raw.unicodeScalars.contains(where:{ $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) }),
              !AssistantAdminIntent.isSensitive(raw),
              !["напиши","отправ","сообщен","лс ","черновик","пароль","токен","личн","секрет"].contains(where:lower.contains)
        else { return raw }
        let text = raw.replacingOccurrences(of:#"^(?:(?:привет|здравствуй|пожалуйста|добрый день)[,.! ]+)+"#,
            with:"",options:[.regularExpression,.caseInsensitive])
        let clauses = AssistantBatch.parts(text)
        var output:[String] = []
        for part in clauses {
            let value = part.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator:" ")
                .trimmingCharacters(in:CharacterSet(charactersIn:"!."))
            if let destination = navigation(value) {
                output.append(destination)
                continue
            }
            // A multi-step request must distinguish the chat identity from the game name.
            if clauses.count > 1, value.range(of:#"^(?:смени|поменяй|измени) мой ник на "#,options:.regularExpression) != nil {
                output.append(part.replacingOccurrences(of:" мой ник на ",with:" ник на ",options:.caseInsensitive))
                continue
            }
            if value.range(of:#"^(?:нажми|открой|включи|покажи|перейди)(?: на| в)?(?: раздел| кнопку)? [„“«"]?(?:настройки|параметры)[“”»"]?$"#,options:.regularExpression) != nil {
                output.append("Открой настройки")
                continue
            }
            if value.range(of:#"^(?:включи|активируй|вруби) (?:pro ?motion|про ?моушен|про ?моушн|про ?нолшен|про ?ноушен|нолшен|ноушен)$"#,options:.regularExpression) != nil {
                if output.last == "Открой настройки" { output.removeLast() }
                output.append("включи promotion 120 fps")
                continue
            }
            let render = #"^(?:поставь|установи|выставь|измени|выбери) (?:масштаб рендера|рендер)(?: на)? (пятьдесят|шестьдесят пять|семьдесят пять|сто|50|65|75|100) ?(?:%|процент(?:а|ов)?)$"#
            if let match = try? NSRegularExpression(pattern:render).firstMatch(in:value,range:NSRange(value.startIndex...,in:value)),
               let number = Range(match.range(at:1),in:value) {
                let token = String(value[number])
                let digits = ["пятьдесят":"50","шестьдесят пять":"65","семьдесят пять":"75","сто":"100"][token] ?? token
                output.append("поставь масштаб рендера на " + digits + "%")
                continue
            }
            let fps = #"^(?:включи|поставь|выставь|задай|установи|активируй|переключи)(?: лимит)?(?: pro ?motion| про ?моушен| про ?моушн| про ?нолшен| про ?ноушен| нолшен| ноушен)?(?: на)? (?:сто двадцать|шестьдесят|120|60) ?(?:fps|фпс|эф пи эс|кадров в секунду|кадров|гц|герц)$"#
            if value.range(of:fps,options:.regularExpression) != nil {
                let high = value.contains("120") || value.contains("сто двадцать")
                if !high && ["motion","моуш","нолшен","ноушен"].contains(where:value.contains) { return raw }
                // settings.fps itself requires open(settings) as its first step.
                if output.last == "Открой настройки" { output.removeLast() }
                output.append(high ? "включи promotion 120 fps" : "поставь 60 fps")
            } else { output.append(part) }
        }
        return output == clauses && text == raw ? raw : output.joined(separator:", ")
    }

    static func needsPackageName(_ text:String) -> Bool {
        text.range(of:#"(?i)(?:скачай|установи|загрузи|поставь) (?:самый )?перв(?:ый|ую|ые) (?:текстур[ -]?пак|текстур[уы]|пак текстур|мод|шейдер)(?:[ !.,]|$)"#,options:.regularExpression) != nil
    }
}
