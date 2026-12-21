import Foundation

// Plans are compiled locally into an existing typed route. A suffix is only
// legal in its parent's context. No prefix executes if another step is invalid.
enum AssistantPlan {
    case section(LauncherAssistantSection)
    case quickProfile(name: String?)
    case catalog(tab: AssistantAddon?, query: String?, install: Bool)
    case settings(LauncherAssistantProposal)

    private static let destinations: [String:LauncherAssistantSection] = [
        "управление":.controls, "управления":.controls, "настройки управления":.controls,
        "настройки":.settings, "настройках":.settings, "параметры":.settings,
        "ресурсы":.resources, "ресурсы игры":.resources, "игровые ресурсы":.resources,
        "графика":.graphics, "графику":.graphics, "графики":.graphics,
        "дополнение":.catalog, "дополнения":.catalog, "дополнений":.catalog, "каталог":.catalog, "каталог дополнений":.catalog,
        "профиль":.profile, "мой профиль":.profile, "новости":.news, "что нового":.news,
        "ассистента":.assistant, "помощник":.assistant, "помощника":.assistant, "общий чат":.chat, "чат":.chat
    ]
    private static let tabs: [String:AssistantAddon] = [
        "мод":.mods, "моды":.mods, "модов":.mods, "текстуры":.textures,
        "текстур":.textures, "текстурпак":.textures, "текстур-пак":.textures, "шейдеры":.shaders, "шейдер":.shaders, "шейдеров":.shaders
    ]
    private static let opening = #"^(?:открой|открыть|покажи|раскрой|разверни|перейди|перейти|зайди|зайти|переключись|переключи)(?: мне)? (?:в |на |к )?(?:раздел |вкладку |страницу |окно )?"#
    private static let menu = #"^(?:св[её]рнутое |скрытое |быстрое )?(?:меню(?: профиля)?|профиль игрока|быстрый профиль)(?: слева (?:сверху|вверху)| сверху слева| в левом верхнем углу)?$"#
    private static let choice = LauncherAssistantReply.clarify(
        "Какой раздел открыть?",[])
    private static let searchChoice = LauncherAssistantReply.clarify(
        "Что найти и в какой вкладке? Для установки скажи «установи».",["Найди мод Orbital Laser","Открой текстуры","Открой шейдеры"])

    private var reply: LauncherAssistantReply {
        switch self {
        case .section(let section):
            return .propose(.init(action:.open(section),summary:"Открыть раздел «" + section.title + "»?"))
        case .quickProfile(let name):
            let detail = name.map { " Подставить игровой ник «" + $0 + "»? Для сохранения нажми галочку в профиле." } ?? ""
            return .propose(.init(action:.quickProfile(name),summary:"Раскрыть профиль игрока слева сверху?" + detail))
        case .settings(let proposal): return .propose(proposal)
        case let .catalog(tab,query,install):
            guard let query else {
                if install { return Self.searchChoice }
                if let tab { return .propose(.init(action:.addon(tab),summary:"Открыть «" + tab.rawValue + "»?")) }
                return Self.section(.catalog).reply
            }
            // The category is a slot, never part of a URL. Reuse the same
            // character checks, canonical names and per-source catalog policy.
            let prefix: String
            switch tab {
            case .mods: prefix = "мод "
            case .textures: prefix = "текстуры "
            case .shaders: prefix = "шейдер "
            case .installed: return Self.searchChoice
            case nil: prefix = ""
            }
            let verb = install ? "Установи " : "Найди "
            if let parsed = AssistantSearch.parse(verb + prefix + query) { return parsed }
            return .clarify("В какой вкладке искать для установки?", ["мод ","текстуры ","шейдер "].map { verb + $0 + query })
        }
    }

    // Do not tokenize message bodies, names, secrets or questions as actions.
    static func parse(_ original:String) -> LauncherAssistantReply? {
        guard original.count <= 360, !original.contains("?"),
              !original.unicodeScalars.contains(where:{ $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        var text = original.split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
        text = text.removing(#"^(?:пожалуйста[, ]+|можешь (?:мне )?|давай |хочу |сначала )+"#)
            .removing(#"(?:,? пожалуйста)?[.!]*$"#)
        guard !text.isEmpty else { return nil }
        if text.matches(#"^(?:назад|на главную|вернись на главную|закрой (?:настройки|дополнения|панель)|открой главную)$"#) {
            return .propose(.init(action:.home,summary:"Вернуться на главный экран?"))
        }
        if text.matches(#"^(?:поменяй|измени|смени) (?:мое |моё )?(?:ник|имя) на "#) {
            return .clarify("Изменить игровое имя или ник в чате? Для игры укажи точное имя без пробелов.",[])
        }
        if text.matches(#"^(?:включи|включить) (?:раздел )?управление$"#) {
            return section(.controls).reply
        }
        // Dictation may omit commas between a section and the next verb.
        text = text.replacingOccurrences(
            of:#"^(.*? (?:дополнения|каталог|настройки|управление|моды|текстуры|шейдеры|профиль|меню|сверху|слева)) (?=введи |найди |поменяй |смени |поставь |включи |установи )"#,
            with:"$1, ",options:[.regularExpression,.caseInsensitive])
        let parts = text.replacingOccurrences(
            of:#"(?:,? (?:и (?:затем |потом )?|затем |потом |после этого )|, *)(?=откр|перей|зай|введ|напечат|най|поищ|установ|постав|включ|выключ|смени|измен|поменя|запуст|скача|покаж|выбер|удал|отправ|не )"#,
            with:"\n",options:[.regularExpression,.caseInsensitive])
            .components(separatedBy:"\n")
        guard var first = parts.first else { return nil }
        let navigation = first.matches(opening)
        if navigation { first = first.removing(opening) }
        let target = first.lowercased()
        if navigation && ["скины","скин","выбор скинов","выбор скина"].contains(target) {
            if parts.count == 1 { return .propose(.init(action:.skins,summary:"Показать выбор скина?")) }
            if parts.count == 2, parts[1].matches(#"^(?:выбери|открой|покажи) (?:из файлов png|png из файлов)$"#) {
                return .propose(.init(action:.skinPicker,summary:"Открыть выбор PNG в «Файлах»? Файл выбираешь ты. Импорт заменит свой скин."))
            }
            return .clarify("Показать скины или открыть выбор PNG в «Файлах»?",[])
        }
        if navigation && first.matches(#"^(?:помощника|ассистента) с глазами$"#) {
            return .clarify("Только открыть помощника или выбрать оформление «Глазастик»?",[])
        }
        if navigation && destinations[target] == .assistant && parts.count == 2 {
            return appearance(parts[1])
        }
        if !navigation, parts.count == 1, first.matches(#"^(?:смени|выбери|поменяй|измени|поставь) (?:вид|оформление|глазастик)"#) {
            return appearance(first)
        }
        if navigation, destinations[target] == .controls || parts.count == 1 {
            let chapter = parts.count == 2 ? parts[1].removing(opening).lowercased() : target
            let pages:[String:AssistantControlsPage] = ["инвентарь":.inventory,"инвентаря":.inventory,"действия":.actions,"кнопки":.actions,"камеру":.hud,"hud и камера":.hud]
            if parts.count <= 2, let page = pages[chapter] {
                return .propose(.init(action:.controlsPage(page),summary:"Показать «Управление → " + page.rawValue + "»?"))
            }
        }
        if navigation && first.matches(menu) {
            if parts.count == 1 { return quickProfile(name:nil).reply }
            return nickname(parts)
        }
        if navigation && target == "профиль", parts.count > 1 { return nickname(parts) }
        if navigation, let destination = destinations[target], destination != .catalog {
            guard parts.count > 1 else { return section(destination).reply }
            guard destination == .settings || destination == .controls else { return choice }
            let tail = Array(parts.dropFirst())
            if destination == .settings, tail.count == 2,
               tail[0].matches(#"^(?:найди|открой|покажи) бенчмарк$"#),
               tail[1].matches(#"^запусти(?: его)?$"#) {
                return LauncherAssistantCore.singleCommand("запусти бенчмарк")
            }
            guard tail.count == 1 else { return choice }
            let result = LauncherAssistantCore.singleCommand(tail[0])
            guard case .propose(let proposal) = result else { return result }
            switch proposal.action {
            case .showGyroscope, .gyroEnabled, .deadzone, .sensitivity100, .hud: break
            case .benchmark, .renderScale, .fps, .memory, .atlas, .audioCache, .open(.graphics), .open(.controls):
                guard destination == .settings else { return choice }
            default: return choice
            }
            return settings(proposal).reply
        }
        if navigation && first.matches(#"^(?:гироскоп|настройки гироскопа|бенчмарк|память)$"#) {
            guard parts.count == 1 else { return choice }
            return LauncherAssistantCore.singleCommand("открой " + first)
        }
        if !navigation, parts.count == 1, first.matches(#"^(?:поменяй|измени|смени) (?:мой )?(?:ник (?:игрока|в игре)|игровой ник|игровое имя) на "#) {
            return nickname(["профиль",first])
        }
        if !navigation, parts.count == 1, first.matches(#"^(?:поменяй|измени|смени) ник на "#) {
            return .clarify("Какой ник поменять — игровой или в чате?",[])
        }
        var rest = parts[...]
        var tab: AssistantAddon?
        if navigation {
            guard destinations[target] == .catalog || tabs[target] != nil else { return parts.count > 1 ? choice : nil }
            tab = tabs[target]
            rest = rest.dropFirst()
            if tab == nil, let category = rest.first,
               let selected = tabs[category.removing(opening).removing(#"^выбери (?:вкладку )?"#).lowercased()] {
                tab = selected
                rest = rest.dropFirst()
            }
            if rest.isEmpty { return catalog(tab:tab,query:nil,install:false).reply }
        } else if !first.matches(#"^(?:найди|поищи|введи|напечатай|установи|скачай|загрузи) "#) { return nil }
        guard let search = rest.first, rest.count <= 2 else { return searchChoice }
        let install = search.matches(#"^(?:установи|скачай|загрузи) "#)
        if install && !navigation && !search.matches(#"^(?:установи|скачай|загрузи) (?:мод |текстуры |текстур-?пак |шейдеры? |орбитал |orbital )"#) { return nil }
        if rest.count == 2 {
            guard !install, let terminal = rest.last,
                  terminal.matches(#"^(?:установи|поставь|скачай|загрузи)(?: (?:его|их|мод|текстуры|текстур-?пак|шейдеры?))?$"#)
            else { return searchChoice }
            if let kind = terminal.lowercased().split(separator:" ").dropFirst().first,
               let selected = tabs[String(kind)] {
                guard tab == nil || tab == selected else { return searchChoice }
                tab = selected
            }
        }
        let verb = #"^(?:найди|поищи|установи|скачай|загрузи|введи|напечатай) (?:в (?:строку )?поиск(?:а)? )?"#
        guard search.matches(verb) else { return searchChoice }
        var query = search.removing(verb).removing(#" в (?:дополнениях|каталоге)$"#)
        if search.matches(#"^(?:введи|напечатай) "#) {
            query = query.removing(#" в (?:строку )?поиск(?:а)?$"#)
        }
        if let kind = query.split(separator:" ").first.map(String.init), let selected = tabs[kind.lowercased()] {
            guard tab == nil || tab == selected else { return searchChoice }
            tab = selected
            query = String(query.dropFirst(kind.count)).trimmingCharacters(in:.whitespaces)
        }
        guard !query.isEmpty, query.count <= 72,
              !query.matches(#"(^| )(?:и|не|затем|потом|пароль|токен|ник|авторизация|введи|установи|отправь|открой|удали)( |$)"#)
        else { return searchChoice }
        let wantsInstall = install || rest.count == 2
        if wantsInstall && query.matches(#"^[«„“"]?(?:самый )?(?:перв(?:ый|ую|ое|ые)|люб(?:ой|ую|ое|ые)|этот|эту|это)(?:[ .!?»“”"]|$)"#) {
            return .clarify("Назови точный пакет для установки. По порядку выдачи выбирать не буду.",[])
        }
        return catalog(tab:tab,query:query,install:wantsInstall).reply
    }

    private static func appearance(_ phrase:String) -> LauncherAssistantReply {
        let name = phrase.lowercased().removing(#"^(?:смени|выбери|поменяй|измени|поставь) (?:(?:вид|оформление)(?: помощника)? (?:на )?)?"#)
        let options: [String:AssistantStyle] = ["глазастика":.eyes,"глазастик":.eyes,"глаза":.eyes,"шар":.sphere,"звезду":.star,"питомца":.pet,"пушистика":.pet]
        guard let style = options[name] else { return .clarify("Какое оформление помощника выбрать?",[]) }
        return .propose(.init(action:.appearance(style),summary:"Выбрать оформление «" + style.title + "»?"))
    }

    private static func nickname(_ parts:[String]) -> LauncherAssistantReply {
        let prefix = #"^(?:смени|поменяй|измени|поставь) (?:мой )?(?:(?:игровой )?ник(?: игрока| в игре)?|игровое имя) (?:на )?"#
        guard parts.count == 2, parts[1].matches(prefix) else { return choice }
        let name = parts[1].removing(prefix)
        guard name.matches(#"^[A-Za-z0-9_]{3,24}$"#), name.canBeConverted(to:.ascii) else {
            return .clarify("Назови игровой ник из 3–24 латинских букв, цифр и знаков подчёркивания.",[])
        }
        return quickProfile(name:name).reply
    }
}

private extension String {
    func matches(_ expression:String) -> Bool {
        range(of:expression,options:[.regularExpression,.caseInsensitive]) != nil
    }
    func removing(_ expression:String) -> String {
        replacingOccurrences(of:expression,with:"",options:[.regularExpression,.caseInsensitive])
    }
}
