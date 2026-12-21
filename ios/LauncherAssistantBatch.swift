import Foundation

/// Only operations with a synchronous, observable result may have successors.
/// External work, pickers and additional confirmations are terminal barriers.
enum AssistantBatch {
    static func canContinue(after action:LauncherAssistantAction) -> Bool {
        switch action {
        case .open(.admin),.open(.adminBlocks),.open(.chat),.quickProfile(nil): return false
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
            case .batch, .installSelected, .adminBlock, .adminUnblock, .open(.admin), .open(.adminBlocks): false
            default: true
            }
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
        let parts = input.replacingOccurrences(
            of:#"(?:,\s*|;\s*|\s+)(?:(?:и|затем|потом|после этого)\s+)*(?=(?:задай|подними|снизь|вруби|активируй|включи|отключи|выключи|поставь|выставь|смени|измени|поменяй|открой|покажи|перейди|зайди|нажми|запусти|проверь|сделай|найди|введи|установи|выбери|скачай|загрузи|вернись|играть|поищи)(?:\s|$))"#,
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
            if value.range(of:#"^(?:нажми|открой|включи|покажи|перейди)(?: на| в)?(?: раздел| кнопку)? [„“«"]?(?:настройки|параметры)[“”»"]?$"#,options:.regularExpression) != nil {
                output.append("Открой настройки")
                continue
            }
            let fps = #"^(?:включи|поставь|выставь|задай|установи|активируй|переключи)(?: лимит)?(?: pro ?motion| про ?моушен| про ?моушн)?(?: на)? (?:сто двадцать|шестьдесят|120|60) ?(?:fps|фпс|эф пи эс|кадров в секунду|кадров|гц|герц)$"#
            if value.range(of:fps,options:.regularExpression) != nil {
                let high = value.contains("120") || value.contains("сто двадцать")
                if !high && (value.contains("motion") || value.contains("моуш")) { return raw }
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
