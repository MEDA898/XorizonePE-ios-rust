import SwiftUI

struct LauncherAssistantSettingsView: View {
    var remoteAvailable = false
    @Environment(\.dynamicTypeSize) private var assistantTypeSize
    @AppStorage("launcherAssistant.enabled") private var enabled = false
    @AppStorage("launcherAssistant.remoteEnabled") private var remoteEnabled = false
    @AppStorage("launcherAssistant.listenInPlace") private var listenInPlace = false
    @AppStorage("launcherAssistant.glowStyle") private var glowStyle = false
    @AppStorage("launcherAssistant.skipSafeConfirmation") private var skipSafeConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Помощник лаунчера", isOn: $enabled)
            Label("По умолчанию помощник работает локально. Голос включается только по нажатию на круг или микрофон. Текст можно проверить перед отправкой, а действия нужно подтверждать отдельно.", systemImage: "lock.shield")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("Вид круга").font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: assistantTypeSize.isAccessibilitySize ? 190 : 136),
                                             spacing: 10)], spacing: 10) {
                appearanceCard("Стеклянная звезда", glow: false)
                appearanceCard("Светящийся круг", glow: true)
            }
            Picker("По нажатию на круг", selection: $listenInPlace) {
                Text("Открыть чат").tag(false)
                Text("Слушать на месте").tag(true)
            }
            .disabled(!enabled)
            Toggle("Простые действия без подтверждения", isOn: $skipSafeConfirmation)
                .disabled(!enabled)
            Text(skipSafeConfirmation
                ? "Точный локальный запрос может сразу открыть раздел или изменить гироскоп либо масштаб рендера. Для облачных действий, личных сообщений и админ-команд подтверждение обязательно."
                : "Всегда спрашивать: помощник показывает действие перед выполнением.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("Ответы через Cloudflare", isOn: Binding(
                get: { remoteAvailable && remoteEnabled },
                set: { if remoteAvailable && enabled { remoteEnabled = $0 } }
            ))
            .disabled(!enabled || !remoteAvailable)
            if !remoteAvailable {
                Text("Облачный режим недоступен: сервер ответов не настроен.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("При включении Cloudflare получает только разрешённые текстовые запросы. Данные входа, звук с микрофона, личные сообщения и админ-команды не отправляются. Без сети доступны локальные ответы.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
    }

    private func appearanceCard(_ title: String, glow: Bool) -> some View {
        let selected = glowStyle == glow
        let shape = RoundedRectangle(cornerRadius: 16)
        return Button {
            glowStyle = glow
        } label: {
            VStack(spacing: 8) {
                AssistantCircleIcon(glow: glow, size: 52, listening: false, symbol: nil)
                    .accessibilityHidden(true)
                    .padding(.top, 4)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 105)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(.primary)
            .background(.regularMaterial, in: shape)
            .overlay {
                shape.strokeBorder(selected ? Color.cyan : Color.secondary.opacity(0.35),
                                   lineWidth: selected ? 2 : 1)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.cyan)
                        .padding(8)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(.interaction, shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(glow ? "assistant.appearance.glow" : "assistant.appearance.star")
    }
}

@MainActor
struct LauncherAssistantOverlay: View {
    let openSettings: () -> Void
    let perform: (LauncherAssistantAction) async -> String
    @Binding var externalOpenChat: Bool
    var notice: ((String) -> Void)?
    var resolve: ((String) async -> LauncherAssistantReply?)?

    init(openSettings: @escaping () -> Void,
         perform: @escaping (LauncherAssistantAction) async -> String,
         externalOpenChat: Binding<Bool> = .constant(false),
         notice: ((String) -> Void)? = nil,
         resolve: ((String) async -> LauncherAssistantReply?)? = nil) {
        self.openSettings = openSettings
        self.perform = perform
        _externalOpenChat = externalOpenChat
        self.notice = notice
        self.resolve = resolve
    }

    @AppStorage("launcherAssistant.enabled") private var enabled = false
    @AppStorage("launcherAssistant.hintSeen") private var hintSeen = false
    @AppStorage("launcherAssistant.listenInPlace") private var listenInPlace = false
    @AppStorage("launcherAssistant.skipSafeConfirmation") private var skipSafeConfirmation = false
    @AppStorage("launcherAssistant.glowStyle") private var glowStyle = false
    @AppStorage("launcherAssistant.circleX") private var circleX = 0.9
    @AppStorage("launcherAssistant.circleY") private var circleY = 0.77
    @Environment(\.scenePhase) private var scenePhase
    @State private var hint = false
    @State private var chat: Presentation?
    @State private var deferredNavigation: LauncherAssistantAction?
    @State private var resultText = ""
    @State private var showResult = false
    @StateObject private var compactSpeech = LauncherAssistantSpeech()
    @State private var compactPending = LauncherAssistantPending()
    @State private var compactFeedback: String?
    @State private var compactIntent = false

    private struct Presentation: Identifiable {
        let id = UUID()
        let startVoice: Bool
    }
    @GestureState private var drag = CGSize.zero

    var body: some View {
        GeometryReader { geometry in
            if enabled {
                let box = geometry.size
                let base = CGPoint(x: axisPoint(circleX, length: box.width),
                                   y: axisPoint(circleY, length: box.height))
                Button(action: circleTapped) {
                    AssistantCircleIcon(glow: glowStyle, size: 52, listening: compactSpeech.listening,
                                        symbol: compactIntent ? "stop.fill" : nil)
                }
                .buttonStyle(AssistantOrbPress())
                .accessibilityLabel("Помощник лаунчера")
                .accessibilityHint(compactIntent ? "Останавливает голосовой ввод" :
                                   (listenInPlace ? "Слушает на месте" : "Открывает чат и включает голосовой ввод"))
                .simultaneousGesture(DragGesture(minimumDistance: 12)
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        circleX = axisFraction(base.x + value.translation.width, length: box.width)
                        circleY = axisFraction(base.y + value.translation.height, length: box.height)
                    })
                .position(x: clamped(base.x + drag.width, length: box.width),
                          y: clamped(base.y + drag.height, length: box.height))
                if compactPending.proposal != nil || compactFeedback != nil {
                    compactCard
                        .frame(maxWidth: min(390, max(0, box.width - 24)))
                        .position(x: box.width / 2, y: box.height / 2)
                }
            }
        }
        .onAppear {
            if !hintSeen && !enabled { hint = true }
            compactSpeech.finalTranscription = handleCompactTranscript
            compactSpeech.transcription = { _ in
                guard compactIntent else { return }
                compactIntent = false
                compactFeedback = "Речь распознана не полностью. Повтори или открой чат."
            }
            presentExternalChatIfRequested()
        }
        .onDisappear {
            clearCompact()
            compactSpeech.finalTranscription = nil
            compactSpeech.transcription = nil
        }
        .onChange(of: listenInPlace) { _, _ in clearCompact() }
        .onChange(of: compactSpeech.status) { _, status in
            guard compactIntent, let status else { return }
            compactIntent = false
            compactFeedback = status
        }
        .onChange(of: enabled) { _, value in
            if !value { deferredNavigation = nil; chat = nil; clearCompact() }
        }
        .onChange(of: scenePhase) { _, value in
            if value == .background { deferredNavigation = nil; chat = nil; clearCompact() }
            else if value != .active {
                compactPending.cancel()
                compactFeedback = nil
                if compactSpeech.listening { clearCompact() }
            }
        }
        .onChange(of: externalOpenChat) { _, _ in presentExternalChatIfRequested() }
        .alert("Помощник Horizon PE", isPresented: $hint) {
            Button("Настройки") { hintSeen = true; openSettings() }
            Button("Не сейчас", role: .cancel) { hintSeen = true }
        } message: {
            Text("По желанию включи локального помощника для подсказок и настроек лаунчера.")
        }
        .sheet(item: $chat, onDismiss: runDeferredNavigation) { presentation in
            LauncherAssistantChat(startVoice: presentation.startVoice, resolve: resolve) { action in
                deferredNavigation = action
                chat = nil
            }
        }
        .background {
            Color.clear.alert("Помощник Horizon PE", isPresented: $showResult) {
                Button("ОК", role: .cancel) {}
            } message: { Text(resultText) }
        }
    }

    private func presentExternalChatIfRequested() {
        guard externalOpenChat else { return }
        externalOpenChat = false
        guard enabled, chat == nil, scenePhase == .active else { return }
        clearCompact()
        chat = Presentation(startVoice: false)
    }

    private func runDeferredNavigation() {
        guard let action = deferredNavigation else { return }
        deferredNavigation = nil
        performWhileActive(action)
    }

    private func performWhileActive(_ action: LauncherAssistantAction) {
        guard enabled, scenePhase == .active else { return }
        Task { @MainActor in
            guard enabled, scenePhase == .active else { return }
            let response = await perform(action)
            let result = response.trimmingCharacters(in: .whitespacesAndNewlines)
            guard enabled, scenePhase == .active, !result.isEmpty else { return }
            if let notice { notice(result) }
            else { resultText = result; showResult = true }
        }
    }

    private func circleTapped() {
        guard enabled, scenePhase == .active else { return }
        guard listenInPlace else {
            clearCompact()
            chat = Presentation(startVoice: true)
            return
        }
        if compactSpeech.listening {
            compactSpeech.finishCapture()
        } else if compactSpeech.requesting {
            clearCompact()
        } else {
            clearCompact()
            compactIntent = true
            compactSpeech.toggle()
            // The same unsupported/denied status can be produced on consecutive taps.
            if let status = compactSpeech.status {
                compactIntent = false
                compactFeedback = status
            }
        }
    }

    private func handleCompactTranscript(_ text: String) {
        guard compactIntent, enabled, listenInPlace, scenePhase == .active else {
            clearCompact()
            return
        }
        compactIntent = false
        // This entry point stays local even if Cloudflare is enabled in the chat.
        let reply = LauncherAssistantCore.resolve(text)
        switch reply {
        case .propose(let proposal):
            if skipSafeConfirmation, LauncherAssistantChat.safeProposal(proposal.action) != nil {
                clearCompact()
                performWhileActive(proposal.action)
            } else {
                compactPending = LauncherAssistantPending(proposal: proposal)
            }
        case .answer(let reply), .clarify(let reply, _):
            compactFeedback = reply
        }
    }

    private func clearCompact() {
        compactIntent = false
        compactSpeech.cancel()
        compactPending.cancel()
        compactFeedback = nil
    }

    private var compactCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let proposal = compactPending.proposal {
                Text(proposal.summary).font(.headline)
                Button("Подтвердить") {
                    guard enabled, listenInPlace, scenePhase == .active,
                          let action = compactPending.confirm(proposal.id) else { return }
                    clearCompact()
                    performWhileActive(action)
                }.buttonStyle(.borderedProminent)
                Button("Отмена", role: .cancel, action: clearCompact).buttonStyle(.bordered)
            } else if let compactFeedback {
                Text(compactFeedback).font(.callout)
                Button("Открыть чат") {
                    clearCompact()
                    chat = Presentation(startVoice: false)
                }.buttonStyle(.borderedProminent)
                Button("Закрыть", role: .cancel, action: clearCompact).buttonStyle(.bordered)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func clamped(_ value: CGFloat, length: CGFloat) -> CGFloat {
        let inset = min(32, length / 2)
        return min(max(value, inset), length - inset)
    }

    private func axisPoint(_ stored: Double, length: CGFloat) -> CGFloat {
        clamped(CGFloat(stored) * length, length: length)
    }

    private func axisFraction(_ value: CGFloat, length: CGFloat) -> Double {
        length > 0 ? Double(clamped(value, length: length) / length) : 0.5
    }
}

@MainActor
private struct LauncherAssistantChat: View {
    let startVoice: Bool
    let resolve: ((String) async -> LauncherAssistantReply?)?
    let navigateAfterDismissal: (LauncherAssistantAction) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var speech = LauncherAssistantSpeech()
    @State private var pending = LauncherAssistantPending()
    @State private var history: [Line] = []
    @State private var draft = ""
    @AppStorage("launcherAssistant.glowStyle") private var glowStyle = false
    @State private var choices: [String] = []
    @State private var awaitingClarification = false
    @AppStorage("launcherAssistant.enabled") private var enabled = false
    @AppStorage("launcherAssistant.remoteEnabled") private var remoteEnabled = false
    @AppStorage("launcherAssistant.skipSafeConfirmation") private var skipSafeConfirmation = false
    @State private var resolveTask: Task<Void, Never>?
    @State private var requestID = UUID()
    @State private var resolving = false
    @State private var consumedVoiceIntent = false

    private struct Line: Identifiable {
        let id = UUID()
        let text: String
        let mine: Bool
    }

    var body: some View {
        NavigationStack {
            Group {
                if let proposal = pending.proposal {
                    confirmation(proposal)
                } else {
                    conversation
                }
            }
            .background {
                LinearGradient(colors: [.indigo.opacity(0.22), Color(uiColor: .systemBackground)],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                   .ignoresSafeArea()
            }
            .navigationTitle(pending.proposal == nil ? "Помощник" : "Подтверждение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { stop(); dismiss() }
                }
            }
        }
        .onAppear {
            speech.transcription = { text in
                draft += draft.isEmpty ? text : " " + text
            }
            if startVoice && !consumedVoiceIntent {
                consumedVoiceIntent = true
                speech.toggle()
            }
        }
        .onDisappear { stop(); speech.transcription = nil }
        .onChange(of: scenePhase) { _, phase in if phase == .background || (phase == .inactive && speech.listening) { stop() }
            else if phase != .active { cancelResolution() } }
        .onChange(of: enabled) { _, value in if !value { stop() } }
        .onChange(of: remoteEnabled) { _, value in if !value { cancelResolution() } }
    }

    private var conversation: some View {
        VStack(spacing: 10) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if history.isEmpty {
                            Label("Спроси про лаунчер или его настройки.", systemImage: "waveform.circle")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(history) { line in
                            Text(line.text)
                                .textSelection(.enabled)
                                .padding(11)
                                .background(line.mine ? Color.indigo.opacity(0.24) : Color.gray.opacity(0.14),
                                            in: RoundedRectangle(cornerRadius: 16))
                                .frame(maxWidth: .infinity, alignment: line.mine ? .trailing : .leading)
                                .id(line.id)
                        }
                        ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in
                            Button(choice) {
                                draft = choice
                                send(fromClarification: true)
                            }
                            .buttonStyle(.bordered)
                            .disabled(resolving)
                        }
                        if resolving { ProgressView("Готовлю ответ…") }
                    }
                    .padding()
                }
                .onChange(of: history.count) { _, _ in
                    if let id = history.last?.id { reader.scrollTo(id, anchor: .bottom) }
                }
            }
            if speech.listening || speech.requesting {
                Text(speech.listening ? "Слушаю. Нажми ещё раз, чтобы остановить." : "Проверяю разрешения…")
                    .font(.caption)
            } else if let status = speech.status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Button { speech.toggle() } label: {
                    AssistantCircleIcon(glow: glowStyle, size: 44, listening: speech.listening,
                                        symbol: speech.listening || speech.requesting ? "stop.fill" : "mic.fill")
                        .frame(width: 52, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AssistantOrbPress())
                .accessibilityLabel(speech.listening || speech.requesting ? "Остановить голосовой ввод" : "Голосовой ввод")
                .disabled(resolving)
                TextField("Написать помощнику", text: $draft, axis: .vertical)
                    .lineLimit(1...3)
                    .padding(10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                Button { send() } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 27))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Отправить текст")
                .disabled(resolving || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding([.horizontal, .bottom])
        }
    }

    private func confirmation(_ proposal: LauncherAssistantProposal) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.shield").font(.largeTitle).accessibilityHidden(true)
            Text(proposal.summary).font(.headline).multilineTextAlignment(.center)
            Button("Подтвердить") {
                guard !resolving, let action = pending.confirm(proposal.id) else { return }
                stop()
                navigateAfterDismissal(action)
            }
            .buttonStyle(.borderedProminent)
            Button("Отмена", role: .cancel) { pending.cancel() }
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func send(fromClarification: Bool = false) {
        guard !resolving, pending.proposal == nil else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        speech.cancel()
        let isClarification = fromClarification || awaitingClarification
        draft = ""
        choices = []
        awaitingClarification = false
        history.append(Line(text: text, mine: true))
        let local = LauncherAssistantCore.resolve(text)
        if case .propose(let proposal) = local {
            if enabled, scenePhase == .active, skipSafeConfirmation, !isClarification,
               Self.safeProposal(proposal.action) != nil {
                stop()
                navigateAfterDismissal(proposal.action)
            } else {
                show(local)
            }
            return
        }
        guard enabled, remoteEnabled, scenePhase == .active, let resolve else {
            show(local)
            return
        }
        let id = UUID()
        requestID = id
        resolving = true
        resolveTask = Task { @MainActor in
            guard enabled, remoteEnabled, scenePhase == .active, !Task.isCancelled, requestID == id else { return }
            let response = await resolve(text)
            guard enabled, remoteEnabled, scenePhase == .active, !Task.isCancelled, requestID == id else { return }
            resolving = false
            resolveTask = nil
            switch response {
            case .some(.propose(let proposal)):
                show(Self.safeProposal(proposal.action).map(LauncherAssistantReply.propose) ?? local)
            case .some(.answer(let text)):
                show(.answer(text))
            case .some(.clarify(let text, _)):
                show(.clarify(text, []))
            case nil:
                show(local)
            }
        }
    }

    fileprivate static func safeProposal(_ action: LauncherAssistantAction) -> LauncherAssistantProposal? {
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

    private func show(_ reply: LauncherAssistantReply) {
        switch reply {
        case .answer(let reply):
            history.append(Line(text: reply, mine: false))
        case .clarify(let reply, let suggestions):
            history.append(Line(text: reply, mine: false))
            choices = suggestions
            awaitingClarification = true
        case .propose(let proposal):
            pending = LauncherAssistantPending(proposal: proposal)
        }
    }

    private func cancelResolution() {
        requestID = UUID()
        resolveTask?.cancel()
        resolveTask = nil
        resolving = false
    }

    private func stop() {
        cancelResolution()
        speech.cancel()
        pending.cancel()
    }
}

private struct AssistantOrbPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .brightness(configuration.isPressed ? 0.13 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

private struct AssistantVoiceOrb: View {
    let size: CGFloat
    var listening = false
    var symbol: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    private let teal = Color(red: 0.03, green: 0.92, blue: 0.86)
    private let azure = Color(red: 0.22, green: 0.37, blue: 1.0)
    private let crimson = Color(red: 0.91, green: 0.08, blue: 0.42)

    var body: some View {
        ZStack {
            Circle()
                .fill(teal.opacity(0.55))
                .blur(radius: 3)
                .scaleEffect(pulsing ? 1.20 : 1.04)
                .opacity(listening ? (pulsing ? 0.22 : 0.64) : 0.20)
            ZStack {
                Circle().fill(Color(red: 0.035, green: 0.027, blue: 0.16))
                bloom(crimson, width: 0.84, height: 0.48,
                      rotation: -42, x: -0.10, y: 0.09)
                bloom(azure, width: 0.92, height: 0.48,
                      rotation: 38, x: 0.11, y: -0.06)
                bloom(teal, width: 0.88, height: 0.34,
                      rotation: -29, x: 0.05, y: 0.15)
                    .rotationEffect(.degrees(pulsing ? 27 : 0))
                bloom(.white.opacity(0.58), width: 0.60, height: 0.10,
                      rotation: -39, x: 0.01, y: 0.10)
                Circle().fill(RadialGradient(colors: [.white.opacity(0.46), .clear],
                                             center: .init(x: 0.29, y: 0.19),
                                             startRadius: 0, endRadius: size * 0.40))
                Circle().strokeBorder(LinearGradient(
                    colors: [.white.opacity(0.80), .white.opacity(0.12), teal.opacity(0.60)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
            }
            .clipShape(Circle())
            .scaleEffect(pulsing ? 1.035 : 1.0)
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.28, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.80), radius: 2)
            }
        }
        .frame(width: size, height: size)
        .onChange(of: listening, initial: true) { _, _ in updatePulse() }
        .onChange(of: reduceMotion) { _, _ in updatePulse() }
    }

    private func bloom(_ color: Color, width: CGFloat, height: CGFloat,
                       rotation: Double, x: CGFloat, y: CGFloat) -> some View {
        Ellipse()
            .fill(color)
            .frame(width: size * width, height: size * height)
            .rotationEffect(.degrees(rotation))
            .blur(radius: size * 0.095)
            .offset(x: size * x, y: size * y)
            .blendMode(.screen)
    }

    private func updatePulse() {
        if listening && !reduceMotion {
            withAnimation(.easeInOut(duration: 0.65).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { pulsing = false }
        }
    }
}

private struct AssistantCircleIcon: View {
    let glow: Bool
    let size: CGFloat
    let listening: Bool
    let symbol: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        if glow {
            AssistantVoiceOrb(size: size, listening: listening, symbol: symbol)
        } else {
            Image(systemName: symbol ?? "sparkles")
                .font(.system(size: size == 52 ? 23 : 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(.ultraThinMaterial))
                .background(Circle().fill(.indigo.opacity(0.55)))
                .overlay(Circle().strokeBorder(.white.opacity(0.28)))
                .overlay {
                    Circle().strokeBorder(.cyan, lineWidth: 2)
                        .scaleEffect(pulse ? 1.15 : 1)
                        .opacity(listening ? (pulse ? 0.26 : 0.9) : 0)
                        .allowsHitTesting(false)
                }
                .onChange(of: listening, initial: true) { _, _ in updatePulse() }
                .onChange(of: reduceMotion) { _, _ in updatePulse() }
        }
    }

    private func updatePulse() {
        if listening && !reduceMotion {
            withAnimation(.easeInOut(duration: 0.68).repeatForever(autoreverses: true)) { pulse = true }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { pulse = false }
        }
    }
}
