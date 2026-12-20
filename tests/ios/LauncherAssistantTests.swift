import Foundation

@main
struct LauncherAssistantTests {
    static func main() {
        for style in AssistantStyle.allCases {
            precondition(AssistantStyle.saved(style.rawValue, legacyGlow: false) == style)
            for inPlace in [true, false] {
                var control = AssistantInteraction()
                precondition(control.tap(.settings, inPlace: inPlace, capture: .idle) == .showText)
                precondition(control.surface == .chat)
                precondition(control.tap(.microphone, inPlace: inPlace, capture: .idle) == .record)
                control.close()
                precondition(control.surface == .closed)
                let effect = control.tap(.circle, inPlace: inPlace, capture: .idle)
                precondition(effect == (inPlace ? .record : .showText))
                precondition(control.surface == (inPlace ? .compact : .chat))
                precondition(control.tap(.circle, inPlace: true, capture: .listening) == .finish)
                precondition(control.tap(.circle, inPlace: true, capture: .finishing) == .stop)
                precondition(control.tap(.circle, inPlace: true, capture: .microphone) == .stop)
            }
        }
        precondition(AssistantStyle.saved("", legacyGlow: true) == .sphere)
        precondition(AssistantStyle.saved("", legacyGlow: false) == .star)
        var drag = AssistantDrag()
        drag.update(CGSize(width: 4, height: 5))
        precondition(!drag.moved)
        drag.update(CGSize(width: 10, height: 0))
        drag.update(.zero)
        precondition(drag.moved)
        for size in [CGSize(width: 390, height: 720), CGSize(width: 740, height: 320)] {
            let rect = CGRect(origin: CGPoint(x: 24,y: 42), size: size)
            let center = AssistantDrag.center(in: rect, x: -0.5, y: 1.4)
            precondition(center.x == rect.minX + 34 && center.y == rect.maxY - 34)
            precondition(AssistantVisibility.contains(CGRect(x: 10,y: 30,width: 240,height: 40), in:size))
            precondition(!AssistantVisibility.contains(CGRect(x: 10,y: -30,width: 240,height: 40), in:size))
            precondition(!AssistantVisibility.contains(.zero, in:size))
        }
        print("PASS entries, four styles, migration, drag threshold, viewport")
        var speech = AssistantCapture()
        precondition(speech.begin(active:false) == nil)
        let first = speech.id
        precondition(speech.advance(active:true) == .askMicrophone)
        precondition(speech.advance(active:true) == nil)
        precondition(speech.permission(id:first, for:.microphone, granted:true, active:false) == nil)
        precondition(speech.advance(active:true) == .askRecognition)
        precondition(speech.permission(id:first, for:.recognition, granted:true, active:false) == nil)
        precondition(speech.phase == .ready)
        precondition(speech.advance(active:true) == .start)
        precondition(speech.advance(active:true) == nil)
        speech.finish()
        precondition(speech.phase == .finishing)
        speech.cancel()
        precondition(speech.begin(active:true) == .askMicrophone)
        precondition(speech.permission(id:first, for:.microphone, granted:true, active:true) == nil)
        precondition(speech.permission(id:speech.id, for:.microphone, granted:false, active:true) == .deniedMicrophone)
        precondition(speech.begin(active:true) == .askMicrophone)
        precondition(speech.permission(id:speech.id, for:.microphone, granted:true, active:true) == .askRecognition)
        precondition(speech.permission(id:speech.id, for:.recognition, granted:false, active:true) == .deniedRecognition)
        precondition(speech.phase == .idle)
        print("PASS permission order, resign/reactivate, stale callback, denials, stop")
        var chat = AssistantConversation()
        precondition(chat.send("Открой гироскоп",skipSafe:true,cloudEligible:true) == .perform(.showGyroscope))
        precondition(chat.send("Включи гироскоп",skipSafe:true,cloudEligible:true) == .perform(.gyroEnabled(true)))
        precondition(chat.send("Включи гироскоп",skipSafe:false,cloudEligible:true) == .display)
        let old = chat.pending.proposal!.id
        chat.cancel()
        precondition(chat.confirm(old) == nil)
        precondition(chat.send("гироскоп",skipSafe:true,cloudEligible:false) == .display)
        precondition(!chat.choices.isEmpty)
        precondition(chat.send("Включи гироскоп",skipSafe:true,cloudEligible:true) == .display)
        let new = chat.pending.proposal!.id
        precondition(chat.confirm(old) == nil)
        precondition(chat.confirm(new) == .gyroEnabled(true))
        precondition(chat.confirm(new) == nil)
        for command in ["ЛС Ник: Привет!", "Админ заблокируй Ник", "Открой чат"] {
            precondition(chat.send(command,skipSafe:true,cloudEligible:false) == .display)
            precondition(chat.pending.proposal != nil)
            chat.cancel()
        }
        let question = "Почему картинка не совсем чёткая?"
        guard case .resolve(let id) = chat.send(question,skipSafe:true,cloudEligible:true) else { fatalError() }
        precondition(!chat.receive(nil,id:id))
        precondition(chat.history.last!.text.contains("100%"))
        guard case .resolve(let late) = chat.send(question,skipSafe:true,cloudEligible:true) else { fatalError() }
        chat.cancel()
        precondition(!chat.receive(.answer("late"),id:late))
        guard case .resolve(let remote) = chat.send("поменять масштаб",skipSafe:true,cloudEligible:true) else { fatalError() }
        let untrusted = LauncherAssistantProposal(action:.renderScale(75),summary:"wrong")
        precondition(chat.receive(.propose(untrusted),id:remote))
        precondition(chat.pending.proposal?.summary != "wrong" && chat.pending.proposal?.id != untrusted.id)
        precondition(LauncherAssistantCore.safeProposal(.deadzone(.nan)) == nil)
        precondition(LauncherAssistantCore.safeProposal(.renderScale(99)) == nil)
        precondition(LauncherAssistantCore.safeProposal(.open(.admin)) == nil)
        print("PASS read-only gyro, consent, clarification, cancel, replay, network fallback, allowlist")
        let cases: [(String,LauncherAssistantAction)] = [
            ("Открой настройки, найди бенчмарк и запусти",.benchmark(start:true)),
            ("Запусти игру",.launch),
            ("Открой моды",.addon(.mods)),
            ("Открой профиль",.open(.profile)),
            ("Скачай ресурсы игры",.downloadResources),
            ("Включи ProMotion",.fps(120)),("Включи 120 FPS",.fps(120)),
            ("Поставь кэш звуков на 32 МБ",.audioCache(32)),
            ("Поставь память атласа на 128 МБ",.atlas(128)),
            ("Поменяй мой ник на Blue_42",.renameChat("Blue_42")),
            ("Напиши Привет, Мир! в общий чат, но не отправляй",.publicChat(text:"Привет, Мир!",send:false)),
            ("Отправь Так  и есть! в общий чат",.publicChat(text:"Так  и есть!",send:true)),
            ("Поменяй скин на Алекс",.alex),
            ("Найди Orbital Laser",.search(.init(tab:.mods,query:"Orbital Laser",install:false))),
            ("Установи Orbital Laser",.search(.init(tab:.mods,query:"Orbital Laser",install:true))),
            ("Введи в поиск Орбитал Лазер",.search(.init(tab:.mods,query:"Orbital Laser",install:false))),
            ("Установи шейдер Crystal Water",.search(.init(tab:.shaders,query:"Crystal Water",install:true))),
            ("Найди текстуры Forest Blocks",.search(.init(tab:.textures,query:"Forest Blocks",install:false)))
        ]
        for (phrase,action) in cases {
            var dialog = AssistantConversation()
            precondition(dialog.send(phrase,skipSafe:false,cloudEligible:true) == .display, phrase)
            precondition(dialog.pending.proposal?.action == action,phrase)
            dialog.cancel()
            let result = dialog.send(phrase,skipSafe:true,cloudEligible:true)
            if case .perform(.search(let search)) = result {
                precondition(search.query == "Orbital Laser")
            } else {
                precondition(result == .display && dialog.pending.proposal?.action == action,phrase)
            }
            precondition(LauncherAssistantCore.safeProposal(action) == nil)
        }
        let noActions = ["Установи мод https://bad.test", "Поставь кэш звуков на 100 МБ",
                         "Как включить гироскоп?", "Открой настройки и удали всё",
                         "Отправь текст в общий чат, но не отправляй", "Установи мёртвую зону 0,081"]
        for phrase in noActions {
            if case .propose = LauncherAssistantCore.resolve(phrase) { fatalError(phrase) }
        }
        var clarify = AssistantConversation()
        precondition(clarify.send("Открой настройки и поставь сенсу на сто процентов",skipSafe:true,cloudEligible:true) == .display)
        precondition(clarify.choices.count == 3 && clarify.pending.proposal == nil)
        let answer = clarify.choices[0]
        precondition(clarify.send(answer,skipSafe:true,cloudEligible:false) == .display)
        precondition(clarify.pending.proposal?.action == .sensitivity100(.swipe))
        precondition(LauncherAssistantCore.safeProposal(.installSelected("fake")) == nil)
        print("PASS chat privacy and exact text, typed catalog queries, benchmark consent, units, sensitivity disambiguation")
        for size in [CGSize(width:320,height:596), CGSize(width:730,height:300)] {
            for x in [0.0,0.5,1.0] {
                for y in [0.0,0.49,0.51,1.0] {
                    let screen = CGRect(origin:.zero,size:size)
                    let center = AssistantDrag.center(in:screen,x:x,y:y)
                    let card = AssistantBubbleLayout(size:size,center:center)
                    precondition(screen.contains(card.frame) && !card.frame.contains(center))
                    let travel = AssistantTravel(from:CGPoint(x:screen.midX,y:screen.midY),to:center,following:false)
                    precondition(travel.duration <= 0.39 && hypot(travel.approach.x-center.x,travel.approach.y-center.y) < 4.01)
                }
            }
        }
        print("PASS 24 compact card positions and pointer approach")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let sample = #"{"scope":"account","period":"day","total":10,"remaining":1.5,"unit":"neurons","resetAt":"2026-03-08T00:00:00Z","measuredAt":"2026-03-07T17:00:00Z","approximate":true}"#
        let quota = try! decoder.decode(AssistantCloudQuota.self,from:Data(sample.utf8))
        precondition(quota.balance(at:quota.measuredAt) == 1.5 && quota.balance(at:quota.resetAt) == nil)
        precondition(quota.balance(at:quota.measuredAt.addingTimeInterval(-1)) == nil)
        let health = Data(#"{"ready":true,"enabled":true}"#.utf8)
        precondition((try? decoder.decode(AssistantCloudQuota.self,from:health)) == nil)
        let player = try! decoder.decode(AssistantCloudQuota.self,from:Data(sample.replacingOccurrences(of:"account",with:"player").utf8))
        precondition(player.balance(at:player.measuredAt) == nil)
        func balance(_ field: String) -> Double? {
            let source = sample.replacingOccurrences(of:#""remaining":1.5"#,with:field)
            return try! decoder.decode(AssistantCloudQuota.self,from:Data(source.utf8)).balance(at:quota.measuredAt)
        }
        precondition(balance(#""used":8.5"#) == 1.5)
        precondition(balance(#""remaining":11"#) == nil && balance(#""used":-1"#) == nil)
        precondition(balance(#""used":1,"remaining":2"#) == nil)
        precondition(balance(#""used":0,"stale":true"#) == nil)
        precondition(balance(#""used":10"#) == 0)
        print("PASS quota remaining/used, full depletion, invalid totals, stale data and health-only payloads")

    }
}
