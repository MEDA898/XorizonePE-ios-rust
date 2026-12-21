import Foundation

// Public vocabulary only. The companion Worker embeds this versioned map in
// the system message. The app never serializes live values or its view tree.
enum AssistantCapabilities {
    static let map = """
    home|Главная,назад|open|без несохранённых изменений
    settings|Настройки,параметры|open|лаунчер
    controls|Управление,раскладка|open|лаунчер
    graphics|Графика,изображение|open|показать рендер
    resources|Ресурсы,пакет игры|open|лаунчер
    catalog|Дополнения,каталог|open|лаунчер
    profile|Профиль,скины|open|лаунчер
    quickProfile|Быстрое меню слева сверху|open|Панорама
    assistant|Помощник,ассистент|open|лаунчер
    news|Новости,что нового|open|лаунчер
    chat|Общий чат|open|настроен чат
    chat.window|Переместить,показать,скрыть или развернуть окно общего чата|show/hide/expand/leftSmall/left/leftLarge/rightSmall/right/rightLarge|только текущее окно общего чата
    home.play|Играть,запуск игры|start|только явная команда,проверка ресурсов и подтверждение
    settings.benchmark|Бенчмарк,прогон производительности,тест FPS|show/run|run требует подтверждения и ресурсов
    settings.gyro|Гироскоп,наклон|show/on/off|для изменения нужен датчик
    settings.fps|Лимит FPS,ProMotion|60/120|проверка экрана
    settings.atlas|Бюджет атласа|64/128/256|МБ
    settings.audio|Кэш звуков|16/32/64|МБ
    settings.memory|Память|show|лаунчер
    settings.deadzone|Мёртвая зона гироскопа|angle_slot|0…0,080° с шагом 0,001°,нужен гироскоп
    settings.sensitivity|Чувствительность 100 процентов|swipe/horizontal/vertical|обзор пальцем или ось гироскопа,без оси уточни
    settings.hud|Наэкранные кнопки HUD|on/off|лаунчер
    controls.section|Подраздел управления|hud/actions/inventory|без изменения
    assistant.appearance|Вид,оформление помощника|star/sphere/eyes/pet|звезда,шар,глазастик,питомец
    catalog.tab|Вкладка дополнений|mods/textures/shaders/installed|без установки
    resources.download|Скачать ресурс-пак Java|start|26.3,подтверждение
    profile.skin|Скины,выбор PNG,Алекс|show/png/alex|файл выбирает пользователь,изменение требует подтверждения
    settings.renderScale|Масштаб рендера|percent_slot|50,65,75,100%
    quickProfile.stageName|Игровое имя,ник|name_slot|сохранение в профиле
    chat.stageName|Ник чата|name_slot|проверка в профиле чата
    catalog.search|Поиск mods, textures или shaders|query_slot|затем requestInstall при явной просьбе,подтверждение в каталоге
    chat.draft|Черновик общего чата|message_slot|затем requestSend при явной отправке,подтверждение
    """

    static let entries: [String:[String]] = {
        var result: [String:[String]] = [:]
        for row in map.split(separator:"\n") {
            let fields = row.split(separator:"|").map(String.init)
            result[fields[0]] = fields[2].split(separator:"/").map(String.init)
        }
        return result
    }()

    static func validate(_ steps:[AssistantPlanWire.Step], words:Set<String>) -> LauncherAssistantReply? {
        func has(_ options:String...) -> Bool { options.contains(where:words.contains) }
        func mentions(_ stems:String...) -> Bool { words.contains { word in stems.contains(where:word.hasPrefix) } }
        func offer(_ action:LauncherAssistantAction, _ text:String) -> LauncherAssistantReply {
            .propose(.init(action:action,summary:text))
        }
        guard let first = steps.first, let section = first["section"],
              first == ["kind":"open","section":section], entries[section] == ["open"] else { return nil }
        let open = has("открой","открыть","покажи","перейти","перейди","зайди","хочу","раскрой","разверни","показать","включи","включить")
        let change = has("задай","снизь","подними","активируй","вруби","выбери","выставь","установи","выбрать","измени","смени","поменяй","поставь","сделай","включи","выключи")
        if steps.count == 1 {
            if section == "home", has("назад","главную") { return offer(.home,"Вернуться на главную?") }
            guard open else { return nil }
            if section == "quickProfile", has("меню","профиль") { return offer(.quickProfile(nil),"Раскрыть меню игрока?") }
            let screens:[String:(LauncherAssistantSection,Bool)] = [
                "settings":(.settings,mentions("настро","параметр")), "controls":(.controls,mentions("управлен","расклад")),
                "graphics":(.graphics,mentions("график","изображен")), "resources":(.resources,mentions("ресурс")),
                "catalog":(.catalog,mentions("дополн","каталог")), "profile":(.profile,mentions("профил")),
                "assistant":(.assistant,mentions("помощник","ассистент") && !mentions("глаз","оформлен")),
                "news":(.news,mentions("новост","нового")), "chat":(.chat,has("чат"))]
            guard let (page,matched) = screens[section], matched else { return nil }
            return offer(.open(page),"Открыть «" + page.title + "»?")
        }

        guard steps.count == 2, let last = steps.last, let id = last["id"], let value = last["value"],
              last == ["kind":"control","id":id,"value":value],
              id.hasPrefix(section + "."), entries[id]?.contains(value) == true else { return nil }
        switch id {
        case "home.play":
            guard has("играть") || (has("игру") && has("запусти","запустить")),
                  !mentions("дополн","каталог","бенчмарк","откро") else { return nil }
            return offer(.launch,"Запустить выбранную игру после проверки настроек?")
        case "settings.benchmark":
            guard mentions("бенчмарк","производительност","прогон") else { return nil }
            let run = has("запусти","запустить","проведи","прогони","протестируй","проверь","начни") || (has("сделай") && has("прогон","тест"))
            if value == "run" && run { return offer(.benchmark(start:true),"Запустить бенчмарк Java 26.3 во временном мире?") }
            if value == "show" && open && !run { return offer(.benchmark(start:false),"Открыть бенчмарк без запуска?") }
        case "assistant.appearance":
            guard let style = AssistantStyle(rawValue:value), mentions("помощник","ассистент","оформлен","вид","стиль") else { return nil }
            let candidates:[AssistantStyle:Bool] = [.eyes:mentions("глаз"),.pet:mentions("питом","пушист"),.sphere:mentions("шар","сфер"),.star:mentions("звезд")]
            guard candidates[style] == true, candidates.values.filter({$0}).count == 1, change else { return nil }
            return offer(.appearance(style),"Выбрать оформление «" + style.title + "»?")
        case "resources.download":
            guard mentions("ресурс"),has("скачай","загрузи","скачать","загрузить") else { return nil }
            return offer(.downloadResources,"Скачать пакет ресурсов Java 26.3? Существующий пакет может быть заменён.")
        case "controls.section":
            guard open else { return nil }
            let items:[String:(AssistantControlsPage,Bool)] = ["hud":(.hud,mentions("камер","hud")),"actions":(.actions,mentions("действи","кнопк")),"inventory":(.inventory,mentions("инвентар"))]
            guard let (page,matched) = items[value], matched else { return nil }
            return offer(.controlsPage(page),"Открыть «Управление → " + page.rawValue + "»?")
        case "profile.skin":
            guard mentions("скин") else { return nil }
            if value == "show" && open { return offer(.skins,"Показать скины?") }
            if value == "png", has("png","файлов"), has("выбери","открой","выбрать") { return offer(.skinPicker,"Открыть выбор PNG? Импорт заменит свой скин.") }
            if value == "alex", change, has("алекс","alex") { return offer(.alex,"Выбрать скин Алекс?") }
        case "catalog.tab":
            let tabs:[String:(AssistantAddon,Bool)] = ["mods":(.mods,mentions("мод")),"textures":(.textures,mentions("текстур")),"shaders":(.shaders,mentions("шейдер")),"installed":(.installed,mentions("установлен"))]
            guard let (tab,matched) = tabs[value], matched, open else { return nil }
            return offer(.addon(tab),"Показать «" + tab.rawValue + "»?")
        case "settings.memory" where open && mentions("памят"): return offer(.memory,"Показать настройки памяти?")
        case "settings.gyro" where value == "show" && open && mentions("гироскоп"): return offer(.showGyroscope,"Показать гироскоп?")
        case "settings.gyro","settings.hud":
            let gyro = id == "settings.gyro"
            guard gyro ? mentions("гироскоп") : has("hud"), value != "show",
                  has("включи") != has("выключи"), (value == "on") == has("включи") else { return nil }
            return offer(gyro ? .gyroEnabled(value == "on") : .hud(value == "on"),(value == "on" ? "Включить " : "Выключить ") + (gyro ? "гироскоп?" : "кнопки HUD?"))
        case "settings.sensitivity":
            guard change, has("100","сто"), has("обзор","чувствительность","сенсу","гироскоп") else { return nil }
            let targets:[String:(AssistantSensitivity,Bool)] = [
                "swipe":(.swipe,has("пальцем")), "horizontal":(.horizontal,has("горизонтали") && has("гироскоп","гироскопа")),
                "vertical":(.vertical,has("вертикали") && has("гироскоп","гироскопа"))]
            guard let (target,selected) = targets[value], selected, targets.values.filter({$0.1}).count == 1 else { return nil }
            return offer(.sensitivity100(target),"Установить 100% для «" + target.rawValue + "»?")
        case "settings.fps" where change && value == "120" && has("promotion","моушен") && words.compactMap(Int.init).isEmpty:
            return offer(.fps(120),"Выбрать лимит 120 FPS на совместимом экране?")
        case "settings.fps","settings.atlas","settings.audio":
            guard change, let n = Int(value), words.contains(value), words.compactMap(Int.init).count == 1 else { return nil }
            if id == "settings.fps",has("fps","фпс","гц","кадров") { return offer(.fps(n),"Выбрать лимит " + value + " FPS?") }
            guard has("мб") else { return nil }
            if id == "settings.atlas",mentions("атлас") { return offer(.atlas(n),"Память атласа · " + value + " МБ?") }
            if id == "settings.audio",mentions("звук") { return offer(.audioCache(n),"Кэш звуков · " + value + " МБ?") }
        default: return nil
        }
        return nil
    }
}
