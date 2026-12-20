import SwiftUI

struct ChatRestorationList: View {
    @ObservedObject var model: LauncherChatModel
    let blocked: Bool
    @State private var messages: [ChatListedMessage] = []
    @State private var players: [ChatBlockedPlayer] = []
    @State private var busy = false
    @State private var more = false
    @State private var issue: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:12) {
                Text(blocked ? "Мои блокировки" : "Скрыто мной")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Text("Эти настройки меняют только твою ленту.").font(.footnote)
                if !blocked {
                    Text("Сообщения заблокированных игроков появятся здесь после разблокировки.")
                        .font(.footnote).foregroundStyle(Lagoon.ice)
                }
                ForEach(players) { player in
                    VStack(alignment:.leading) {
                        Text(verbatim:player.nickname)
                        Button("Разблокировать") {
                            Task {
                                await change {
                                    try await model.unblock(player.id)
                                    players.removeAll { $0.id == player.id }
                                }
                            }
                        }.launcherAction(.panorama)
                    }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Frost(radius:16))
                }
                ForEach(messages) { message in
                    VStack(alignment:.leading,spacing:8) {
                        ChatMessageDetail(message:message)
                        Button("Вернуть в ленту") {
                            Task {
                                await change {
                                    try await model.restore(message.id)
                                    messages.removeAll { $0.id == message.id }
                                }
                            }
                        }.launcherAction(.panorama)
                    }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Frost(radius:16))
                }
                if busy { ProgressView() }
                if let issue {
                    Text(issue).font(.footnote)
                    Button("Обновить список") { Task { await load(reset:true) } }.launcherAction(.panorama)
                } else if more {
                    Button("Показать ещё") { Task { await load(reset:false) } }.launcherAction(.panorama)
                } else if !busy && players.isEmpty && messages.isEmpty {
                    Text("Список пуст").font(.subheadline)
                }
            }
            .disabled(busy).padding(14).frame(maxWidth:620)
        }
        .background(Lagoon.night.opacity(0.86))
        .refreshable { await load(reset:true) }
        .task { await load(reset:true) }
    }

    private func change(_ operation:() async throws -> Void) async {
        guard !busy else { return }
        busy=true; issue=nil
        defer { busy=false }
        do { try await operation() }
        catch is CancellationError {} catch { issue=error.localizedDescription }
    }

    private func load(reset:Bool) async {
        await change {
            if blocked {
                let next=try await model.blocked(before:reset ? nil : players.last?.id)
                players=reset ? next : players+next
                more=next.count == 40
            } else {
                let next=try await model.hidden(before:reset ? nil : messages.last?.id)
                messages=reset ? next : messages+next
                more=next.count == 40
            }
        }
    }
}

private struct ChatMessageDetail: View {
    let message: ChatListedMessage
    var body: some View {
        Text(verbatim:message.nickname).font(.subheadline.bold()).foregroundStyle(Lagoon.ice)
        Text(verbatim:message.body).font(.body.weight(.regular)).fixedSize(horizontal:false,vertical:true)
        Text(message.created_at,format:.dateTime.day().month().hour().minute()).font(.caption)
    }
}
