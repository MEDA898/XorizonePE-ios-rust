import SwiftUI
import AVFoundation

private struct AssistantOpenKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var openAssistantText: (() -> Void)? {
        get { self[AssistantOpenKey.self] }
        set { self[AssistantOpenKey.self] = newValue }
    }
}

// Install inside each launcher presentation. UIKit owns the window and can
// present system dialogs above us. Only the visible controls consume touches.
@MainActor
struct LauncherAssistantLayer: ViewModifier {
    var visible = true
    var perform: ((LauncherAssistantAction) -> String)? = nil

    @AppStorage("launcherAssistant.enabled") private var enabled = false
    @AppStorage("launcherAssistant.remoteEnabled") private var consent = false
    @AppStorage(AssistantChatMode.key) private var chatMode:AssistantChatMode = .gemma
    private var access:AssistantChatMode.Access {
        chatMode.access(consent:consent,available:LauncherAssistantCloud.endpoint != nil)
    }
    private var needsChoice:Bool { access == .consentRequired || access == .unavailable }
    private var sourceTitle:String {
        switch access {
        case .local: "На устройстве"
        case .consentRequired: "Облачные ответы выключены"
        case .unavailable: "Сервер не настроен"
        case .gemma: "Через Cloudflare"
        }
    }
    @AppStorage("launcherAssistant.listenInPlace") private var inPlace = false
    @AppStorage("launcherAssistant.skipSafeConfirmation") private var skipSafe = false
    @AppStorage("launcherAssistant.speakAnswers") private var speakAnswers = false
    @AppStorage("launcherAssistant.voiceClarification") private var voiceClarification = false
    @State private var clarificationVoice = AssistantClarificationVoice()
    @State private var listeningForValue = false
    @AppStorage("launcherAssistant.glowStyle") private var legacyGlow = false
    @AppStorage("launcherAssistant.style") private var appearance = ""
    @State private var showText = false
    @State private var consentDialog = false
    @State private var retryLocal: String?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @StateObject private var speech = LauncherAssistantSpeech()
    @Environment(\.assistantAccount) private var account
    @Environment(\.assistantPointer) private var pointer
    @Environment(\.assistantChatModel) private var adminModel
    @State private var review:AssistantAdminIntent?
    @State private var proposedAccount: UUID?
    @State private var keepOpen = false
    @State private var flow = AssistantInteraction()
    @State private var chat = AssistantConversation()
    @State private var explainedTelegram:TimeInterval?
    @State private var spoken:AssistantSpokenApproval?
    @State private var movementID:UUID?
    @State private var draft = ""
    @State private var issue: String?
    @State private var resolution: Task<Void, Never>?
    @State private var pulse: AssistantMood = .idle
    @State private var resetPulse: Task<Void, Never>?
    @FocusState private var focused: Bool

    private var style: AssistantStyle { .saved(appearance, legacyGlow: legacyGlow) }
    private var available: Bool { visible && enabled }
    private var active: Bool { UIApplication.shared.applicationState == .active }
    private var compact: Bool { flow.surface == .compact }
    private var expanded: Bool { available && flow.surface == .chat }
    private var loading: Bool { chat.request != nil }
    private var mood: AssistantMood {
        if loading || speech.phase == .finishing { return .processing }
        if speech.busy { return .listening }
        if issue != nil || speech.status != nil { return .stopped }
        return pulse
    }

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(AssistantDepartureBlock.self) { keepOpen = $0 }
            .environment(\.openAssistantText, { tap(.settings) })
            .accessibilityHidden(expanded)
            .overlay {
                if available {
                    if expanded {
                        fullChat.transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    } else {
                        AssistantFloatingButton(style:style,mood:mood,inPlace:inPlace,
                                                recording:speech.busy,loading:loading,
                                                expanded:compact,activate:{ tap(.circle) }) {
                            compactCard
                        }
                    }
                }
            }
            .animation(reduced ? nil : .easeOut(duration: 0.22), value: flow.surface)
            .onChange(of: speech.result?.id) { _, _ in
                guard let transcript = speech.result, active, available, flow.surface != .closed else { return }
                if let ticket = spoken {
                    spoken = nil
                    let result = ticket.check(transcript.text,final:transcript.final,current:chat.pending.proposal?.id,
                                              now:ProcessInfo.processInfo.systemUptime)
                    switch result {
                    case .yes: if let action = chat.confirm(ticket.proposal) { execute(action) }
                    case .no: chat.cancel(); issue = "Действие отменено."
                    case .right: redirectRight()
                    case .invalid: issue = "Нужен точный ответ «да» или «нет». Повтори подтверждение."
                    }
                    return
                }
                let answering = listeningForValue
                listeningForValue = false
                if compact && transcript.final {
                    let cleaned=transcript.text.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" .!"))
                    if answering && ["не надо","отмена","нет","стоп"].contains(cleaned) {
                        chat.cancel(); issue = "Уточнение отменено."; return
                    }
                    if answering && !chat.acceptsAutomaticVoiceReply(transcript.text) {
                        chat.cancel(); issue = "Ответ не похож на нужное значение. Нажми микрофон для нового запроса."; return
                    }
                    send(transcript.text,forceConfirmation:answering,voiceOrigin:!answering)
                } else {
                    if answering {
                        chat.cancel(); issue = "Не расслышал значение. Нажми микрофон, чтобы начать заново."; return
                    }
                    draft += draft.isEmpty ? transcript.text : " " + transcript.text
                    if !transcript.final { issue = "Фраза распознана частично. Проверь текст перед отправкой." }
                    react(.message)
                }
            }
            .onChange(of: available) { _, value in if !value { close() } }
            .onChange(of: inPlace) { _, _ in if compact { close() } }
            .onChange(of: access) { _, _ in
                if speech.busy || loading || chat.pending.proposal != nil || review != nil || chat.awaitingClarification { interrupt() }
                retryLocal = nil
            }
            .confirmationDialog("Включить Gemma через Cloudflare?",isPresented:$consentDialog,titleVisibility:.visible) {
                Button("Разрешить облачные ответы") {
                    if active && available && access == .consentRequired { consent = true }
                }
                Button("Отмена",role:.cancel) {}
            } message: {
                Text("Разрешённые слова запроса передаются в Cloudflare. Имена, сообщения, файлы и данные входа остаются на устройстве.")
            }
            .onChange(of: speakAnswers) { _, value in if !value { stopQuestionSpeech() } }
            .onChange(of: voiceClarification) { _, value in
                if !value && (clarificationVoice.waitingForSpeech || listeningForValue) { interrupt() }
            }
            .onChange(of: speech.status) { _, status in
                if status != nil && listeningForValue {
                    listeningForValue=false
                    clarificationVoice.cancel()
                    chat.cancel()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                if available && flow.surface != .closed { speech.becameActive() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                // Permission sheets are transient. A real background transition
                // below always invalidates the permission generation.
                if speech.phase == .listening || speech.phase == .finishing || !speech.busy { interrupt() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScene.didEnterBackgroundNotification)) { _ in
                close()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                close()
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
                if let kind = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                   kind == AVAudioSession.InterruptionType.began.rawValue {
                    if listeningForValue || clarificationVoice.waitingForSpeech { interrupt() }
                    else { speech.interrupt() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for:AssistantPointer.catalogUpdate)) { event in
                guard let pointer, event.object as? AssistantPointer === pointer,
                      active, available, review == nil, !loading, !speech.busy,
                      chat.pending.proposal == nil, chat.history.isEmpty, draft.isEmpty,
                      let text = event.userInfo?["status"] as? String else { return }
                if inPlace { flow.showReceipt() }
                if speakAnswers { speech.speak(text) }
                react(.message)
            }
            .onDisappear { close() }
    }

    private func tap(_ source: AssistantInteraction.Source) {
        guard available else { return }
        if review != nil && source == .circle { return }
        if source == .circle && speech.speaking {
            stopQuestionSpeech()
            react(.stopped)
            return
        }
        if source == .circle && loading { interrupt(); return }
        if source == .circle && chat.pending.proposal != nil {
            spoken = nil; speech.cancel()
            chat.cancel()
            issue = "Действие отменено."
            react(.stopped)
            return
        }
        switch flow.tap(source, inPlace: inPlace, capture: speech.phase) {
        case .showText:
            if listeningForValue || clarificationVoice.waitingForSpeech { interrupt() }
            if speech.busy && !speech.partial.isEmpty { draft = speech.partial }
            speech.cancel()
            issue = nil
            react(.message)
        case .record:
            focused = false
            if compact && !chat.awaitingClarification { chat = AssistantConversation(); draft = ""; retryLocal = nil }
            issue = nil
            speech.begin()
        case .finish: speech.finishCapture()
        case .stop:
            speech.cancel()
            issue = "Голосовой ввод остановлен."
            react(.stopped)
        }
    }

    private func react(_ mood: AssistantMood) {
        resetPulse?.cancel()
        pulse = mood
        resetPulse = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(880)) } catch { return }
            pulse = .idle
        }
    }

    private func redirectRight() {
        let wasTelegram = chat.pending.proposal?.action == .telegram
        chat.cancel()
        spoken = nil
        speech.cancel()
        guard wasTelegram, pointer?.headerReady(news:true) == true else {
            issue = "Отменено. Уточни название кнопки."
            return
        }
        issue = nil
        chat.offerNeighbor()
    }

    private func stopQuestionSpeech() {
        if listeningForValue || clarificationVoice.waitingForSpeech { interrupt() }
        else { speech.stopSpeaking() }
    }

    private func interrupt() {
        clarificationVoice.cancel()
        listeningForValue=false
        spoken = nil
        pointer?.forgetMovement()
        explainedTelegram = nil
        if review != nil { review = nil; issue = "Проверка прервана. Если запрос был отправлен, проверь результат в админ-панели." }
        speech.interrupt()
        if loading { issue = "Запрос остановлен. Отправь вопрос ещё раз." }
        if chat.pending.proposal != nil { issue = "Подтверждение отменено. Ничего не изменилось." }
        resolution?.cancel()
        resolution = nil
        chat.cancel()
    }

    private func close() {
        clarificationVoice.cancel()
        listeningForValue=false
        explainedTelegram = nil
        spoken = nil
        focused = false
        resolution?.cancel()
        resolution = nil
        speech.cancel()
        draft = ""
        issue = nil
        chat = AssistantConversation()
        review = nil
        retryLocal = nil
        consentDialog = false
        flow.close()
        react(.stopped)
    }

    private func execute(_ action: LauncherAssistantAction) {
        speech.stopSpeaking()
        guard active && available else { issue = "Переход прерван."; return }
        guard !action.requiresAccount || (proposedAccount != nil && proposedAccount == account) else {
            issue = "Проверь вход в аккаунт чата и повтори запрос."
            return
        }
        if let movementID, movementID != pointer?.lastMovement?.id {
            issue = "Окно изменилось. Укажи направление заново."
            return
        }
        guard !keepOpen else {
            issue = "Сначала заверши работу или сохрани изменения на этом экране."
            return
        }
        guard let perform else {
            issue = "Закрой это окно перед переходом в другой раздел."
            return
        }
        let result = perform(action)
        if result.isEmpty { close() }
        else { issue = result }
    }

    private func send(_ input: String, forceConfirmation: Bool = false, voiceOrigin:Bool = false) {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !loading, !speech.busy, chat.pending.proposal == nil else { return }
        guard active && available else { issue = "Лаунчер приостановлен. Повтори отправку."; return }
        guard !needsChoice else {
            draft = text
            focused = false
            return
        }
        focused = false
        draft = ""
        clarificationVoice.cancel()
        speech.cancel()
        issue = nil
        let previousExplanation = explainedTelegram
        explainedTelegram = nil
        let now = ProcessInfo.processInfo.systemUptime
        if text.lowercased().range(of:#"^объясни и дождись моего [«“"]?да[»”"]?[.!]?$"#,options:.regularExpression) != nil {
            guard let previousExplanation, (0...30).contains(now-previousExplanation) else {
                issue = "Какую кнопку объяснить?"
                return
            }
            text = "Объясни иконку Telegram и дождись моего да"
        }
        if AssistantHeaderIntent.parse(text) == .explain { explainedTelegram = now }
        movementID = nil
        if AssistantWindowReceipt.relative(text) != nil {
            guard let last = pointer?.lastMovement,
                  let move = last.follow(text,now:ProcessInfo.processInfo.systemUptime) else {
                issue = "Уточни, какое окно и куда передвинуть."
                return
            }
            movementID = last.id
            text = move.phrase
        } else { pointer?.forgetMovement() }
        if let intent = AssistantHeaderIntent.parse(text), intent != .explain,
           pointer?.bindHeader() != true {
            issue = "Кнопка Telegram сейчас не видна. Открой главный экран."
            return
        }
        proposedAccount = account
        retryLocal = nil
        let publicProfile: AssistantPublicProfileTarget?
        if let name = AssistantPublicProfileIntent.requestedName(text) {
            guard let model = adminModel, model.configured, model.signedIn,
                  let actor = model.myID else {
                issue = "Войди в общий чат, чтобы найти профиль по нику."
                draft = text
                return
            }
            guard let target = AssistantPublicProfileIntent.resolve(name,actor:actor,rows:model.assistantPublicProfileRows) else {
                issue = "Не вижу однозначного совпадения в загруженном общем чате. Введи точный ник или открой карточку через аватар."
                draft = text
                return
            }
            publicProfile = target
        } else { publicProfile = nil }
        if let intent = AssistantAdminIntent.parse(text) {
            guard let adminModel, let account, account == adminModel.myID,
                  AssistantAdminService.allowed(adminModel,intent) else {
                issue = AssistantAdminFailure.denied.rawValue
                return
            }
            if compact { tap(.settings) }
            review = intent
            return
        }
        // Only a strictly public navigation request can use the planner. Role
        // names, player names and moderation operations stay on the device.
        let publicNavigation = access == .gemma && AssistantPublicPlan.enabled && AssistantPublicPlan(text) != nil
        if publicProfile == nil && !publicNavigation && AssistantAdminIntent.isSensitive(text) {
            if case .propose(let proposal) = LauncherAssistantCore.resolveSingle(text),
               proposal.action == .open(.admin) || proposal.action == .open(.adminBlocks) {
                guard adminModel?.canModerate == true else { issue = AssistantAdminFailure.denied.rawValue; return }
                _ = chat.send(text,skipSafe:false,useGemma:false)
                return
            }
            issue = "Уточни действие и один точный ник. Административные запросы доступны только внутри лаунчера."
            return
        }
        switch chat.send(text, skipSafe: skipSafe && !forceConfirmation, useGemma:access == .gemma, publicProfile:publicProfile) {
        case .perform(let action): execute(action)
        case .display: received()
        case .resolve(let id):
            guard let payload = chat.requestText else { return }
            resolution = Task { @MainActor in
                var problem = LauncherAssistantCloud.Problem.unsupported
                var response:LauncherAssistantReply?
                do { response = try await LauncherAssistantCloud.checked(payload) }
                catch let error as LauncherAssistantCloud.Problem { problem = error }
                catch { problem = .server }
                guard !Task.isCancelled, chat.request == id, available, access == .gemma, active else { return }
                resolution = nil
                if !chat.receive(response, id: id) {
                    issue = response == nil ? problem.rawValue : LauncherAssistantCloud.Problem.invalidPlan.rawValue
                    retryLocal = publicProfile == nil ? payload : text
                } else if !forceConfirmation, let action = chat.takeGemmaSafeAction() {
                    execute(action)
                    return
                }
                received(allowSpokenFollowUp:voiceOrigin)
            }
        }
    }

    private func received(allowSpokenFollowUp:Bool = false) {
        react(.message)
        guard speakAnswers, let answer=chat.history.last, !answer.mine else { return }
        guard allowSpokenFollowUp, voiceClarification, compact, access == .gemma, chat.awaitingSpokenValue,
              available, active, review == nil, chat.pending.proposal == nil else {
            speech.speak(answer.text)
            return
        }
        let ticket=clarificationVoice.arm(now:ProcessInfo.processInfo.systemUptime)
        let started=speech.speak(answer.text) {
            let allowed = voiceClarification && speakAnswers && active && available && compact && access == .gemma &&
                !loading && review == nil && chat.pending.proposal == nil && chat.awaitingSpokenValue &&
                chat.history.last?.id == answer.id
            guard clarificationVoice.take(ticket,now:ProcessInfo.processInfo.systemUptime,allowed:allowed) else { return }
            listeningForValue=speech.beginFollowUp()
        }
        if !started { clarificationVoice.cancel() }
    }
}

private extension LauncherAssistantLayer {
    var fullChat: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { focused = false }
            VStack(spacing: 0) {
                header
                Divider().overlay(Lagoon.edge)
                messages
                if chat.pending.proposal == nil && review == nil { composer }
            }
            .frame(maxWidth: 660, maxHeight: .infinity)
            .background(LinearGradient(colors: [Lagoon.night, PanelLook.canvas],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Lagoon.edge).allowsHitTesting(false))
            .padding(.horizontal, 6).padding(.vertical, 4)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { close() }
            .accessibilityIdentifier("assistant.chat")
        }
        .font(.system(.body, design: .rounded)).foregroundStyle(.white).tint(Lagoon.ice)
    }

    @ViewBuilder var header: some View {
        HStack(spacing: 12) {
            AssistantIcon(style: style, mood: mood, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Помощник").font(.headline).accessibilityAddTraits(.isHeader)
                if !type.isAccessibilitySize {
                    Text(sourceTitle)
                        .font(.caption).foregroundStyle(Lagoon.ice)
                }
            }
            Spacer(minLength: 0)
            closeButton
        }.padding(.horizontal, 14).padding(.vertical, 8)
        AssistantModePicker(mode:$chatMode)
            .padding(.horizontal,14).padding(.bottom,6)
    }

    private var accessNotice: some View {
        VStack(alignment:.leading,spacing:10) {
            Label("Нейросеть (Gemma)",systemImage:"sparkles").font(.headline)
            if access == .consentRequired {
                Text("Включи облачные ответы, чтобы отправлять разрешённые слова запроса в Gemma через Cloudflare. До согласия ничего не отправляется.")
                    .font(.subheadline)
                Button("Включить облачные ответы") { consentDialog = true }
                    .buttonStyle(.borderedProminent).tint(Lagoon.blue)
                    .accessibilityIdentifier("assistant.allowCloud")
            } else {
                Text("В этой сборке сервер не настроен. Можно продолжить на устройстве.").font(.subheadline)
            }
            Button("Выбрать локальный режим") { chatMode = .local }
                .buttonStyle(.bordered).accessibilityIdentifier("assistant.chooseLocal")
        }
        .frame(maxWidth:.infinity,alignment:.leading).padding(14).background(Frost(radius:18))
    }

    var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark").font(.body.bold()).frame(width: 44, height: 44)
                .background(.white.opacity(0.09), in: Circle())
        }
        .buttonStyle(FloatPress()).accessibilityLabel("Закрыть помощника")
        .accessibilityIdentifier("assistant.close")
    }

    var compactCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Label("Помощник", systemImage: "waveform").font(.subheadline.bold()).foregroundStyle(Lagoon.ice)
                    .lineLimit(1)
                Spacer(minLength:0)
                Button { tap(.settings) } label: {
                    Image(systemName: "bubble.left.fill").frame(width: 44, height: 44)
                }.accessibilityLabel("Открыть чат помощника")
                closeButton
            }.padding(.horizontal, 12)
            messages.opacity(showText || reduced ? 1 : 0)
        }
        .foregroundStyle(.white).tint(Lagoon.ice)
        .onAppear {
            if !reduced { withAnimation(.easeOut(duration:0.14).delay(0.09)) { showText = true } }
        }
        .onDisappear { showText = false }
    }

    var messages: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let pointer, chat.history.isEmpty && !speech.busy {
                        AssistantReceipts(pointer:pointer,compact:compact)
                    }
                    if needsChoice && !speech.busy { accessNotice }
                    if chat.history.isEmpty && !compact && !speech.busy && !needsChoice {
                        Text("Чем помочь?").font(.title2.bold())
                        Text("Спроси про игру или найди настройку.").foregroundStyle(PanelLook.dim).font(.subheadline)
                        Text(access == .gemma ? "Ответ или план предложит Gemma. Изменения подтверждаешь ты." : "Без отправки запроса в облако.").font(.caption)
                    }
                    ForEach(chat.history) { line in
                        if let source = line.source {
                            Text(source).font(.caption2.bold()).foregroundStyle(Lagoon.ice)
                        }
                        Text(verbatim: line.text).textSelection(.enabled)
                            .padding(.horizontal, 14).padding(.vertical, 11)
                            .background(line.mine ? Color(red: 0.15, green: 0.30, blue: 0.70) : Color.white.opacity(0.09),
                                        in: RoundedRectangle(cornerRadius: 17))
                            .padding(line.mine ? .leading : .trailing, 22)
                            .frame(maxWidth: .infinity, alignment: line.mine ? .trailing : .leading)
                            .accessibilityLabel((line.mine ? "Ты. " : "Помощник. ") + line.text)
                        ForEach(line.links,id:\.self) { link in
                            Link(destination:link.url) { Label(link.rawValue,systemImage:"arrow.up.right.square").frame(minHeight:44) }
                        }
                    }
                    if let review, let adminModel, let proposedAccount {
                        AssistantAdminReview(intent:review,actor:proposedAccount,model:adminModel) { message in
                            self.review = nil
                            issue = message
                        }
                    }
                    if let proposal = chat.pending.proposal {
                        Text(chat.proposedByGemma ? "План Gemma · проверен лаунчером" : "Локально").font(.caption.bold()).foregroundStyle(Lagoon.ice)
                        confirmation(proposal)
                    }
                    if let retryLocal, access == .gemma {
                        Button("Перейти в локальный режим") {
                            guard draft.isEmpty else { issue = "Сохрани текущий черновик перед повтором."; return }
                            draft = retryLocal
                            chatMode = .local
                            issue = "Запрос возвращён в поле ввода. Отправь его для локального разбора."
                            if compact { tap(.settings) }
                        }.buttonStyle(.bordered)
                    }

                    status
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: review) { _,_ in reader.scrollTo("end",anchor:.bottom) }
            .onChange(of: chat.history.count) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: speech.partial) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: mood) { _, _ in reader.scrollTo("end", anchor: .bottom) }
        }
    }

    @ViewBuilder var status: some View {
        if compact && !draft.isEmpty && !speech.busy {
            Text(verbatim:draft)
            Button("Отправить эту фразу") { send(draft,forceConfirmation:true) }.disabled(needsChoice)
                .buttonStyle(.bordered).controlSize(.large)
        }
        if speech.speaking {
            Button { stopQuestionSpeech() } label: {
                Label("Остановить озвучку",systemImage:"speaker.slash").frame(minHeight:44)
            }.font(.footnote.bold())
        }
        if loading {
            HStack {
                ProgressView()
                Text("Готовлю ответ…")
                Spacer()
                Button("Стоп", action: interrupt).frame(minHeight: 44)
            }.font(.subheadline)
        }
        if speech.busy {
            if listeningForValue {
                HStack {
                    Label("Слушаю ответ на уточнение…",systemImage:"waveform").foregroundStyle(Lagoon.ice)
                    Button("Стоп",action:interrupt).frame(minHeight:44).accessibilityIdentifier("assistant.stopClarification")
                }.font(.subheadline)
            } else {
                Label(voiceLabel, systemImage: "waveform").foregroundStyle(Lagoon.ice).font(.subheadline)
            }
            if !speech.partial.isEmpty { Text(speech.partial) }
        }
        if let message = speech.status ?? issue {
            Label(message, systemImage: "exclamationmark.circle").font(.subheadline)
                .foregroundStyle(.orange).accessibilityIdentifier("assistant.issue")
        }
    }

    var voiceLabel: String {
        switch speech.phase {
        case .listening: return "Слушаю… Нажми ещё раз, чтобы закончить."
        case .finishing: return "Распознаю фразу…"
        default: return "Проверяю разрешения…"
        }
    }

    func confirmation(_ proposal: LauncherAssistantProposal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Подтверждение", systemImage: "checkmark.shield").foregroundStyle(Lagoon.ice).font(.subheadline)
            Text(proposal.summary).font(.headline)
                .task(id:proposal.id) {
                    guard proposal.action == .telegram || proposal.action == .neighborNews else { return }
                    do { try await Task.sleep(for:.seconds(45)) } catch { return }
                    guard chat.pending.proposal?.id == proposal.id else { return }
                    spoken = nil
                    speech.cancel()
                    chat.cancel()
                    issue = "Срок подтверждения истёк. Повтори запрос."
                }
            if proposal.action == .telegram || proposal.action == .neighborNews {
                Button(speech.busy ? "Закончить запись" : "Ответить голосом") {
                    if speech.busy { speech.finishCapture(); return }
                    spoken = .init(proposal:proposal.id,started:ProcessInfo.processInfo.systemUptime)
                    speech.begin()
                }.frame(minHeight:44)
                if proposal.action == .telegram {
                    Button("Нет, кнопка правее",action:redirectRight).frame(minHeight:44)
                }
            }
            let row = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            row {
                Button("Подтвердить") {
                    spoken = nil; speech.cancel()
                    if let action = chat.confirm(proposal.id) { execute(action) }
                }.buttonStyle(.borderedProminent).tint(Lagoon.blue).accessibilityIdentifier("assistant.confirm")
                Button("Отмена", role: .cancel) {
                    spoken = nil; speech.cancel()
                    chat.cancel()
                    issue = "Действие отменено."
                    react(.stopped)
                }.buttonStyle(.bordered).accessibilityIdentifier("assistant.decline")
            }.controlSize(.large)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Frost(radius: 18))
    }

    var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button { tap(.microphone) } label: {
                Image(systemName: speech.busy ? "stop.fill" : "mic.fill")
                    .frame(width: 44, height: 44)
                    .background(speech.busy ? Color.red.opacity(0.8) : Lagoon.blue.opacity(0.26), in: Circle())
            }
            .accessibilityLabel(speech.busy ? "Остановить голосовой ввод" : "Голосовой ввод")
            .accessibilityHint("Фразу можно проверить перед отправкой")
            .accessibilityIdentifier("assistant.mic").disabled(loading)
            TextField("Сообщение", text: $draft, axis: .vertical)
                .lineLimit(1...3).focused($focused)
                .padding(.horizontal, 13).frame(minHeight: 44)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
                .accessibilityIdentifier("assistant.input").disabled(speech.busy)
            Button { send(draft) } label: {
                Image(systemName: "arrow.up").font(.headline)
                    .frame(width: 44, height: 44).background(Lagoon.play, in: Circle())
            }
            .accessibilityLabel("Отправить текст").accessibilityIdentifier("assistant.send")
            .disabled(needsChoice || loading || speech.busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .buttonStyle(FloatPress()).padding(12)
        .background(.white.opacity(0.035))
    }
}

private struct AssistantReceipts: View {
    @ObservedObject var pointer: AssistantPointer
    let compact: Bool
    var body: some View {
        if !pointer.receipts.isEmpty {
            VStack(alignment:.leading,spacing:6) {
                Text("Последнее действие · Локально").font(.caption.bold()).foregroundStyle(Lagoon.ice)
                Text(pointer.receipts.suffix(compact ? 1 : 5).joined(separator:"\n"))
                    .font(.subheadline).fixedSize(horizontal:false,vertical:true)
            }
            .padding(12).background(Frost(radius:16))
        }
    }
}

struct AssistantModePicker: View {
    @Binding var mode: AssistantChatMode
    var body: some View {
        Picker("Режим помощника",selection:$mode) {
            Text("Нейросеть (Gemma)").tag(AssistantChatMode.gemma)
            Text("Локальный").tag(AssistantChatMode.local)
        }.pickerStyle(.segmented).accessibilityIdentifier("assistant.mode")
    }
}
