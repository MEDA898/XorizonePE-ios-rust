import SwiftUI

struct LauncherAssistantSettingsView: View {
    var remoteAvailable = false
    @AppStorage("launcherAssistant.enabled") private var enabled = false
    @AppStorage("launcherAssistant.remoteEnabled") private var remoteEnabled = false
    @AppStorage("launcherAssistant.skipSafeConfirmation") private var skipSafeConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Помощник лаунчера", isOn: $enabled)
            Label("По умолчанию помощник работает локально. Голос включается только по нажатию на круг или микрофон. Текст можно проверить перед отправкой, а действия нужно подтверждать отдельно.", systemImage: "lock.shield")
                .font(.footnote)
                .foregroundStyle(.secondary)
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
    @AppStorage("launcherAssistant.circleX") private var circleX = 0.9
    @AppStorage("launcherAssistant.circleY") private var circleY = 0.77
    @Environment(\.scenePhase) private var scenePhase
    @State private var hint = false
    @State private var chat: Presentation?
    @State private var deferredNavigation: LauncherAssistantAction?
    @State private var resultText = ""
    @State private var showResult = false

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
                Button { chat = Presentation(startVoice: true) } label: {
                    Image(systemName: "sparkles")
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(.ultraThinMaterial))
                        .background(Circle().fill(.indigo.opacity(0.55)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.28)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Помощник лаунчера")
                .accessibilityHint("Открывает чат и включает голосовой ввод")
                .simultaneousGesture(DragGesture(minimumDistance: 12)
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        circleX = axisFraction(base.x + value.translation.width, length: box.width)
                        circleY = axisFraction(base.y + value.translation.height, length: box.height)
                    })
                .position(x: clamped(base.x + drag.width, length: box.width),
                          y: clamped(base.y + drag.height, length: box.height))
            }
        }
        .onAppear {
            if !hintSeen && !enabled { hint = true }
            presentExternalChatIfRequested()
        }
        .onChange(of: enabled) { _, value in
            if !value { deferredNavigation = nil; chat = nil }
        }
        .onChange(of: scenePhase) { _, value in
            if value == .background { deferredNavigation = nil; chat = nil }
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
        chat = Presentation(startVoice: false)
    }

    private func runDeferredNavigation() {
        guard let action = deferredNavigation else { return }
        deferredNavigation = nil
        guard enabled, scenePhase == .active else { return }
        Task { @MainActor in
            let response = await perform(action)
            let result = response.trimmingCharacters(in: .whitespacesAndNewlines)
            guard enabled, scenePhase == .active, !result.isEmpty else { return }
            if let notice { notice(result) }
            else { resultText = result; showResult = true }
        }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var speech = LauncherAssistantSpeech()
    @State private var pending = LauncherAssistantPending()
    @State private var history: [Line] = []
    @State private var draft = ""
    @State private var choices: [String] = []
    @State private var awaitingClarification = false
    @AppStorage("launcherAssistant.enabled") private var enabled = false
    @AppStorage("launcherAssistant.remoteEnabled") private var remoteEnabled = false
    @AppStorage("launcherAssistant.skipSafeConfirmation") private var skipSafeConfirmation = false
    @State private var resolveTask: Task<Void, Never>?
    @State private var requestID = UUID()
    @State private var resolving = false
    @State private var micPulse = false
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
        .onChange(of: speech.listening) { _, active in
            micPulse = false
            if active && !reduceMotion {
                withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                    micPulse = true
                }
            }
        }
    }

    private var conversation: some View {
        VStack(spacing: 10) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if history.isEmpty {
                            Label("Спроси про лаунчер или его настройки.", systemImage: "sparkles")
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
                    Image(systemName: speech.listening ? "stop.fill" : "mic.fill")
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(speech.listening ? Color.red : Color.indigo.opacity(0.18)))
                        .overlay(Circle().stroke(Color.red, lineWidth: 2)
                            .scaleEffect(micPulse ? 1.27 : 1)
                            .opacity(speech.listening ? (micPulse ? 0.25 : 0.85) : 0)
                            .allowsHitTesting(false))
                }
                .buttonStyle(.plain)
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

    private static func safeProposal(_ action: LauncherAssistantAction) -> LauncherAssistantProposal? {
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
