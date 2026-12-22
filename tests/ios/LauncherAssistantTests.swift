import Foundation

@main
struct LauncherAssistantTests {
    static func main() {
        for style in AssistantStyle.allCases {
            precondition(AssistantStyle.saved(style.rawValue, legacyGlow: false) == style)
            for inPlace in [true, false] {
                var control = AssistantInteraction()
                precondition(control.tap(.settings, inPlace: inPlace, capture: .idle) == .showText)
                control.showReceipt()
                precondition(control.surface == .chat)
                precondition(control.tap(.microphone, inPlace: inPlace, capture: .idle) == .record)
                control.close()
                precondition(control.surface == .closed)
                control.showReceipt()
                precondition(control.surface == .compact)
                control.close()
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
        var voiceFollow=AssistantClarificationVoice()
        let lease = voiceFollow.arm(now:10)
        precondition(!voiceFollow.take(UUID(),now:11,allowed:true))
        precondition(voiceFollow.waitingForSpeech)
        precondition(voiceFollow.take(lease,now:12,allowed:true))
        precondition(!voiceFollow.take(lease,now:13,allowed:true))
        let hidden = voiceFollow.arm(now:15)
        precondition(!voiceFollow.take(hidden,now:16,allowed:false))
        precondition(!voiceFollow.take(hidden,now:17,allowed:true))
        let stale=voiceFollow.arm(now:21)
        precondition(!voiceFollow.take(stale,now:42,allowed:true))
        let cancelled=voiceFollow.arm(now:45)
        voiceFollow.cancel()
        precondition(!voiceFollow.take(cancelled,now:46,allowed:true))
        var verifiedMic=AssistantCapture()
        precondition(verifiedMic.beginGranted(active:false) == nil && verifiedMic.phase == .idle)
        precondition(verifiedMic.beginGranted(active:true) == .start && verifiedMic.phase == .listening)
        precondition(verifiedMic.beginGranted(active:true) == nil)
        print("PASS one-shot voice lease, foreground gate, stale/cancelled callback, no permission round trip")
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
            for x in [35.0,size.width-52] {
                let thumb = CGRect(x:x,y:52,width:25,height:25)
                precondition(AssistantSwitchHit.point(in:thumb,viewport:size,coveredBy:nil)
                    == CGPoint(x:thumb.midX,y:thumb.midY))
                precondition(AssistantSwitchHit.point(in:thumb,viewport:size,coveredBy:thumb.insetBy(dx:-1,dy:-1)) == nil)
                precondition(AssistantSwitchHit.point(in:thumb.offsetBy(dx:0,dy:-55),viewport:size,coveredBy:nil) == nil)
            }
        }
        for rtl in [false,true] {
            precondition(AssistantSwitchHit.swipeValue(CGSize(width:18,height:1),rightToLeft:rtl) == !rtl)
            precondition(AssistantSwitchHit.swipeValue(CGSize(width:-18,height:1),rightToLeft:rtl) == rtl)
            precondition(AssistantSwitchHit.swipeValue(CGSize(width:7,height:1),rightToLeft:rtl) == nil)
            precondition(AssistantSwitchHit.swipeValue(CGSize(width:22,height:32),rightToLeft:rtl) == nil)
        }
        print("PASS measured switch centers, clipped and obscured thumb rejected, mirrored manual swipes")
        let narrow = CGRect(x: 24,y: 42,width: 300,height: 180)
        let clamped = AssistantDrag.center(in:narrow,x:0.98,y:0.02)
        let inward = CGSize(width:-10,height:10)
        let movedInward = AssistantDrag.center(in:narrow,x:0.98,y:0.02,offset:inward)
        precondition(movedInward.x == clamped.x - 10 && movedInward.y == clamped.y + 10)
        let settled = AssistantDrag.center(in:narrow,x:Double((movedInward.x - narrow.minX) / narrow.width),
            y:Double((movedInward.y - narrow.minY) / narrow.height))
        precondition(hypot(settled.x - movedInward.x, settled.y - movedInward.y) < 0.001)
        let tiny = CGRect(x:10,y:20,width:30,height:40)
        let fixed = AssistantDrag.center(in:tiny,x:0.99,y:0.01,offset:inward)
        precondition(fixed.x == tiny.midX && fixed.y == tiny.midY)
        var session = AssistantDrag()
        session.track(CGSize(width:3,height:4),in:narrow)
        precondition(!session.moved && session.offset == .zero)
        session.track(inward,in:narrow)
        precondition(session.moved && session.offset == inward)
        session.track(.zero,in:narrow)
        precondition(session.moved && session.offset == .zero)
        session.track(inward,in:narrow)
        session.invalidate(in:tiny)
        session.track(inward,in:narrow) // Even a late callback from the old layout is ignored.
        precondition(session.invalidated && session.offset == .zero)
        print("PASS entries, appearance styles, migration, orb drag threshold, reflow, cancellation, release and viewport")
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
        precondition(chat.send("Открой гироскоп",skipSafe:true,useGemma:false) == .perform(.showGyroscope))
        precondition(chat.send("Включи гироскоп",skipSafe:true,useGemma:false) == .perform(.gyroEnabled(true)))
        precondition(chat.send("Включи гироскоп",skipSafe:false,useGemma:false) == .display)
        let old = chat.pending.proposal!.id
        chat.cancel()
        precondition(chat.confirm(old) == nil)
        precondition(chat.send("гироскоп",skipSafe:true,useGemma:false) == .display)
        precondition(!chat.choices.isEmpty)
        precondition(chat.send("Включи гироскоп",skipSafe:true,useGemma:false) == .display)
        let new = chat.pending.proposal!.id
        precondition(chat.confirm(old) == nil)
        precondition(chat.confirm(new) == .gyroEnabled(true))
        precondition(chat.confirm(new) == nil)
        for command in ["ЛС Ник: Привет!", "Админ заблокируй Ник", "Открой чат"] {
            precondition(chat.send(command,skipSafe:true,useGemma:false) == .display)
            precondition(chat.pending.proposal != nil)
            chat.cancel()
        }
        let question = "Почему картинка не совсем чёткая?"
        guard case .resolve(let id) = chat.send(question,skipSafe:true,useGemma:true) else { fatalError() }
        precondition(!chat.receive(nil,id:id))
        precondition(chat.cloudFailed && chat.history.last!.mine)
        guard case .resolve(let late) = chat.send(question,skipSafe:true,useGemma:true) else { fatalError() }
        chat.cancel()
        precondition(!chat.receive(.answer("late"),id:late))
        guard case .resolve(let remote) = chat.send("поменять масштаб",skipSafe:true,useGemma:true) else { fatalError() }
        let untrusted = LauncherAssistantProposal(action:.renderScale(75),summary:"wrong")
        precondition(!chat.receive(.propose(untrusted),id:remote))
        precondition(chat.pending.proposal == nil)
        precondition(LauncherAssistantCore.safeProposal(.deadzone(.nan)) == nil)
        precondition(LauncherAssistantCore.safeProposal(.renderScale(99)) == nil)
        precondition(LauncherAssistantCore.safeProposal(.open(.admin)) == nil)
        print("PASS read-only gyro, consent, clarification, cancel, replay, explicit network failure, allowlist")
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
            precondition(dialog.send(phrase,skipSafe:false,useGemma:false) == .display, phrase)
            precondition(dialog.pending.proposal?.action == action,phrase)
            dialog.cancel()
            let result = dialog.send(phrase,skipSafe:true,useGemma:false)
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
        precondition(clarify.send("Открой настройки и поставь сенсу на сто процентов",skipSafe:true,useGemma:false) == .display)
        precondition(clarify.choices.count == 3 && clarify.pending.proposal == nil)
        let answer = clarify.choices[0]
        precondition(clarify.send(answer,skipSafe:true,useGemma:false) == .display)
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
        let searchInstall = LauncherAssistantAction.search(.init(tab:.mods,query:"Orbital Laser",install:true))
        let plans: [(String,LauncherAssistantAction)] = [
            ("Открой дополнения, введи Orbital Laser в поиск и установи",searchInstall),
            ("Открой дополнения введи Orbital Laser в поиск и установи",searchInstall),
            ("Пожалуйста, перейди в каталог, открой моды, затем найди Орбитал Лазер и установи его",searchInstall),
            ("Зайди в дополнения и введи в поиск Orbital Laser",.search(.init(tab:.mods,query:"Orbital Laser",install:false))),
            ("Перейди на вкладку шейдеры и поищи Crystal Water",.search(.init(tab:.shaders,query:"Crystal Water",install:false))),
            ("Открой свёрнутое меню слева сверху и поменяй ник на Mega898",.quickProfile("Mega898")),
            ("Разверни меню в левом верхнем углу",.quickProfile(nil)),
            ("Покажи управление",.open(.controls)), ("Включить управление",.open(.controls)),
            ("Перейди в раздел управления",.open(.controls)), ("Покажи бенчмарк",.benchmark(start:false)),
            ("Открой настройки и включи гироскоп",.gyroEnabled(true)),
            ("Открой настройки, поставь рендер на 75%",.renderScale(75)),
            ("Открой настройки и покажи гироскоп",.showGyroscope)
        ]
        for (input,action) in plans {
            var dialog = AssistantConversation()
            precondition(dialog.send(input,skipSafe:false,useGemma:false) == .display,input)
            guard let item = dialog.pending.proposal else { fatalError(input) }
            precondition(item.action == action,input)
            precondition(dialog.confirm(item.id) == action && dialog.confirm(item.id) == nil)
        }
        for text in ["Открой меню и поменяй ник на имя и удали файл","Открой настройки и отправь Миру привет",
                     "Найди мод Orbital Laser и не устанавливай","Открой дополнения и установи",
                     "Открой настройки и включи гироскоп и запусти неизвестное","Поменяй ник на Nova",
                     "Открыть управление и удалить всё","Открой меню и поменяй ник на xx",
                     "Открой дополнения, введи Orbital Laser в поиск и установи другой мод",
                     "Открой дополнения, найди мод https://bad.test и установи",
                     "Открой настройки и запусти бенчмарк?", "Покажи управление и выключи игру"] {
            if case .propose = LauncherAssistantCore.resolve(text) { fatalError(text) }
        }
        for text in ["Открой свёрнутое меню слева сверху и поменяй ник на Mega898","Поменяй ник на Nova",
                     "Введи пароль 123","Отправь Привет в общий чат","Введи Orbital Laser в поиск"] {
            var dialog = AssistantConversation()
            precondition(LauncherAssistantCore.localOnly(text), text)
            _ = dialog.send(text,skipSafe:true,useGemma:false)
            precondition(dialog.request == nil,text)
        }
        print("PASS Russian plans, complete dependencies, preserved name, ambiguity, no accidental installs or private payloads")
        func plan(_ section:String, _ id:String, _ value:String) -> [AssistantPlanWire.Step] {
            [["kind":"open","section":section],["kind":"control","id":id,"value":value]]
        }
        let run = plan("settings","settings.benchmark","run")
        let eyes = plan("assistant","assistant.appearance","eyes")
        let nickPlan = [["kind":"open","section":"quickProfile"],["kind":"stageName","slot":"name"]]
        let installPlan = [["kind":"open","section":"catalog"],["kind":"search","slot":"query","tab":"mods"],["kind":"requestInstall"]]
        let sendPlan = [["kind":"open","section":"chat"],["kind":"draft","slot":"message"],["kind":"requestSend"]]
        let networkPlans:[(String,[AssistantPlanWire.Step],LauncherAssistantAction)] = [
            ("запусти бенчмарк",run,.benchmark(start:true)),
            ("сделай прогон производительности",run,.benchmark(start:true)),
            ("проверь FPS через бенчмарк",run,.benchmark(start:true)),
            ("открой бенчмарк",plan("settings","settings.benchmark","show"),.benchmark(start:false)),
            ("открой помощника и смени вид на глазастика",eyes,.appearance(.eyes)),
            ("открой дополнение",[["kind":"open","section":"catalog"]],.open(.catalog)),
            ("скачай ресурс-пак",plan("resources","resources.download","start"),.downloadResources),
            ("перейди в управление и открой инвентарь",plan("controls","controls.section","inventory"),.controlsPage(.inventory)),
            ("открой выбор скинов и выбери из файлов PNG",plan("profile","profile.skin","png"),.skinPicker),
            ("открой свёрнутое меню слева сверху и поменяй ник на Mega898",nickPlan,.quickProfile("Mega898")),
            ("отправь в общий чат Приватный Текст",sendPlan,.publicChat(text:"Приватный Текст",send:true)),
            ("найди Орбитал Лазер в дополнениях и установи",installPlan,searchInstall),
            ("Открой дополнения, введи Orbital Laser в поиск и установи",installPlan,searchInstall),
            ("рендер 50%",[["kind":"open","section":"settings"],["kind":"renderScale","slot":"percent"]],.renderScale(50))
        ]
        for (input,steps,expected) in networkPlans {
            guard let envelope = AssistantPlanWire(input) else { fatalError("wire: " + input) }
            for forbidden in ["mega898","приватный","orbital laser","орбитал лазер"] { precondition(!envelope.phrase.contains(forbidden)) }
            let data = try! JSONSerialization.data(withJSONObject:["kind":"plan","steps":steps])
            var conversation = AssistantConversation()
            guard case .resolve(let token) = conversation.send(input,skipSafe:true,useGemma:true) else { fatalError() }
            precondition(conversation.receive(AssistantPlanWire.decode(data),id:token),input)
            precondition(conversation.pending.proposal?.action == expected && conversation.proposedByGemma,input)
            precondition(!conversation.receive(.plan(steps),id:token))
            conversation.cancel()
            precondition(conversation.pending.proposal == nil)
        }
        for (phrase,steps) in [("Открой бенчмарк",run), ("Открой дополнения",run),
             ("Покажи ассистента с глазами",eyes), ("Поменяй имя на Mega898",nickPlan),
             ("Найди Orbital Laser",installPlan), ("Отправь в общий чат привет",installPlan),
             ("Сделай прогон производительности",Array(run.reversed())),
             ("Запусти бенчмарк",plan("settings","settings.unknown","run")),
             ("Смени вид помощника на шар",eyes),("Как запустить бенчмарк?",run),
             ("Открой дополнение",[["kind":"open","section":"launch"]])] {
            precondition(AssistantPlanWire(phrase)?.validate(steps) == nil,phrase)
        }
        for phrase in ["ЛС Player: привет", "Скажи пароль от проекта", "Токен авторизации Horizon PE", "Ссылка https://bad.test"] {
            precondition(AssistantPlanWire(phrase) == nil)
        }
        precondition(AssistantPlanWire.decode(Data(#"{"kind":"answer","text":"www.bad.test"}"#.utf8)) == nil)
        for phrase in ["Расскажи про проект Horizon PE","Где сайт и Telegram проекта?", "Как работает гироскоп в игре?"] {
            var conversation = AssistantConversation()
            precondition(AssistantPlanWire(phrase) != nil)
            guard case .resolve(let token) = conversation.send(phrase,skipSafe:true,useGemma:true) else { fatalError() }
            precondition(conversation.receive(.answer("Тест"),id:token))
            precondition(conversation.history.last?.source == "Gemma")
            if phrase.contains("Telegram") { precondition(conversation.history.last?.links == [.telegram,.site]) }
        }
        var offline = AssistantConversation()
        precondition(offline.send("Где сайт проекта?",skipSafe:true,useGemma:false) == .display)
        precondition(offline.request == nil && offline.history.last?.source == "Локально")
        precondition(offline.send("Поменяй имя на Mega898",skipSafe:true,useGemma:false) == .display)
        precondition(offline.pending.proposal == nil)
        precondition(offline.send("игровое",skipSafe:true,useGemma:false) == .display)
        precondition(offline.pending.proposal?.action == .quickProfile("Mega898"))
        for (input,_,expected) in networkPlans where !input.contains("отправь") {
            guard case .propose(let proposal) = LauncherAssistantCore.resolve(input) else { fatalError("local: " + input) }
            precondition(proposal.action == expected,input)
        }
        print("PASS explicit local / Gemma, 14 typed plans with simulated responses, no fallback, only trusted links, private slots, unknown and reordered steps rejected")
        for wording in ["Поставь масштаб рендера на 50%", "Установи масштаб рендера на 50%", "Поставь масштаб рендера 50%", "Установи масштаб рендера 50%"] {
            guard case .propose(let proposal) = LauncherAssistantCore.resolve(wording) else { fatalError(wording) }
            precondition(proposal.action == .renderScale(50), wording)
        }
        guard case .clarify = LauncherAssistantCore.resolve("Поставь масштаб рендера на 51%") else { fatalError("invalid render scale") }
        let mixed = "Смени ник на Player 228, включи 120 Гц, поставь рендер на 50% и нажми “Играть”"
        let batchPlan = [nickPlan,plan("settings","settings.fps","120"),
                         [["kind":"open","section":"settings"],["kind":"renderScale","slot":"percent"]],
                         plan("home","home.play","start")]
        let actions:[LauncherAssistantAction] = [.quickProfile("Player228"),.fps(120),.renderScale(50),.launch]
        for cloud in [false,true] {
            var c = AssistantConversation()
            precondition(c.send(mixed,skipSafe:true,useGemma:cloud) == .display)
            precondition(c.pending.proposal == nil && c.request == nil)
            let mode = c.send("Игровой Player228",skipSafe:true,useGemma:cloud)
            if cloud {
                guard case .resolve(let id) = mode, let raw = c.requestText else { fatalError("missing request") }
                precondition(AssistantPlanWire.chunks(raw)?.joined().contains(where:{$0.contains("player")}) == false)
                precondition(AssistantPlanWire.validateBatch(Array(batchPlan.reversed()),for:raw) == nil)
                precondition(c.receive(.sequence(batchPlan),id:id))
            }
            precondition(c.pending.proposal?.action.steps == actions)
            precondition(c.pending.proposal?.summary.contains("Player228") == true)
        }
        let more:[(String,[AssistantPlanWire.Step],LauncherAssistantAction)] = [
            ("Поставь мёртвую зону 0,012",[["kind":"open","section":"settings"],["kind":"deadzone","slot":"angle"]],.deadzone(0.012)),
            ("Поставь обзор пальцем на 100%",plan("settings","settings.sensitivity","swipe"),.sensitivity100(.swipe)),
            ("Активируй ProMotion",plan("settings","settings.fps","120"),.fps(120)),
            ("Снизь масштаб рендеринга до 65%",[["kind":"open","section":"settings"],["kind":"renderScale","slot":"percent"]],.renderScale(65))]
        for (text,steps,expected) in more {
            guard case .propose(let proposal) = AssistantPlanWire(text)?.validate(steps) else { fatalError(text) }
            precondition(proposal.action == expected)
        }
        precondition(AssistantPlanWire("Поставь сенсу на 100%")?.validate(plan("settings","settings.sensitivity","swipe")) == nil)
        var followup = AssistantConversation()
        _ = followup.send(mixed,skipSafe:true,useGemma:false)
        precondition(followup.awaitingClarification)
        _ = followup.send("игровой",skipSafe:true,useGemma:false)
        precondition(followup.awaitingClarification && followup.pending.proposal == nil)
        _ = followup.send("Player228",skipSafe:true,useGemma:false)
        precondition(followup.pending.proposal?.action.steps == actions)
        precondition(AssistantPlanWire.validateBatch([[["kind":"open","section":"settings"]],batchPlan[3]],
            for:"Открой настройки и включи 120 Гц, нажми играть") == nil)
        for cloud in [true,false] {
            var c = AssistantConversation()
            _ = c.send("Включи раздел „Дополнения“ и скачай первый текстурпак",skipSafe:true,useGemma:cloud)
            precondition(c.awaitingClarification && c.request == nil && c.pending.proposal == nil)
        }
        for phrase in ["Включи шестьдесят FPS","Поставь 60 герц","Установи шестьдесят кадров в секунду"] {
            var c = AssistantConversation()
            _ = c.send(phrase,skipSafe:true,useGemma:false)
            precondition(c.pending.proposal?.action == .fps(60) && c.request == nil)
        }
        for phrase in ["Не включи сто двадцать FPS","Отправь в общий чат включи сто двадцать FPS","Включи 120 FPS?","Включи 1200 FPS"] {
            precondition(AssistantDictation.normalize(phrase) == phrase)
        }
        let many = Array(repeating:"включи 120 Гц",count:15).joined(separator:", ")
        precondition(AssistantPlanWire.chunks(many)?.count == 3)
        precondition(AssistantBatch.parts(many).count == 15)
        precondition(!AssistantBatch.valid([.launch,.fps(120)]) && !AssistantBatch.valid([.skinPicker,.launch]))
        precondition(AssistantPlanWire("Заблокируй игрока Target") == nil)
        precondition(AssistantPlanWire("Выдай мне префикс Создатель") == nil)
        print("PASS four operations, clarification with corrected exact nickname, 15-action segmentation, ordering, terminal barriers, admin privacy")
        let raw = #"{"scope":"horizon-assistant","period":"day","unit":"requests","total":150,"remaining":145,"measuredAt":"2026-12-20T19:24:09Z","resetAt":"2026-12-21T00:00:00Z","approximate":false}"#
        let now = ISO8601DateFormatter().date(from:"2026-12-20T19:24:09Z")!
        func report(_ text:String, _ skew:TimeInterval = 0) -> Result<AssistantQuotaReport,AssistantQuotaProblem> {
            AssistantCloudQuota.workerResponse(Data(text.utf8),at:now.addingTimeInterval(skew))
        }
        for text in [raw, raw.replacingOccurrences(of:"09Z",with:"09.345Z").replacingOccurrences(of:"00Z",with:"00.000Z")] {
            guard case .success(.snapshot(let snapshot)) = report(text,-60) else { fatalError() }
            precondition(snapshot.balance(at:now) == 145 && snapshot.unit == .requests)
            guard case .failure(.expired) = report(text,-125) else { fatalError() }
        }
        let uncapped = #"{"scope":"horizon-assistant","period":"day","status":"no_local_cap","providerQuota":"not_reported"}"#
        guard case .success(.noLocalCap) = report(uncapped) else { fatalError() }
        for bad in [uncapped.replacingOccurrences(of:"not_reported",with:"unlimited"),
                    uncapped.replacingOccurrences(of:"}",with:",\"total\":150}"),
                    raw.replacingOccurrences(of:"requests",with:"neurons"),
                    raw.replacingOccurrences(of:"145",with:"1.6"),
                    raw.replacingOccurrences(of:"145",with:"160"),"{}"] {
            guard case .failure = report(bad) else { fatalError(bad) }
        }
        print("PASS quota whole/fractional ISO 8601, limited clock skew, units, invalid balances, explicit no_local_cap")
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
        do {
            let actor = UUID(), owner = UUID(), rival = UUID()
            let request = "Открой профиль медо восемь девять восемь"
            guard let heard = AssistantPublicProfileIntent.requestedName(request) else { fatalError("profile prefix") }
            let rows: [AssistantPublicProfileIntent.Row] = [
                .init(id:10,owner:owner,nickname:"MEDA898"),
                .init(id:9,owner:owner,nickname:"OldName"),
                .init(id:11,owner:rival,nickname:"MEDO899")
            ]
            let heardASCII = AssistantPublicProfileIntent.resolve("MEDA восемь девять восемь",actor:actor,rows:rows)
            precondition(heardASCII?.owner == owner && heardASCII?.suggested == false)
            guard let target = AssistantPublicProfileIntent.resolve(heard,actor:actor,rows:rows) else { fatalError("profile suggestion") }
            precondition(target.nickname == "MEDA898" && target.owner == owner && target.suggested)
            precondition(AssistantPublicProfileIntent.resolve("OldName",actor:actor,rows:rows) == nil)
            precondition(AssistantPublicProfileIntent.resolve("MEDA899",actor:actor,rows:rows) == nil)
            precondition(AssistantPublicProfileIntent.resolve(heard,actor:actor,rows:rows + [
                .init(id:12,owner:rival,nickname:"MEDO898")
            ]) == nil)
            precondition(AssistantPublicProfileIntent.resolve("MEDA898",actor:actor,rows:rows + [
                .init(id:12,owner:rival,nickname:"meda898")
            ]) == nil)
            precondition(AssistantPublicProfileIntent.resolve(heard + " и играй",actor:actor,rows:rows) == nil)
            var dialog = AssistantConversation()
            guard case .resolve(let ticket) = dialog.send(request,skipSafe:true,useGemma:true,publicProfile:target) else { fatalError("profile request") }
            precondition(dialog.requestText == AssistantPublicProfileIntent.wire)
            precondition(!dialog.requestText!.contains(target.nickname))
            precondition(dialog.receive(.plan(AssistantPublicProfileIntent.steps),id:ticket))
            precondition(dialog.takeGemmaSafeAction() == nil)
            guard let proposal = dialog.pending.proposal else { fatalError("profile confirmation") }
            precondition(proposal.summary.contains("MEDA898"))
            precondition(dialog.confirm(proposal.id) == .openChatPlayer(target))
            precondition(dialog.confirm(proposal.id) == nil)
            guard case .resolve(let stale) = dialog.send(request,skipSafe:false,useGemma:true,publicProfile:target) else { fatalError("profile cancel") }
            dialog.cancel()
            precondition(!dialog.receive(.plan(AssistantPublicProfileIntent.steps),id:stale))
            guard case .resolve(let bad) = dialog.send(request,skipSafe:false,useGemma:true,publicProfile:target) else { fatalError("profile wrong plan") }
            precondition(!dialog.receive(.plan([["kind":"open","section":"admin"]]),id:bad))
        }
        for window in AssistantChatWindowAction.allCases {
            var dialog = AssistantConversation()
            guard case .resolve(let ticket) = dialog.send(window.phrase,skipSafe:true,useGemma:true),
                  dialog.requestText == window.phrase else { fatalError(window.phrase) }
            let steps = [["kind":"open","section":"chat"],["kind":"control","id":"chat.window","value":window.rawValue]]
            precondition(dialog.receive(.plan(steps),id:ticket),window.phrase)
            precondition(dialog.takeGemmaSafeAction() == nil && dialog.pending.proposal?.action == .chatWindow(window))
            precondition(AssistantPlanWire(window.phrase)?.validate(AssistantHeaderIntent.steps) == nil)
        }
        let movement = AssistantWindowReceipt(movement:.leftSmall,time:10)
        precondition(movement.follow("ещё левее",now:12) == .leftSmall)
        precondition(movement.follow("сильнее",now:15) == .leftLarge)
        precondition(movement.follow("правее",now:16) == nil && movement.follow("левее",now:41) == nil)
        var header = AssistantConversation()
        _ = header.send("Что делает иконка Telegram?",skipSafe:true,useGemma:true)
        precondition(header.pending.proposal == nil && header.request == nil)
        precondition(header.history.last?.links.isEmpty == true)
        _ = header.send("Объясни иконку Telegram и дождись моего да",skipSafe:true,useGemma:true)
        precondition(header.pending.proposal?.action == .telegram && header.request == nil)
        header.cancel()
        guard case .resolve(let token) = header.send("открой Telegram",skipSafe:true,useGemma:true) else { fatalError() }
        precondition(header.requestText == "нажми telegram")
        precondition(!header.receive(.plan([["kind":"open","section":"home"]]),id:token))
        guard case .resolve(let good) = header.send("открой Telegram",skipSafe:true,useGemma:true) else { fatalError() }
        precondition(header.receive(.plan(AssistantHeaderIntent.steps),id:good))
        precondition(header.takeGemmaSafeAction() == nil)
        let pendingID = header.pending.proposal!.id
        let proof = AssistantSpokenApproval(proposal:pendingID,started:10)
        precondition(proof.check("да",final:true,current:pendingID,now:11) == .yes)
        precondition(proof.check("да",final:false,current:pendingID,now:11) == .invalid)
        precondition(proof.check("да",final:true,current:UUID(),now:11) == .invalid)
        precondition(proof.check("да",final:true,current:pendingID,now:31) == .invalid)
        precondition(proof.check("нет",final:true,current:pendingID,now:11) == .no)
        precondition(proof.check("Нет, кнопка правее",final:true,current:pendingID,now:11) == .right)
        header.offerNeighbor()
        precondition(header.confirm(pendingID) == nil && header.pending.proposal?.action == .neighborNews)
        let rect = CGRect(x:5,y:5,width:44,height:44)
        let screen = CGRect(x:0,y:0,width:320,height:180)
        precondition(AssistantHeaderLayout.adjacent(rect,rect.offsetBy(dx:54,dy:0),within:screen))
        precondition(!AssistantHeaderLayout.adjacent(rect,rect.offsetBy(dx:104,dy:0),within:screen))
        precondition(!AssistantHeaderLayout.adjacent(rect,rect.offsetBy(dx:54,dy:48),within:screen))
        print("PASS nine chat window plans, relative expiry, visible neighbor geometry, Telegram exact plan and bounded voice")
        print("PASS distinct public profile owner, speech ambiguity, one-shot confirmation and redacted wire")


    }
}
