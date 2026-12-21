import Foundation

enum AssistantReferenceLink: String {
    case telegram = "Telegram Horizon PE", site = "Сайт Horizon PE"
    var url: URL {
        switch self {
        case .telegram: URL(string:"https://t.me/HorizonePE")!
        case .site: URL(string:"https://lighthearted-cajeta-b55eac.netlify.app/")!
        }
    }

    static func requested(_ input:String) -> [Self] {
        let text = input.lowercased()
        var links: [Self] = []
        if text.contains("телеграм") || text.contains("telegram") || text.split(separator:" ").contains("тг") { links.append(.telegram) }
        if text.contains("сайт") { links.append(.site) }
        return links
    }
}

// Only phrase is serializable by the transport. Slot values live for one
// turn and are reconstructed from the matching, still-pending user message.
struct AssistantPlanWire {
    let phrase: String
    private let expected:LauncherAssistantAction?
    private let name: String?
    private let body: String?
    private let query: String?
    private let render: Int?
    private let angle: Double?
    private let question: Bool

    static let vocabulary = Set("""
    окно скрой передвинь чуть сильнее влево вправо
    обзор пальцем по горизонтали вертикали сенсу сто 100 мертвую зону
    promotion моушен кадров активируй вруби задай подними снизь до рендеринга
    гц играть нажми шейдер текстур текстуру чата чате
    horizon pe хоризон хоризонт проект проекта проекте порт игра игры игру игре лаунчер лаунчера лаунчере для iphone айфон айфона на rust metal java
    расскажи что как зачем почему когда где кто можно ли мне пожалуйста объясни подскажи про это этот такой такое чем отличается от работает работаете
    есть найти узнать новости новости обновления скачать посмотреть ссылка ссылку официальный официальная сайта сайт сайте телеграм телеграме telegram тг канал канале
    вопрос о об какие возможности умеет поддерживает версии версия сейчас ресурсы ресурсов графика графику настройки настройках настроек управление управления
    экран камера сенса чувствительность инвентарь действия меню слева сверху профиль игрока игровой игровое имя ник поменять поменяй изменить измени хочу сделай
    как бы нужно можно открой открыть покажи зайди перейти перейди туда вкладку раздел меня в и из через а потом затем сначала для давай к
    каталог каталоге дополнения дополнениях дополнение мод моды поиск поиске поищи найди добавь установи установить поставь загрузить скачай мне его введи
    рендер рендера масштаб поставь установи выставь сделай процентов процент гироскоп гироскопа мертвая зона картинка четкая картинку качество fps кадры
    чат общий сообщение напиши подготовь черновик отправь отправить не без только отправки включи включить выключи память бенчмарк шейдеры текстуры
    прогон производительности тест проверь запусти запустить проведи начни прогони протестируй тестирование фпс запусти проверить
    ресурс-пак ресурс пак пакет загрузи скачивание игры параметры раскладка изображение настройки кэш кеш звуков память атласа атлас мб 16 32 64 128 256 120 60
    ассистент ассистента помощник помощника помощнике смени выбери выбрать оформление вид стиль с глазами глазастик глазастика глаза звезда звезду шар сферу питомца пушистика
    модов мод установленные показать действия кнопки раскрой разверни свернутое левом верхнем углу из файлов файл png выбор скин скина скинов скины алекс alex
    на главную назад вернись дай ссылку официальный официальный страницу информацию дай вашего ваш ваш ваш скачивать приложение какие проекта пожалуйста
    hud и камера управление камеру нажатия раскладку раздел инвентаря вкладка скрытое бы быстрое поменять измени свое мое мой в игре
    """.split(whereSeparator:{ $0.isWhitespace }).map(String.init))

    init?(_ raw:String) {
        guard raw.utf8.count <= 1600, !raw.unicodeScalars.contains(where:{
            CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
        }) else { return nil }
        var text = AssistantChatWindowAction.parse(raw)?.phrase ?? raw.trimmingCharacters(in:.whitespaces)
        let lower = text.lowercased()
        guard !["токен","пароль","ключ ","логин","авторизац","почт","bearer","http","@","лс ","личн","секрет","код входа"].contains(where:lower.contains),
              !lower.contains("_slot"), !lower.contains("|"), !AssistantAdminIntent.isSensitive(raw) else { return nil }
        question = text.contains("?") || lower.range(of:#"^(?:как|зачем|можно ли|почему|что|кто|расскажи|где|объясни|подскажи|чем|какие) "#,options:.regularExpression) != nil
        var localName:String?, localBody:String?, localQuery:String?, percent:Int?, deadzone:Double?
        // Never scan a chat body for nested commands. Strip it first.
        if lower.hasPrefix("отправь ") || lower.hasPrefix("напиши "),
           case .propose(let item) = LauncherAssistantCore.resolve(text),
           case .publicChat(let message,let send) = item.action {
            localBody = message
            text = (send ? "отправь" : "напиши") + " в общий чат message_slot"
        } else if let prefix = text.range(of:#"^(?:пожалуйста,? )?(?:отправь|напиши|подготовь) (?:сообщение |черновик )?в общий чат[ :]+"#,options:[.regularExpression,.caseInsensitive]) {
            let value = String(text[prefix.upperBound...])
            guard !question, (1...500).contains(value.count) else { return nil }
            localBody = value
            text = String(text[prefix]) + " message_slot"
        } else if lower.contains("сообщени") || lower.contains("напиши") || lower.contains("отправ") || lower.contains("чат ") {
            return nil
        } else if lower.range(of:#"(^| )(?:ник|имя)(?: |$)"#,options:.regularExpression) != nil {
            guard !question, let suffix = text.range(of:#"(?<= на )[A-Za-z0-9_]{3,24}[.!]?$"#,options:.regularExpression),
                  !lower.contains("чат") || lower.contains("ник чата") || lower.contains("ник в чате") else { return nil }
            localName = String(text[suffix]).trimmingCharacters(in:CharacterSet(charactersIn:".!"))
            text.replaceSubrange(suffix,with:"name_slot")
        } else if !question, case .propose(let item)? = AssistantPlan.parse(text),
                  case .search(let search) = item.action, search.install {
            // The model sees the intent and category, never the named package.
            let category: String
            switch search.tab {
            case .mods: category = "мод"
            case .textures: category = "текстуры"
            case .shaders: category = "шейдер"
            case .installed: return nil
            }
            localQuery = search.query
            text = "установи " + category + " query_slot"
        } else if let slot = text.range(of:#"(?:orbital laser|орбитал л[ае]й?зер)"#,options:[.regularExpression,.caseInsensitive]) {
            localQuery = "Orbital Laser"
            text.replaceSubrange(slot,with:"query_slot")
        } else if case .propose(let item) = LauncherAssistantCore.resolveSingle(text),
                  case .search(let search) = item.action,
                  let range = text.range(of:search.query,options:[.caseInsensitive,.backwards]) {
            localQuery = search.query
            text.replaceSubrange(range,with:"query_slot")
        } else if case .propose(let item) = LauncherAssistantCore.resolveSingle(text),
                  case .deadzone(let n) = item.action, let end = text.range(of:#"(?<= )[0-9.,]+°?$"#,options:.regularExpression) {
            deadzone = n
            text.replaceSubrange(end,with:"angle_slot")
        } else if lower.contains("рендер"), let slot = text.range(of:#"(?<= )(?:50|65|75|100)(?= ?%| процент|$)"#,options:.regularExpression) {
            percent = Int(text[slot])
            text.replaceSubrange(slot,with:"percent_slot")
        }
        // If a fully understood clause includes a write, a model may not
        // replace it with a page visit and then proceed to launch.
        if case .propose(let item) = LauncherAssistantCore.resolveSingle(raw) {
            expected = item.action
        } else { expected = nil }
        name = localName
        body = localBody
        query = localQuery
        render = percent
        angle = deadzone
        let tokens = text.lowercased().replacingOccurrences(of:"ё",with:"е")
            .split(whereSeparator:{ $0.isWhitespace || ".,!?%:«»“”\"".contains($0) }).map(String.init)
        let allowed = Self.vocabulary.union(["angle_slot","name_slot","message_slot","query_slot","percent_slot"])
        let safe = tokens.filter(allowed.contains)
        // Unknown words in an action could change its meaning (negation,
        // recipient, units). Only explanatory questions may be projected.
        guard !safe.isEmpty, safe.count <= 30, safe.count == tokens.count || question,
              safe.contains(where:{ ["обзор","сенсу","чувствительн","promotion","моушен","кадров","проект","порт","лаунчер","horizon","хоризон","телеграм","telegram","тг","сайт","управлен","настро","ресурс","график","гироскоп","рендер","картин","дополн","каталог","инвентар","бенчмарк","память","профил","fps","камер","прогон","производител","помощник","ассистент","скин","моды","текстур","шейдер","чат","меню","назад","главную","играть","игру","гц","новост","действия","кнопк","звук","атлас","hud"].contains(where:$0.hasPrefix) || $0.hasSuffix("_slot") })
        else { return nil }
        phrase = safe.joined(separator:" ")
        guard phrase.utf8.count <= 360 else { return nil }
    }

    static func safeReply(_ text:String) -> Bool {
        !text.isEmpty && text.count <= 440 &&
        !text.unicodeScalars.contains(where:{ $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) }) &&
        text.range(of:#"(?i)(://|www\.|@|[\p{L}0-9-]+\.[a-zа-я]{2,}|(?:выполнил|установил|открыл|отправил|переименовал|изменил|включил|выключил)\b)"#,options:.regularExpression) == nil
    }

    static func decode(_ data:Data) -> LauncherAssistantReply? {
        guard data.count <= 4096, let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              obj.count == 2, let kind = obj["kind"] as? String else { return nil }
        if kind == "sequence", let groups = obj["plans"] as? [[Step]], !groups.isEmpty,
           groups.allSatisfy({ (1...3).contains($0.count) }) { return .sequence(groups) }
        if kind == "plan", let steps = obj["steps"] as? [Step], (1...3).contains(steps.count) {
            return .plan(steps)
        }
        guard let text = obj["text"] as? String, safeReply(text) else { return nil }
        if kind == "answer" { return .answer(text) }
        if kind == "clarify" { return .clarify(text,[]) }
        return nil
    }

    typealias Step = [String:String]

    // Bound each wire message independently. No step runs until all chunks
    // have been checked against their own request slots and approved together.
    static func chunks(_ text:String) -> [[String]]? {
        var output:[[String]] = []
        var group:[String] = []
        for part in AssistantBatch.parts(text) {
            guard let wire = Self(part), !wire.question else { return nil }
            if group.count == 5 || (group + [wire.phrase]).joined(separator:"|").utf8.count > 360 {
                output.append(group)
                group = []
            }
            group.append(wire.phrase)
        }
        if !group.isEmpty { output.append(group) }
        return output
    }

    static func validateBatch(_ plans:[[Step]],for input:String) -> LauncherAssistantReply? {
        let parts = AssistantBatch.parts(input)
        guard parts.count > 1, parts.count == plans.count else { return nil }
        var checked:[LauncherAssistantProposal] = []
        for (part,plan) in zip(parts,plans) {
            guard case .propose(let item) = Self(part)?.validate(plan) else { return nil }
            checked.append(item)
        }
        return AssistantBatch.offer(checked)
    }
    func validate(_ steps:[Step]) -> LauncherAssistantReply? {
        guard let checked = compile(steps) else { return nil }
        if let expected {
            guard case .propose(let result) = checked, result.action == expected else { return nil }
        }
        return checked
    }

    private func compile(_ steps:[Step]) -> LauncherAssistantReply? {
        let tokens = Set(phrase.split(separator:" ").map(String.init))
        guard !question, !tokens.contains("не"), !tokens.contains("без"), (1...3).contains(steps.count) else { return nil }
        func has(_ words:String...) -> Bool { words.contains(where:tokens.contains) }
        if let intent = AssistantChatWindowAction.parse(phrase) {
            guard steps == [["kind":"open","section":"chat"],
                            ["kind":"control","id":"chat.window","value":intent.rawValue]] else { return nil }
            return .propose(intent.proposal)
        }
        let catalog = ["kind":"open","section":"catalog"]
        let settings = ["kind":"open","section":"settings"]
        let profile = ["kind":"open","section":"quickProfile"]
        let chat = ["kind":"open","section":"chat"]
        if let query {
            let tab = has("текстуры","текстур","текстуру") ? "textures" : (has("шейдер","шейдеры") ? "shaders" : "mods")
            let prefix = tab == "textures" ? "текстуры " : (tab == "shaders" ? "шейдер " : "мод ")
            let search = [catalog,["kind":"search","tab":tab,"slot":"query"]]
            let install = has("установи","установить","поставь")
            guard steps == (install ? search + [["kind":"requestInstall"]] : search),
                  install || has("найди","поищи","введи","найти") else { return nil }
            return AssistantSearch.parse((install ? "Установи " : "Найди ") + prefix + query)
        }
        if let name {
            if has("чата","чате","мой"), has("поменяй","измени","смени"), steps == [chat,["kind":"stageName","slot":"name"]] {
                return .propose(.init(action:.renameChat(name),summary:"Подставить ник чата «" + name + "»? Подтверди сохранение в чате."))
            }
            guard has("игровой","игровое","игрока","профиль","меню","игре"),
                  steps == [profile,["kind":"stageName","slot":"name"]],
                  has("смени","измени","поменяй","изменить","поменять") else { return nil }
            return .propose(.init(action:.quickProfile(name),summary:"Подставить игровой ник «" + name + "»? Сохранение по галочке в профиле."))
        }
        if let body {
            let draft = [chat,["kind":"draft","slot":"message"]]
            let send = has("отправь")
            guard steps == (send ? draft + [["kind":"requestSend"]] : draft) else { return nil }
            return .propose(.init(action:.publicChat(text:body,send:send),
                                  summary:(send ? "Отправить всем? Общий чат\n" : "Только черновик · Общий чат\n") + body))
        }
        if let angle {
            guard steps == [settings,["kind":"deadzone","slot":"angle"]],
                  let safe = LauncherAssistantCore.safeProposal(.deadzone(angle)) else { return nil }
            return .propose(safe)
        }
        if let render {
            guard has("поставь","установи","выставь","сделай","снизь","подними","задай") || phrase == "рендер percent_slot", steps == [settings,["kind":"renderScale","slot":"percent"]],
                  let safe = LauncherAssistantCore.safeProposal(.renderScale(render)) else { return nil }
            return .propose(safe)
        }
        return AssistantCapabilities.validate(steps,words:tokens)
    }
}
