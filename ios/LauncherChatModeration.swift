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
                Text(blocked ? "Заблокированные игроки" : "Скрытые сообщения")
                    .font(.headline).accessibilityAddTraits(.isHeader)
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

/// Standalone launcher control. The Panorama header may supply its own button and use the panel directly.
struct LauncherChatAdminButton: View {
    @ObservedObject var model: LauncherChatModel
    @State private var open = false
    var body: some View {
        if model.canModerate {
            Button { open=true } label: {
                Image(systemName:"shield.lefthalf.filled").font(.title3.weight(.medium))
                    .frame(width:44,height:44).floatingBar()
            }
            .accessibilityLabel("Админ-панель")
            .accessibilityIdentifier("launcher-chat-admin")
            .sheet(isPresented:$open) { LauncherChatAdminPanel(model:model) }
        }
    }
}

struct LauncherChatAdminPanel: View {
    @ObservedObject var model: LauncherChatModel
    @Environment(\.dismiss) private var dismiss
    @State private var stats: ChatAdminQueue?
    @State private var reports: [ChatListedMessage] = []
    @State private var selected: ChatListedMessage?
    @State private var busy = false
    @State private var more = false
    @State private var confirmHide = false
    @State private var issue: String?

    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("Модерация чата").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { Task { await load() } } label: {
                    Image(systemName:"arrow.clockwise").frame(width:44,height:44)
                }.accessibilityLabel("Обновить").disabled(busy)
                Button { dismiss() } label: {
                    Image(systemName:"xmark").frame(width:44,height:44)
                }.accessibilityLabel("Закрыть")
            }.padding(.horizontal,16).background(Lagoon.night.opacity(0.9))
            if model.canModerate {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:14) {
                        if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
                        if let selected { detail(selected) }
                        else if let stats {
                            numbers(stats)
                            queue
                        }
                        if busy { ProgressView("Загрузка…") }
                    }
                    .disabled(busy).padding(16).frame(maxWidth:680)
                }
                .background(Lagoon.night.opacity(0.74))
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .background { ChatBackdrop().ignoresSafeArea() }
        .preferredColorScheme(.dark).tint(Lagoon.ice).foregroundStyle(.white)
        .accessibilityIdentifier("launcher-chat-admin-panel")
        .task(id:model.canModerate) {
            guard model.canModerate else {
                selected=nil; reports=[]; stats=nil; dismiss()
                return
            }
            await load()
        }
        .confirmationDialog("Скрыть сообщение у всех игроков и гостей?",isPresented:$confirmHide,
                             titleVisibility:.visible,presenting:selected) { message in
            Button("Скрыть для всех",role:.destructive) { Task { await decide(message,hide:true) } }
            Button("Отмена",role:.cancel) {}
        }
    }

    private func numbers(_ stats:ChatAdminQueue) -> some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:130))],spacing:10) {
            metric("Профили",stats.players)
            metric("В ленте",stats.visible)
            metric("Скрыто",stats.hidden)
            metric("Новые жалобы",stats.open_reports)
        }
    }

    private func metric(_ title:String,_ value:Int) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(value,format:.number).font(.title.bold().monospacedDigit())
            Text(title).font(.footnote)
        }
        .padding(12).frame(maxWidth:.infinity,alignment:.leading)
        .background(Frost(radius:16)).accessibilityElement(children:.combine)
    }

    @ViewBuilder private var queue: some View {
        Text("Жалобы").font(.headline).accessibilityAddTraits(.isHeader)
        if reports.isEmpty { Text("Нет открытых жалоб").font(.subheadline) }
        ForEach(reports) { report in
            Button {
                issue=nil; selected=report
            } label: {
                HStack {
                    VStack(alignment:.leading,spacing:4) {
                        Text(verbatim:report.nickname).font(.headline).foregroundStyle(Lagoon.ice)
                        Text(verbatim:report.body).font(.subheadline).lineLimit(2)
                        Text("Жалоб · \(report.total ?? 1)").font(.caption.bold())
                    }
                    Spacer()
                    Image(systemName:"chevron.right")
                }.padding(12).background(Frost(radius:16)).contentShape(Rectangle())
            }.buttonStyle(FloatPress())
            .accessibilityHint("Посмотреть сообщение полностью")
        }
        if more {
            Button("Показать ещё") { Task { await load(append:true) } }.launcherAction(.panorama)
        }
    }

    private func detail(_ message:ChatListedMessage) -> some View {
        VStack(alignment:.leading,spacing:16) {
            Button("Все жалобы",systemImage:"chevron.left") { selected=nil }.launcherAction(.panorama)
            ChatMessageDetail(message:message)
            Text("Жалоб · \(message.total ?? 1)").font(.subheadline)
            if let reason=message.reason {
                Text(verbatim:reason == "other" ? "Причина не указана" : reason).font(.footnote)
            }
            Button("Оставить в ленте") { Task { await decide(message,hide:false) } }
                .launcherAction(.panorama,primary:true)
            Button("Скрыть для всех",role:.destructive) { confirmHide=true }
                .buttonStyle(.bordered).tint(.red).frame(minHeight:44)
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Frost(radius:18))
    }

    private func load(append:Bool = false) async {
        guard !busy else { return }
        busy=true; issue=nil
        defer { busy=false }
        do {
            let page=try await model.adminQueue(before:append ? reports.last?.id : nil)
            stats=page
            if !append { selected=nil }
            reports=append ? reports+page.reports : page.reports
            more=page.reports.count == 40
        } catch is CancellationError {} catch { issue=error.localizedDescription }
    }

    private func decide(_ message:ChatListedMessage,hide:Bool) async {
        guard !busy else { return }
        busy=true; issue=nil
        do {
            let applied=try await model.review(message.id,hide:hide)
            selected=nil; reports.removeAll { $0.id == message.id }
            busy=false
            await load()
            if !applied { issue="Жалоба уже закрыта." }
        } catch {
            busy=false
            if !(error is CancellationError) { issue=error.localizedDescription }
        }
    }
}
