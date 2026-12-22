import SwiftUI

struct LauncherAssistantSettingsView: View {
    var remoteAvailable: Bool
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
    @AppStorage("launcherAssistant.voiceClarification") private var voiceClarification = false
    @AppStorage("launcherAssistant.horizonPointer") private var horizonPointer = false
    @State private var preview: AssistantStyle?
    @AppStorage("launcherAssistant.linger") private var linger = false
    private var style: AssistantStyle { .saved(appearance, legacyGlow: legacyGlow) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                option("Помощник лаунчера", enabled ? "Включён · кнопка доступна в лаунчере" : "Выключен · можно выбрать оформление",
                       "sparkles", $enabled)
                chatAction
            }
            Card {
                PanelHeading(title:"Облик помощника",icon:"paintpalette")
                Text("Выбери персонажа. Коснись карточки для предпросмотра.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
                let columns = [GridItem(.adaptive(minimum:type.isAccessibilitySize ? 220 : 116),spacing:10)]
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(AssistantStyle.allCases, id: \.self) { item in card(item) }
                }
            }
            Card {
                PanelHeading(title: "Голос и ввод", icon: "hand.tap")
                mode(false, title: "Открыть чат", detail: "Написать вопрос или включить микрофон вручную.", icon: "bubble.left")
                mode(true, title: "Слушать на месте", detail: "Одна фраза и ответ рядом с кнопкой. После паузы запрос отправится автоматически.", icon: "waveform")
                option("Озвучивать ответы", "Русский голос iOS для ответов и вопросов.", "speaker.wave.2", $speak)
                if speak && inPlace {
                    option("Ответить голосом на уточнение", "После вопроса Gemma микрофон включится один раз на 8 секунд. Можно остановить в любой момент.", "mic.badge.plus", $voiceClarification)
                }
            }
            Card {
                PanelHeading(title:"Указатель и выполнение",icon:"cursorarrow")
                let row = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                row {
                    pointerStyle(false, "Классика")
                    pointerStyle(true, "Horizon")
                }
                option("Дольше показывать выбор", "Указатель задерживается на кнопке и выбранном пункте. Можно приостановить следующий шаг.", "eye", $linger)
                option("Простые действия без подтверждения",
                       "Настройка для локальных команд. В Gemma проверенные простые действия применяются сразу. Установка, отправка сообщений и запуск требуют подтверждения.",
                       "checkmark.shield", $skipSafe)
            }
            Card {
                PanelHeading(title:"Обработка запросов",icon:"cloud")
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
        }
        .tint(Lagoon.blue)
        .task(id: preview) {
            guard preview != nil else { return }
            do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
            preview = nil
        }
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
