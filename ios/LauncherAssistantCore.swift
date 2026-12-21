import Foundation

enum LauncherAssistantSection: String, CaseIterable {
    case settings = "настройки", controls = "управление", graphics = "графика"
    case resources = "ресурсы", catalog = "дополнения", chat = "чат"
    case profile = "профиль", news = "что нового", assistant = "помощник"
    case admin = "админ-панель", adminBlocks = "блокировки чата", adminRights = "права в админ-панели"
    var title: String { rawValue.capitalized }
}

enum AssistantSensitivity: String, CaseIterable {
    case swipe = "обзор пальцем", horizontal = "гироскоп по горизонтали", vertical = "гироскоп по вертикали"
    var command: String { "Поставь " + rawValue + " на 100%" }
}

enum AssistantAddon: String, CaseIterable {
    case textures = "текстуры", mods = "моды", shaders = "шейдеры", installed = "установленные дополнения"
}

struct AssistantSearch: Equatable {
    let tab: AssistantAddon
    let query: String
    let install: Bool

    static func parse(_ input:String) -> LauncherAssistantReply? {
        let lower = input.lowercased()
        let verbs = ["найди ", "введи в поиск ", "установи "]
        guard let verb = verbs.first(where:lower.hasPrefix) else { return nil }
        var name = String(input.dropFirst(verb.count)).trimmingCharacters(in:CharacterSet(charactersIn:" .!?«»"))
        let categories: [(String,AssistantAddon)] = [("мод ",.mods),("текстуры ",.textures),("шейдер ",.shaders),("шейдеры ",.shaders)]
        let kind = categories.first { name.lowercased().hasPrefix($0.0) }
        if let kind { name = String(name.dropFirst(kind.0.count)).trimmingCharacters(in:CharacterSet(charactersIn:" «»")) }
        let orbital = ["orbital laser","орбитал лазер","орбитал лейзер"].contains(name.lowercased())
        if orbital { name = "Orbital Laser" }
        guard kind != nil || orbital || verb != "установи " else { return nil }
        guard (1...72).contains(name.count), name.unicodeScalars.allSatisfy({
            CharacterSet.alphanumerics.contains($0) || CharacterSet(charactersIn:" -_+.'").contains($0)
        }), !name.contains("..") else { return .answer("Назови пакет без ссылок и специальных символов.") }
        guard let tab = kind?.1 ?? (orbital ? .mods : nil) else {
            return .clarify("В какой вкладке искать?",["мод ", "текстуры ", "шейдер "].map { verb + $0 + name })
        }
        let search = AssistantSearch(tab:tab,query:name,install:verb == "установи ")
        return .propose(.init(action:.search(search),summary:"Найти «" + name + "» в разделе «" + tab.rawValue + "»? Установка требует отдельного подтверждения."))
    }
}

enum AssistantControlsPage: String {
    case hud = "HUD и камера", actions = "Действия", inventory = "Инвентарь"
}


enum AssistantChatWindowAction: String, CaseIterable {
    case show, hide, expand
    case leftSmall, left, leftLarge, rightSmall, right, rightLarge

    var displacement: Int? {
        switch self {
        case .leftSmall: -24
        case .left: -48
        case .leftLarge: -72
        case .rightSmall: 24
        case .right: 48
        case .rightLarge: 72
        default: nil
        }
    }

    var phrase: String {
        switch self {
        case .show: "покажи окно чата"
        case .hide: "скрой окно чата"
        case .expand: "разверни окно чата"
        case .leftSmall: "передвинь окно чата чуть влево"
        case .left: "передвинь окно чата влево"
        case .leftLarge: "передвинь окно чата сильнее влево"
        case .rightSmall: "передвинь окно чата чуть вправо"
        case .right: "передвинь окно чата вправо"
        case .rightLarge: "передвинь окно чата сильнее вправо"
        }
    }

    var proposal: LauncherAssistantProposal {
        .init(action:.chatWindow(self),summary:phrase.prefix(1).uppercased() + String(phrase.dropFirst()) + "?")
    }

    static func parse(_ input:String) -> Self? {
        guard input.utf8.count <= 250,
              !input.contains("?"),
              !input.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
              }) else { return nil }
        let text = input.lowercased().split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
            .trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
        if let exact = allCases.first(where:{ $0.phrase == text }) { return exact }
        let object = #"(?:окно (?:общего )?чата|(?:компактный )?общий чат|чат)"#
        if text.range(of:"^(?:покажи|открой) " + object + "$",options:.regularExpression) != nil { return .show }
        if text.range(of:"^(?:закрой|скрой|спрячь) " + object + "$",options:.regularExpression) != nil { return .hide }
        if text.range(of:"^(?:разверни " + object + "(?: на весь экран)?|(?:покажи|открой) " + object + " на весь экран)$",options:.regularExpression) != nil { return .expand }
        let verb = "^(?:передвинь|перемести|сдвинь) " + object + " "
        let directions: [(String,Self,Self,Self)] = [("влево|левее",.leftSmall,.left,.leftLarge),("вправо|правее",.rightSmall,.right,.rightLarge)]
        for (direction,slight,normal,large) in directions {
            if text.range(of:verb + "(?:(?:чуть|немного) (?:\(direction))|(?:\(direction)) (?:чуть|немного))$",options:.regularExpression) != nil { return slight }
            if text.range(of:verb + "(?:сильнее (?:\(direction))|(?:\(direction)) сильнее)$",options:.regularExpression) != nil { return large }
            if text.range(of:verb + "(?:\(direction))$",options:.regularExpression) != nil { return normal }
        }
        return nil
    }
}


struct AssistantPublicProfileTarget: Equatable {
    let actor: UUID
    let owner: UUID
    let nickname: String
    let suggested: Bool

    var proposal: LauncherAssistantProposal {
        let title = suggested ? "Похожий ник · открыть публичный профиль «" : "Открыть публичный профиль «"
        return .init(action:.openChatPlayer(self),summary:title + nickname + "»?")
    }
}

enum AssistantPublicProfileIntent {
    static let wire = "открой профиль игрока profile_slot"
    static let steps: [[String:String]] = [
        ["kind":"open","section":"chat"], ["kind":"openPublicProfile","slot":"profile"]
    ]
    struct Row {
        let id: Int64
        let owner: UUID
        let nickname: String
    }

    static func requestedName(_ text: String) -> String? {
        guard text.utf8.count <= 250,
              !text.contains("?"),
              !text.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
              }) else { return nil }
        let clean = text.trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
        let prefix = #"^(?:открой|покажи) (?:публичный )?профиль (?:игрока )?"#
        guard let range = clean.range(of:prefix,options:[.regularExpression,.caseInsensitive]) else { return nil }
        let name = String(clean[range.upperBound...]).trimmingCharacters(in:.whitespaces)
        guard !["игрока","чата"].contains(name.lowercased()), !name.lowercased().hasPrefix("и "), !name.hasPrefix(",") else { return nil }
        return name
    }

    private static func asciiNickname(_ value: String) -> Bool {
        value.range(of:#"^[A-Za-z0-9_]{3,24}$"#,options:.regularExpression) != nil
    }

    static func resolve(_ name: String, actor: UUID, rows: [Row]) -> AssistantPublicProfileTarget? {
        let current = Dictionary(grouping:rows.filter { $0.id > 0 },by:\.owner)
            .compactMap { $0.value.max { $0.id < $1.id } }
        if name.range(of:#"^[\p{L}0-9][\p{L}0-9_-]{2,23}$"#,options:.regularExpression) != nil {
            let exact = current.filter { $0.nickname.caseInsensitiveCompare(name) == .orderedSame }
            if !exact.isEmpty {
                guard exact.count == 1, let row = exact.first else { return nil }
                return .init(actor:actor,owner:row.owner,nickname:row.nickname,suggested:false)
            }
        }
        let input = name.lowercased()
        let words = input.split(whereSeparator:{ $0.isWhitespace }).map(String.init)
        guard let head = words.first, (1...12).contains(words.count) else { return nil }
        let digits = ["ноль":"0","нуль":"0","один":"1","два":"2","три":"3","четыре":"4","пять":"5","шесть":"6","семь":"7","восемь":"8","девять":"9"]
        let suffix = words.dropFirst().compactMap { digits[$0] }.joined()
        guard suffix.count == words.count-1 else { return nil }
        let primary = head + suffix
        let approximate: Bool
        let key: String
        if asciiNickname(primary) {
            approximate = false
            key = primary
        } else {
            // Transliteration is for suggesting, never for selecting silently.
            let letters: [Character:String] = ["а":"a","б":"b","в":"v","г":"g","д":"d","е":"e","з":"z","и":"i","к":"k","л":"l","м":"m","н":"n","о":"o","п":"p","р":"r","с":"s","т":"t","у":"u","ф":"f"]
            let prefix = head.compactMap { letters[$0] }
            guard !suffix.isEmpty, prefix.count == head.count, head.count >= 4 else { return nil }
            approximate = true
            key = prefix.joined() + suffix
            guard asciiNickname(key) else { return nil }
        }
        let candidates = current.filter { row in
            guard asciiNickname(row.nickname) else { return false }
            let candidate = row.nickname.lowercased()
            if !approximate { return candidate == key }
            guard digitsAtEnd(candidate) == suffix, candidate.count > suffix.count else { return false }
            return withinOneEdit(String(candidate.dropLast(suffix.count)),String(key.dropLast(suffix.count)))
        }
        guard candidates.count == 1, let row = candidates.first else { return nil }
        return .init(actor:actor,owner:row.owner,nickname:row.nickname,suggested:approximate)
    }

    private static func digitsAtEnd(_ text: String) -> String {
        String(text.reversed().prefix(while:{ "0123456789".contains($0) }).reversed())
    }

    private static func withinOneEdit(_ a: String, _ b: String) -> Bool {
        if a.count > b.count { return withinOneEdit(b,a) }
        let x = Array(a), y = Array(b)
        guard y.count-x.count <= 1 else { return false }
        if x.count == y.count { return zip(x,y).filter { $0.0 != $0.1 }.count <= 1 }
        var i = 0, j = 0, skipped = false
        while i < x.count {
            if x[i] == y[j] { i += 1; j += 1 }
            else if skipped { return false }
            else { skipped = true; j += 1 }
        }
        return true
    }
}

enum LauncherAssistantAction: Equatable {
    case telegram, neighborNews
    case openChatPlayer(AssistantPublicProfileTarget)
    case chatWindow(AssistantChatWindowAction)
    case batch([LauncherAssistantAction])
    case home, appearance(AssistantStyle), controlsPage(AssistantControlsPage), skinPicker, skins
    case search(AssistantSearch), installSelected(String)
    case atlas(Int), audioCache(Int)
    case launch, downloadResources, addon(AssistantAddon), hud(Bool), fps(Int), memory
    case benchmark(start: Bool), sensitivity100(AssistantSensitivity)
    case quickProfile(String?)
    case renameChat(String), publicChat(text: String, send: Bool), alex
    case open(LauncherAssistantSection)
    case showGyroscope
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
    case sequence([[AssistantPlanWire.Step]])
    case plan([AssistantPlanWire.Step])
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
    private static func personalRequest(_ text: String) -> LauncherAssistantReply? {
        let lower = text.lowercased()
        let nickPrefixes = ["поменяй мой ник на ", "поменяй ник чата на ", "измени ник в чате на "]
        if let nickPrefix = nickPrefixes.first(where:lower.hasPrefix) {
            let name = String(text.dropFirst(nickPrefix.count)).trimmingCharacters(in:.whitespaces)
            guard (3...24).contains(name.count), safeText(name), !name.lowercased().contains(" и ") else {
                return .answer("Для ника чата нужно от 3 до 24 символов.")
            }
            return propose(.renameChat(name),"Открыть профиль чата и подставить ник «" + name + "»? Сохранение нужно подтвердить в профиле.")
        }
        let send = lower.hasPrefix("отправь ")
        guard send || lower.hasPrefix("напиши ") else { return nil }
        let endings = send ? [" в общий чат"] : [" в общий чат, но не отправляй", " в общий чат но не отправляй", " в общий чат"]
        let trimmed = text.trimmingCharacters(in:CharacterSet(charactersIn:".!"))
        guard let suffix = endings.first(where: { trimmed.lowercased().hasSuffix($0) }) else { return nil }
        let body = String(trimmed.dropFirst(send ? "отправь ".count : "напиши ".count).dropLast(suffix.count))
            .trimmingCharacters(in:.whitespaces)
        guard (1...500).contains(body.count), safeText(body) else { return .answer("Укажи от 1 до 500 символов для общего чата.") }
        let summary = send ? "Отправить всем, включая гостей? Общий чат\n" : "Общий чат · только черновик, без отправки\n"
        return propose(.publicChat(text:body,send:send),summary + body)
    }

    private static func safeText(_ text: String) -> Bool {
        !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl }
    }

    static func localOnly(_ input: String) -> Bool {
        let words = clean(input)
        if words.range(of:#"(^|[^а-я])(?:ник|ника|никнейм|профиль|напиши|отправь|сообщение|чат|лс|пароль|ключ|токен|логин|авторизац[а-я]*|меню|введи|найди|установи мод)(?:[^а-я]|$)"#,options:.regularExpression) != nil { return true }
        return ["лс ", "напиши ", "отправь ", "админ ", "поменяй мой ник ", "поставь сенсу ",
                "открой настройки и поставь сенсу "].contains(where:words.hasPrefix)
    }

    static func safeProposal(_ action: LauncherAssistantAction) -> LauncherAssistantProposal? {
        let summary: String
        switch action {
        case .open(let section):
            switch section {
            case .settings, .controls, .graphics, .resources, .catalog:
                summary = "Открыть раздел «\(section.title)»?"
            default: return nil
            }
        case .gyroEnabled(let enabled):
            summary = enabled ? "Включить гироскоп?" : "Выключить гироскоп?"
        case .deadzone(let value):
            guard value.isFinite, (0...0.08).contains(value) else { return nil }
            let milli = value * 1000
            let rounded = milli.rounded()
            guard abs(milli - rounded) < 1e-8 else { return nil }
            let amount = String(format: "%.3f", locale: Locale(identifier: "ru_RU"), rounded / 1000)
            return .init(action: .deadzone(rounded / 1000), summary: "Установить мёртвую зону \(amount)°?")
        case .renderScale(let value):
            guard [50,65,75,100].contains(value) else { return nil }
            summary = "Установить масштаб рендера \(value)%?"
        default:
            return nil
        }
        // Never display provider-authored confirmation wording or reuse its identity.
        return .init(action: action, summary: summary)
    }

    static func resolve(_ input: String) -> LauncherAssistantReply {
        guard input.utf8.count <= 8_192 else { return .clarify("Запрос слишком длинный.",examples) }
        let original=input.trimmingCharacters(in:.whitespacesAndNewlines)
        if let batch = AssistantBatch.local(original) { return batch }
        return resolveSingle(original)
    }

    static func resolveSingle(_ original:String) -> LauncherAssistantReply {
        if let intent = AssistantChatWindowAction.parse(original) { return .propose(intent.proposal) }
        if let personal = personalRequest(original) { return personal }
        if let prefix = original.range(of:#"^(?:отправь|напиши) в общий чат[ :]+"#,options:[.regularExpression,.caseInsensitive]) {
            let body = String(original[prefix.upperBound...])
            let send = original.lowercased().hasPrefix("отправь")
            guard (1...500).contains(body.count), safeText(body) else { return .clarify("Какой текст подготовить?",[]) }
            return propose(.publicChat(text:body,send:send),(send ? "Отправить всем? Общий чат\n" : "Только черновик · Общий чат\n") + body)
        }
        if let plan = AssistantPlan.parse(original) { return plan }
        return singleCommand(original)
    }

    static func singleCommand(_ original:String) -> LauncherAssistantReply {
        let normalized=clean(original)
        let words=normalized.trimmingCharacters(in:CharacterSet(charactersIn:".?!"))
        // Match complete commands only. Keep the payload's case, punctuation
        // and spacing. A message body must never become a second command.
        let command = words.replacingOccurrences(of:", ",with:" ").replacingOccurrences(of:"кэш",with:"кеш")
        for tab in AssistantAddon.allCases where command == "открой " + tab.rawValue {
            return propose(.addon(tab),"Открыть «" + tab.rawValue + "» в дополнениях?")
        }
        for (prefix, allowed) in [("поставь память атласа на ",[64,128,256]), ("поставь кеш звуков на ",[16,32,64])] where command.hasPrefix(prefix) {
            let atlas = prefix.contains("атласа")
            let options = allowed.map { String($0) + " мб" }
            let value = String(command.dropFirst(prefix.count))
            guard let index = options.firstIndex(of:value) else {
                return .clarify("Укажи размер в МБ.",options.map { prefix + $0 })
            }
            let size = allowed[index]
            return propose(atlas ? .atlas(size) : .audioCache(size),
                (atlas ? "Память атласа" : "Кэш звуков") + " · " + String(size) + " МБ со следующего запуска?")
        }
        switch command {
        case "запусти игру","играть","нажми играть","нажми «играть»","нажми “играть”","нажми \"играть\"": return propose(.launch,"Запустить выбранную версию игры?")
        case "загрузи ресурсы", "скачай ресурсы игры", "скачай ресурс-пак", "скачай ресурсы":
            return propose(.downloadResources,"Начать загрузку ресурсов Java 26.3 из релиза Horizon PE? Установленный пакет может быть заменён.")
        case "открой память", "покажи настройки памяти": return propose(.memory,"Показать настройки памяти?")
        case "включи hud", "покажи кнопки hud": return propose(.hud(true),"Показать наэкранные кнопки HUD?")
        case "выключи hud", "скрой кнопки hud": return propose(.hud(false),"Скрыть наэкранные кнопки HUD?")
        case "поставь 60 fps", "установи 60 фпс": return propose(.fps(60),"Установить лимит 60 FPS?")
        case "включи promotion 120 fps", "включи 120 гц","поставь 120 гц","поставь 120 fps", "установи 120 фпс", "включи promotion", "включи 120 fps", "включи 120 фпс", "включи про моушен": return propose(.fps(120),"Установить лимит 120 FPS, если устройство поддерживает его?")
        default: break
        }
        if ["открой бенчмарк","покажи бенчмарк"].contains(command) {
            return propose(.benchmark(start:false),"Показать бенчмарк без запуска?")
        }
        if ["запусти бенчмарк","сделай прогон производительности","проверь fps через бенчмарк"].contains(command) {
            return propose(.benchmark(start:true),"Запустить бенчмарк Java 26.3 в отдельном временном мире?")
        }
        if ["поменяй скин на алекс","смени скин на алекс","поставь скин алекс"].contains(command) {
            return propose(.alex,"Выбрать игровой скин «Алекс» для следующего запуска?")
        }
        let percent = command.replacingOccurrences(of:"сто процентов",with:"100%")
            .replacingOccurrences(of:"100 процентов",with:"100%").replacingOccurrences(of:"100 %",with:"100%")
        if ["поставь сенсу на 100%",
            "поставь чувствительность на 100%","установи чувствительность на 100%"].contains(percent) {
            return .clarify("Какую чувствительность установить на 100%?",AssistantSensitivity.allCases.map(\.command))
        }
        for kind in AssistantSensitivity.allCases where percent == clean(kind.command) {
            return propose(.sensitivity100(kind),"Установить 100% для «" + kind.rawValue + "»?")
        }
        if ["помощь","справка","что ты умеешь"].contains(words) {
            return .answer("Помогу найти раздел и объясню настройки. Для точных локальных команд действуют твои настройки подтверждения.")
        }
        if ["что такое мертвая зона","зачем нужна мертвая зона","как работает мертвая зона","что такое мертвая зона гироскопа"].contains(words) { return .answer(gyroHelp) }
        if ["как включить гироскоп","где включить гироскоп","где настроить гироскоп"].contains(words) { return .answer(gyroEnableHelp) }
        if ["почему картинка не совсем четкая", "почему картинка нечеткая", "почему картинка размытая"].contains(words) {
            return .answer("Проверь «Настройки → Запуск и экран → Масштаб рендера». При значении ниже 100% игра рисует меньше пикселей. Попробуй 100% и перезапусти игру. Это может снизить FPS.")
        }
        if ["что такое масштаб рендера","как работает масштаб рендера","что такое масштаб отрисовки"].contains(words) { return .answer(renderHelp) }
        if ["открой гироскоп", "покажи гироскоп", "открой настройки гироскопа"].contains(words) {
            return propose(.showGyroscope,"Показать гироскоп без изменения настройки?")
        }
        if ["включи гироскоп","включить гироскоп"].contains(words) { return propose(.gyroEnabled(true),"Включить гироскоп?") }
        if ["выключи гироскоп","выключить гироскоп","отключи гироскоп","отключить гироскоп"].contains(words) { return propose(.gyroEnabled(false),"Выключить гироскоп?") }
        let routes: [(String,LauncherAssistantSection)] = [
            ("настройки", .settings), ("управление", .controls), ("графику", .graphics),
            ("графика", .graphics), ("ресурсы", .resources), ("ресурсы игры", .resources),
            ("профиль",.profile), ("помощника",.assistant), ("новости",.news), ("общий чат",.chat),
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
            return .clarify("Какой раздел открыть?",[])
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
        for prefix in ["рендер ", "выставь рендер на ", "установи масштаб рендера на ", "поставь масштаб рендера на ", "установи масштаб рендера ","поставь масштаб рендера ","поставь рендер на ","установи рендер на "] where normalized.hasPrefix(prefix) {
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
        if !AssistantReferenceLink.requested(original).isEmpty {
            return .answer("Новости и объявления о версиях выходят в Telegram. Ссылки проекта открываются только по твоему нажатию.")
        }
        if ["horizon","хоризон","проект"].contains(where:words.contains) {
            return .answer("Horizon PE — порт Horizon для iPhone на Rust с графикой Metal. 26.3 — версия игры. Новости доступны в разделе «Что нового».")
        }
        return .clarify("О каком разделе или параметре Horizon PE идёт речь?",[])
    }
}

extension LauncherAssistantAction {
    var requestsPublicSend: Bool {
        if case .publicChat(_,true) = self { return true }
        return false
    }

    var readOnly: Bool {
        switch self {
        case .showGyroscope, .benchmark(false), .open(.graphics), .memory, .controlsPage, .skins: true
        default: false
        }
    }

    var requiresAccount: Bool {
        switch self {
        case .batch(let actions): actions.contains(where: \.requiresAccount)
        case .publicChat, .renameChat, .directMessage, .openChatPlayer, .open(.admin), .open(.adminRights): true
        default: false
        }
    }
}

enum AssistantHeaderIntent {
    case explain, telegram, wait
    static let canonical = "нажми telegram"
    static let steps = [["kind":"open","section":"home"],["kind":"control","id":"home.telegram","value":"open"]]
    static let help = "Иконка самолётика открывает канал Horizon PE в Telegram. Действия внутри Telegram помощнику недоступны."
    static var proposal:LauncherAssistantProposal { .init(action:.telegram,summary:help + " Открыть канал?") }
    static func parse(_ input:String) -> Self? {
        let s = input.lowercased().replacingOccurrences(of:"телеграм",with:"telegram")
            .trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
        if s.range(of:#"^что делает (?:иконка|кнопка) telegram[?,.]? объясни и дождись моего [«“"]?да[»”"]?$"#,options:.regularExpression) != nil { return .wait }
        if s.range(of:#"^(?:что делает|для чего|зачем нужна) (?:иконка|кнопка) telegram\??$"#,options:.regularExpression) != nil { return .explain }
        if s.range(of:#"^(?:объясни|расскажи)(?:,? что делает)? (?:иконка |кнопка |иконку |кнопку )?telegram,? и дождись моего [«“"]?да[»”"]?$"#,options:.regularExpression) != nil { return .wait }
        if s.range(of:#"^(?:открой|нажми)(?: на)? (?:иконку |кнопку |канал )?telegram$"#,options:.regularExpression) != nil { return .telegram }
        return nil
    }
}

struct AssistantSpokenApproval {
    let proposal:UUID
    let started:TimeInterval
    enum Decision { case yes, no, right, invalid }
    func check(_ text:String, final:Bool, current:UUID?, now:TimeInterval) -> Decision {
        guard final, proposal == current, (0...20).contains(now-started) else { return .invalid }
        switch text.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .!")) {
        case "да": return .yes
        case "нет": return .no
        case "нет, кнопка правее","нет кнопка правее": return .right
        default: return .invalid
        }
    }
}

struct AssistantWindowReceipt {
    let id = UUID()
    let movement:AssistantChatWindowAction
    let time:TimeInterval
    static func relative(_ text:String) -> String? {
        let s = text.lowercased().replacingOccurrences(of:"ё",with:"е").trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
        return ["еще левее","еще правее","сильнее","еще сильнее","левее","правее"].contains(s) ? s : nil
    }
    func follow(_ phrase:String, now:TimeInterval) -> AssistantChatWindowAction? {
        guard (0...30).contains(now-time), let dx = movement.displacement, let word = Self.relative(phrase) else { return nil }
        if word.contains("сильнее") {
            guard abs(dx) < 72 else { return nil }
            return dx < 0 ? .leftLarge : .rightLarge
        }
        guard word.contains("левее") == (dx < 0) else { return nil }
        return movement
    }
}

enum AssistantHeaderLayout {
    static func adjacent(_ left:CGRect, _ right:CGRect, within viewport:CGRect) -> Bool {
        guard viewport.contains(left), viewport.contains(right),
              left.width >= 40, right.width >= 40, left.height >= 40, right.height >= 40 else { return false }
        return abs(left.midY-right.midY) <= 2 && (0...14).contains(right.minX-left.maxX)
    }
}
