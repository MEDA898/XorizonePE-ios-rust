import SwiftUI

struct LauncherAssistantSettingsView: View {
    var remoteAvailable: Bool
    var quota: AssistantCloudQuota? = nil
    @Environment(\.openAssistantText) private var openChat
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("launcherAssistant.enabled") private var enabled = false
    @AppStorage("launcherAssistant.remoteEnabled") private var consent = false
    @AppStorage(AssistantChatMode.key) private var chatMode:AssistantChatMode = .gemma
    @AppStorage("launcherAssistant.listenInPlace") private var inPlace = false
    @AppStorage("launcherAssistant.glowStyle") private var legacyGlow = false
    @AppStorage("launcherAssistant.style") private var appearance = ""
    @AppStorage("launcherAssistant.skipSafeConfirmation") private var skipSafe = false
    @AppStorage("launcherAssistant.speakAnswers") private var speak = false
    @AppStorage("launcherAssistant.horizonPointer") private var horizonPointer = false
    @State private var preview: AssistantStyle?
    @State private var fetchedQuota: AssistantCloudQuota?
    @State private var noLocalCap = false
    @State private var quotaError: AssistantQuotaProblem?
    @State private var refreshing = false
    @State private var active = UIApplication.shared.applicationState == .active
    @State private var refreshID = UUID()
    private var canFetch: Bool { enabled && active && chatMode.access(consent:consent,available:remoteAvailable) == .gemma }
    private var quotaHint: String? {
        if !enabled { return "Включите помощника лаунчера." }
        if chatMode == .local { return "Локальный режим. Запросы в облако отключены." }
        if !remoteAvailable { return AssistantQuotaProblem.unavailable.rawValue }
        if !consent { return "Включите ответы через Cloudflare." }
        if !active { return "Обновление приостановлено." }
        if refreshing { return "Обновляю данные…" }
        if quotaError == .connection { return "Не удалось обновить статус Cloudflare. Это не признак исчерпанной квоты." }
        return quotaError?.rawValue
    }
    private var style: AssistantStyle { .saved(appearance, legacyGlow: legacyGlow) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                option("Помощник лаунчера", enabled ? "Включён · кнопка доступна в лаунчере" : "Выключен · можно выбрать оформление",
                       "sparkles", $enabled)
                let columns = [GridItem(.adaptive(minimum:type.isAccessibilitySize ? 220 : 116),spacing:10)]
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(AssistantStyle.allCases, id: \.self) { item in card(item) }
                }
                chatAction
            }
            Card {
                PanelHeading(title: "Нажатие на кружок", icon: "hand.tap")
                mode(false, title: "Открыть чат", detail: "Написать вопрос или включить микрофон вручную.", icon: "bubble.left")
                mode(true, title: "Слушать на месте", detail: "Одна фраза и ответ рядом с кнопкой. После паузы запрос отправится автоматически.", icon: "waveform")
                Divider()
                Text("Указатель действий").font(.headline)
                let row = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                row {
                    pointerStyle(false, "Классика")
                    pointerStyle(true, "Horizon")
                }
                option("Простые действия без подтверждения",
                       "Настройка для локальных команд. В Gemma проверенные простые действия применяются сразу. Установка, отправка сообщений и запуск требуют подтверждения.",
                       "checkmark.shield", $skipSafe)
            }
            Card {
                PanelHeading(title: "Голос и облако", icon: "waveform")
                option("Озвучивать ответы", "Русский голос iOS. Микрофон работает только после нажатия.", "speaker.wave.2", $speak)
                Divider()
                Text("Режим помощника").font(.headline)
                AssistantModePicker(mode:$chatMode)
                if chatMode == .gemma {
                    option("Ответы через Cloudflare",
                           remoteAvailable ? "Разрешить отправку слов запроса в Gemma. Ники, тексты сообщений, файлы и данные входа остаются на устройстве." : "Сервер не настроен. Выбери локальный режим.",
                           "cloud", $consent)
                        .disabled(!remoteAvailable && !consent)
                } else {
                    Text("Вопросы и команды обрабатываются на устройстве. Обращений к Gemma и проверок квоты нет.")
                        .font(.caption).foregroundStyle(PanelLook.dim)
                }
            }
            TimelineView(.periodic(from:.now,by:15)) { context in
                quotaCard(canFetch && !noLocalCap ? (fetchedQuota ?? quota) : nil,at:context.date)
            }
        }
        .tint(Lagoon.blue)
        .onAppear { active = UIApplication.shared.applicationState == .active }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)) { _ in active = false }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)) { _ in active = true }
        .task(id:canFetch ? refreshID : nil) {
            guard canFetch else {
                refreshing = false
                quotaError = nil
                fetchedQuota = nil
                noLocalCap = false
                return
            }
            while !Task.isCancelled {
                refreshing = true
                let result = await LauncherAssistantCloud.fetchQuota()
                guard !Task.isCancelled, canFetch else { return }
                refreshing = false
                switch result {
                case .success(.noLocalCap):
                    noLocalCap = true
                    fetchedQuota = nil
                    quotaError = nil
                case .success(.snapshot(let snapshot)):
                    noLocalCap = false
                    fetchedQuota = snapshot
                    quotaError = nil
                case .failure(let reason):
                    quotaError = reason
                    if reason != .connection {
                        noLocalCap = false
                        fetchedQuota = nil
                    }
                }
                do { try await Task.sleep(for:.seconds(60)) } catch { return }
            }
        }
        .task(id: preview) {
            guard preview != nil else { return }
            do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
            preview = nil
        }
    }

    private func quotaCard(_ quota: AssistantCloudQuota?, at now: Date) -> some View {
        let amount = quota?.balance(at:now)
        return VStack(alignment:.leading,spacing:8) {
            PanelHeading(title:"Статус облачных ответов",icon:"gauge.with.dots.needle.67percent")
            if !enabled || chatMode == .local || !consent || !remoteAvailable {
                Text("Облачные ответы не включены").font(.subheadline.bold())
                    .accessibilityIdentifier("assistant.quota.unavailable")
            } else if noLocalCap && canFetch {
                Text("У Horizon PE нет дневного лимита").font(.subheadline.bold())
                    .accessibilityIdentifier("assistant.quota.noLocalCap")
                Text("Cloudflare не сообщает остаток своей квоты. Ограничение частоты запросов действует.")
                    .font(.caption).foregroundStyle(PanelLook.dim)
            } else if let amount, let quota {
                Text("За сутки · общий лимит Horizon PE").font(.caption).foregroundStyle(PanelLook.dim)
                Text("Осталось " + amount.formatted() + " из " + quota.total.formatted() + " " + quota.unitLabel)
                    .font(.subheadline.bold()).monospacedDigit()
                if quota.approximate == true { Text("Приблизительные данные").font(.caption).foregroundStyle(Lagoon.ice) }
            } else {
                Text("Статус квоты неизвестен").font(.subheadline.bold())
                    .accessibilityIdentifier("assistant.quota.unavailable")
                if let quota, quota.stale == true || now >= quota.resetAt {
                    Text("Последнее измерение устарело").font(.caption).foregroundStyle(.orange)
                }
            }
            if let quotaHint { Text(quotaHint).font(.caption).foregroundStyle(PanelLook.dim) }
            if let quota, amount != nil, quotaError != nil || now.timeIntervalSince(quota.measuredAt) > 120 {
                Text("Последнее известное значение · может быть устаревшим").font(.caption).foregroundStyle(.orange)
            }
            GeometryReader { geo in
                Capsule().fill(Color.white.opacity(0.13))
                    .overlay(alignment:.leading) {
                        if let amount, let quota {
                            Capsule().fill(LinearGradient(colors:[Lagoon.blue,.cyan],startPoint:.leading,endPoint:.trailing))
                                .frame(width:geo.size.width * CGFloat(amount / quota.total))
                        }
                    }
            }.frame(height:amount == nil ? 0 : 7).accessibilityHidden(true)
            if amount != nil, let quota {
                Text("Сброс по местному времени · " + quota.resetAt.formatted(date:.abbreviated,time:.shortened))
                    .font(.footnote)
                Text("Измерено · " + quota.measuredAt.formatted(date:.abbreviated,time:.shortened))
                    .font(.caption).foregroundStyle(PanelLook.dim)
            } else if !noLocalCap || !canFetch {
                Text("Локальные команды доступны без облака.").font(.footnote).foregroundStyle(Lagoon.ice)
            }
            Button { refreshID = UUID() } label: {
                Label("Обновить",systemImage:"arrow.clockwise").font(.subheadline.bold()).frame(minHeight:44)
            }
            .disabled(!canFetch || refreshing)
            .accessibilityIdentifier("assistant.quota.refresh")
        }
        .padding(15).background(Frost(radius:18))
        .accessibilityElement(children:.contain)
    }

    private func pointerStyle(_ horizon: Bool, _ title: String) -> some View {
        Button { horizonPointer = horizon } label: {
            VStack {
                AssistantArrow(horizon:horizon).fill(horizon ? Color.cyan : .white)
                    .overlay(AssistantArrow(horizon:horizon).stroke(.black,lineWidth:2))
                    .frame(width:26,height:26)
                Text(title).font(.subheadline)
            }.padding(12).frame(maxWidth:.infinity)
                .background(Frost(radius:14,selected:horizonPointer == horizon))
                .contentShape(Rectangle())
        }.buttonStyle(FloatPress()).accessibilityAddTraits(horizonPointer == horizon ? .isSelected : [])
    }

    private func option(_ title: String, _ detail: String, _ icon: String, _ binding: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: binding) { Label(title, systemImage: icon).font(.headline) }
            Text(detail).font(.footnote).foregroundStyle(PanelLook.dim).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chooseStyle(_ item:AssistantStyle) {
        appearance = item.rawValue
        preview = item
    }

    private func card(_ item: AssistantStyle) -> some View {
        let selected = item == style
        return Button { chooseStyle(item) } label: {
            VStack(spacing: 10) {
                AssistantIcon(style: item, mood: preview == item ? .message : .idle, size: 58)
                Text(item.title).font(.subheadline.bold()).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(minHeight: 40)
            }
            .padding(.horizontal, 6).padding(.vertical, 12).frame(maxWidth: .infinity)
            .background(Frost(radius: 18, selected: selected))
            .overlay(alignment: .topTrailing) {
                if selected { Image(systemName: "checkmark.circle.fill").padding(7).foregroundStyle(Lagoon.ice) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(FloatPress())
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Предпросмотр без микрофона")
        .assistantEndpoint(.appearance(item)) { action in
            guard enabled, action == .appearance(item) else { return "Оформление недоступно." }
            chooseStyle(item)
            return style == item ? nil : "Не удалось сохранить оформление."
        }
        .accessibilityIdentifier("assistant.appearance." + item.rawValue)
    }

    private func mode(_ voice: Bool, title: String, detail: String, icon: String) -> some View {
        Button { inPlace = voice } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 26).foregroundStyle(Lagoon.ice)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(detail).font(.footnote).foregroundStyle(.white.opacity(0.82))
                }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: inPlace == voice ? "checkmark.circle.fill" : "circle")
            }
            .padding(12).background(Frost(radius: 16, selected: inPlace == voice))
            .contentShape(Rectangle())
        }.buttonStyle(FloatPress()).accessibilityAddTraits(inPlace == voice ? .isSelected : [])
            .accessibilityIdentifier(voice ? "assistant.mode.voice" : "assistant.mode.text")
    }

    private var chatAction: some View {
        Button { openChat?() } label: {
            HStack(spacing: 12) {
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.title2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Открыть чат помощника").font(.headline)
                    Text(enabled ? "Текстовый ввод · без микрофона" : "Сначала включи помощника").font(.caption)
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline.bold())
            }
            .foregroundStyle(.white).padding(15)
            .background(enabled ? Lagoon.play : Lagoon.inactive, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Lagoon.edge))
            .contentShape(Rectangle())
        }.buttonStyle(FloatPress()).disabled(!enabled || openChat == nil)
            .accessibilityIdentifier("assistant.openChat")
    }
}
