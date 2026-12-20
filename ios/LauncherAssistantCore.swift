import Foundation

enum LauncherAssistantSection: String, CaseIterable {
    case settings = "настройки", controls = "управление", graphics = "графика"
    case resources = "ресурсы", catalog = "дополнения", chat = "чат"
    case admin = "админ-панель", adminBlocks = "блокировки чата"
    var title: String { rawValue.capitalized }
}

enum LauncherAssistantAction: Equatable {
    case open(LauncherAssistantSection)
    case gyroEnabled(Bool), deadzone(Double), renderScale(Int)
    case directMessage(recipient: String, body: String)
    case adminBlock(nickname: String), adminUnblock(nickname: String)
}

struct LauncherAssistantProposal: Equatable {
    let id = UUID()
    let action: LauncherAssistantAction
    let summary: String
}

enum LauncherAssistantReply: Equatable {
    case answer(String), clarify(String, [String]), propose(LauncherAssistantProposal)
}

struct LauncherAssistantPending {
    private(set) var proposal: LauncherAssistantProposal?
    init(proposal: LauncherAssistantProposal? = nil) { self.proposal = proposal }
    mutating func confirm(_ id: UUID) -> LauncherAssistantAction? {
        guard let item = proposal, item.id == id else { return nil }
        proposal = nil
        return item.action
    }
    mutating func cancel() { proposal = nil }
}

enum LauncherAssistantCore {
    private static let examples = ["Открой управление", "Что такое мёртвая зона?", "Поставь рендер на 75%"]
    private static let gyroHelp = "Мёртвая зона гироскопа отсекает мелкие повороты телефона. Чем она больше, тем меньше дрожание, но слабые движения могут не сработать. Ищи её в «Управление → Гироскоп»."
    private static let gyroEnableHelp = "В «Управление → Гироскоп» включи гироскоп и подбери чувствительность. Можно также сказать «Включи гироскоп»."
    private static let renderHelp = "Масштаб рендера меняет разрешение игры, а не лаунчера. Можно выбрать 50, 65, 75 или 100%. Изменение применяется при следующем запуске игры."
    private static func clean(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of:"ё",with:"е")
            .split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
    }
    private static func propose(_ action: LauncherAssistantAction, _ summary: String) -> LauncherAssistantReply {
        .propose(.init(action:action,summary:summary))
    }
    private static func singleNickname(_ raw: String) -> String? {
        let name=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let allowed=CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"_-"))
        guard (3...24).contains(name.count), let first=name.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(first),
              name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return name
    }
    static func resolve(_ input: String) -> LauncherAssistantReply {
        guard input.utf8.count <= 8_192 else { return .clarify("Запрос слишком длинный.",examples) }
        let original=input.trimmingCharacters(in:.whitespacesAndNewlines)
        let normalized=clean(original)
        let words=normalized.trimmingCharacters(in:CharacterSet(charactersIn:".?!"))
        if ["помощь","справка","что ты умеешь"].contains(words) {
            return .answer("Помогу найти раздел и объясню настройки. Действия предлагаю отдельно и выполняю только после подтверждения.")
        }
        if ["что такое мертвая зона","зачем нужна мертвая зона","как работает мертвая зона","что такое мертвая зона гироскопа"].contains(words) { return .answer(gyroHelp) }
        if ["как включить гироскоп","где включить гироскоп","где настроить гироскоп"].contains(words) { return .answer(gyroEnableHelp) }
        if ["что такое масштаб рендера","как работает масштаб рендера","что такое масштаб отрисовки"].contains(words) { return .answer(renderHelp) }
        if ["включи гироскоп","включить гироскоп"].contains(words) { return propose(.gyroEnabled(true),"Включить гироскоп?") }
        if ["выключи гироскоп","выключить гироскоп","отключи гироскоп","отключить гироскоп"].contains(words) { return propose(.gyroEnabled(false),"Выключить гироскоп?") }
        let routes: [(String,LauncherAssistantSection)] = [
            ("настройки", .settings), ("управление", .controls), ("графику", .graphics),
            ("графика", .graphics), ("ресурсы", .resources), ("ресурсы игры", .resources),
            ("каталог", .catalog), ("дополнения", .catalog), ("чат", .chat),
            ("админ-панель", .admin), ("админ панель", .admin),
            ("блокировки", .adminBlocks), ("блокировки чата", .adminBlocks),
            ("админ блокировки", .adminBlocks)
        ]
        for verb in ["открой ", "открыть "] where words.hasPrefix(verb) {
            let target=String(words.dropFirst(verb.count))
            if let section=routes.first(where:{ $0.0 == target })?.1 {
                return propose(.open(section),"Открыть раздел «\(section.title)»?")
            }
            return .clarify("Какой раздел открыть?",["Открой настройки","Открой управление","Открой дополнения"])
        }
        for prefix in ["установи мертвую зону ","поставь мертвую зону "] where normalized.hasPrefix(prefix) {
            var value=String(normalized.dropFirst(prefix.count)).trimmingCharacters(in:.whitespaces)
            if value.hasSuffix("°") { value.removeLast(); value=value.trimmingCharacters(in:.whitespaces) }
            value=value.replacingOccurrences(of:",",with:".")
            if value.range(of:"^(?:[0-9]+(?:\\.[0-9]{1,3})?|\\.[0-9]{1,3})$",options:.regularExpression) != nil,
               let n=Double(value), n.isFinite, (0...0.08).contains(n) {
                return propose(.deadzone(n),"Установить мёртвую зону \(value.replacingOccurrences(of:".",with:","))°?")
            }
            return .clarify("Укажи одно число от 0 до 0,080°.",["Установи мёртвую зону 0,012"])
        }
        for prefix in ["установи масштаб рендера ","поставь масштаб рендера ","поставь рендер на ","установи рендер на "] where normalized.hasPrefix(prefix) {
            var value=String(normalized.dropFirst(prefix.count)).trimmingCharacters(in:.whitespaces)
            for suffix in [" процентов", " процента", " процент", "%"] where value.hasSuffix(suffix) {
                value=String(value.dropLast(suffix.count)).trimmingCharacters(in:.whitespaces)
                break
            }
            if let n=Int(value), [50,65,75,100].contains(n), value == String(n) {
                return propose(.renderScale(n),"Установить масштаб рендера \(n)% при следующем запуске игры?")
            }
            return .clarify("Доступны 50, 65, 75 и 100%.",["Поставь рендер на 75%","Поставь рендер на 100%"])
        }
        if normalized.hasPrefix("лс ") || normalized.hasPrefix("напиши ") {
            let fields=original.drop(while:{ !$0.isWhitespace }).split(separator:":",maxSplits:1,omittingEmptySubsequences:false)
            if fields.count == 2, let recipient=singleNickname(String(fields[0])) {
                let body=fields[1].trimmingCharacters(in:.whitespacesAndNewlines)
                if (1...1500).contains(body.count), body.utf8.count <= 6000,
                   !body.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) }) {
                    return propose(.directMessage(recipient:recipient,body:body),"Открыть черновик ЛС для \(recipient): «\(body)»? Сообщение не будет отправлено.")
                }
            }
            return .clarify("Укажи точный ник и текст после двоеточия.",["ЛС Ник: Привет!"])
        }
        let adminWords=original.split(whereSeparator:{ $0.isWhitespace })
        if adminWords.count == 3, clean(String(adminWords[0])) == "админ", let nickname=singleNickname(String(adminWords[2])) {
            switch clean(String(adminWords[1])) {
            case "разблокируй": return propose(.adminUnblock(nickname:nickname),"Открыть проверку разблокировки игрока \(nickname) в общем чате? Права проверит приложение.")
            case "заблокируй": return propose(.adminBlock(nickname:nickname),"Открыть проверку блокировки игрока \(nickname) в общем чате? Права проверит приложение.")
            default: break
            }
        }
        if (words.contains("мертв") || words.contains("мерт") || words.contains("мерная")) && words.contains("зон") {
            return .clarify("Ты имеешь в виду мёртвую зону гироскопа?",["Что такое мёртвая зона?","Установи мёртвую зону 0,012"])
        }
        if ["гироскоп","гераскоп","гиро скоп","гироскп"].contains(where:{ words.contains($0) }) {
            return .clarify("Ты имеешь в виду гироскоп? Что с ним сделать?",["Включи гироскоп","Выключи гироскоп","Что такое мёртвая зона?"])
        }
        if words.contains("блокир") && words.contains("админ") {
            return .clarify("Открыть список блокировок или проверить действие для одного игрока?",["Открой блокировки чата","Админ заблокируй Ник","Админ разблокируй Ник"])
        }
        if words.contains("масштаб") || words.contains("рендер") {
            return .clarify("Объяснить масштаб рендера или изменить его?",["Что такое масштаб рендера?","Поставь рендер на 75%"])
        }
        return .clarify("Не понял запрос. Выбери пример или назови нужный раздел.",examples)
    }
}
