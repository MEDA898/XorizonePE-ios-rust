import SwiftUI

enum ChatSocialFailure: LocalizedError {
    case unavailable, notConfigured
    var errorDescription: String? {
        switch self {
        case .unavailable: "Действие недоступно для этого аккаунта или игрока."
        case .notConfigured: "Личные сообщения ещё не подключены."
        }
    }
}

enum ChatSocialPolicy: String, CaseIterable, Codable {
    case all, friends, nobody
    var title: String {
        switch self { case .all: "Все"; case .friends: "Друзья"; case .nobody: "Никто" }
    }
}

enum ChatInviteKind: String, Codable, Sendable {
    case world, server
    var title: String { self == .world ? "мир" : "сервер" }
}

struct ChatInviteTarget: Sendable {
    let kind: ChatInviteKind
    let reference: String
}

/// The game connector must mint and verify the opaque, expiring reference. The UI never
/// opens arbitrary addresses, paths, or commands. Acceptance alone is not game joining.
@MainActor final class ChatSocialConnector {
    static let shared=ChatSocialConnector()
    var makeInvite: ((ChatInviteKind) async throws -> ChatInviteTarget)?
    var join: ((ChatInviteTarget) async throws -> Void)?
}

struct ChatSocialPeer: Decodable, Identifiable, Sendable {
    let id: UUID
    let nickname: String
    let friends: Bool?
    let outgoing: Bool?
    let thread: Bool?
}

struct ChatSocialPost: Decodable, Identifiable, Sendable {
    let id: Int64
    let mine: Bool
    let body: String
    let created_at: Date
}

struct ChatSocialInvite: Decodable, Identifiable, Sendable {
    let id: Int64
    let nickname: String
    let kind: ChatInviteKind
    let outgoing: Bool
    let state: String
    let remaining: Int
}

struct ChatSocialSnapshot: Decodable, Sendable {
    let policy: ChatSocialPolicy
    let people: [ChatSocialPeer]
    let invites: [ChatSocialInvite]
}

struct ChatSocialAnswer: Decodable, Sendable {
    let state: String
    let kind: ChatInviteKind?
    let reference: String?
}

struct ChatSocialSent: Decodable, Sendable {
    let id: Int64
    let state: String
}

struct ChatSocialPane: View {
    @ObservedObject var model: LauncherChatModel
    var initial: ChatSocialPeer?
    @State private var peer: ChatSocialPeer?
    @State private var query=""
    @State private var results:[ChatSocialPeer]=[]
    @State private var rows:[ChatSocialPost]=[]
    @State private var draft=""
    @State private var issue:String?
    @State private var working=false
    @State private var older=false

    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
            if let peer {
                Button("К списку",systemImage:"chevron.left") { self.peer=nil; draft=""; rows=[]; older=false }
                    .frame(minHeight:44)
                Text(verbatim:peer.nickname).font(.headline)
                actions(peer)
                ScrollView {
                    VStack(alignment:.leading,spacing:6) {
                        if older, let first=rows.first {
                            Button("Более ранние") { Task { await load(peer,before:first.id) } }
                        }
                        ForEach(rows) { post in
                            Text(verbatim:post.body)
                                .font(.subheadline).padding(8)
                                .background(post.mine ? Lagoon.ice.opacity(0.18) : Lagoon.night,in:RoundedRectangle(cornerRadius:10))
                                .frame(maxWidth:.infinity,alignment:post.mine ? .trailing : .leading)
                        }
                    }
                }.defaultScrollAnchor(.bottom)
                HStack {
                    TextField("Личное сообщение",text:$draft,axis:.vertical).lineLimit(1...3)
                    Button("Отправить",systemImage:"paperplane.fill") {
                        Task {
                            let text=draft
                            await work {
                                let message:ChatSocialPost=try await model.social("send",peer:peer.id,text:text)
                                guard self.peer?.id == peer.id else { return }
                                if !rows.contains(where:{ $0.id==message.id }) { rows.append(message) }
                                if draft == text { draft="" }
                            }
                        }
                    }.labelStyle(.iconOnly).frame(minWidth:44,minHeight:44)
                        .disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || working)
                }
                Button("Обновить") { Task { await load(peer,before:nil) } }
                    .disabled(working)
            } else {
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        if let snapshot=model.socialSnapshot {
                            Picker("Кто может начать личный чат",selection:Binding(
                                get:{ snapshot.policy },set:{ value in
                                    Task { await work {
                                        let _:Bool=try await model.social("policy",text:value.rawValue)
                                        try await model.refreshSocial()
                                    } }
                                })) {
                                ForEach(ChatSocialPolicy.allCases,id:\.self) { Text($0.title).tag($0) }
                            }
                            Text("Настройка не закрывает уже начатые переписки. Блокировка действует в обе стороны.")
                                .font(.caption)
                            peerSection("Переписки",people:snapshot.people.filter { $0.thread == true })
                            peerSection("Друзья",people:snapshot.people.filter { $0.friends == true })
                            peerSection("Запросы в друзья",people:snapshot.people.filter { $0.friends == false })
                        }
                        HStack {
                            TextField("Ник игрока",text:$query).textInputAutocapitalization(.never)
                            Button("Найти") { Task { await work {
                                results=try await model.social("find",text:query.trimmingCharacters(in:.whitespacesAndNewlines))
                            } } }.frame(minHeight:44)
                        }
                        ForEach(results) { person in
                            Button(person.nickname) {
                                peer=person; draft=""; rows=[]; older=false
                            }.frame(minHeight:44)
                        }
                    }
                }
            }
        }
        .padding(10)
        .task {
            if peer == nil { peer=initial }
            do { try await model.refreshSocial() }
            catch is CancellationError {}
            catch { issue=error.localizedDescription }
        }
        .task(id:peer?.id) {
            if let peer {
                while !Task.isCancelled {
                    await load(peer,before:nil,quiet:true)
                    do { try await Task.sleep(for:.seconds(5)) } catch { return }
                }
            }
        }
    }

    @ViewBuilder private func peerSection(_ title:String,people:[ChatSocialPeer]) -> some View {
        if !people.isEmpty {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(people) { person in
                Button {
                    peer=person; draft=""; rows=[]; older=false
                } label: {
                    HStack {
                        Text(verbatim:person.nickname)
                        Spacer()
                        if person.friends == false {
                            Text(person.outgoing == true ? "Отправлен" : "Входящий").font(.caption)
                        }
                        Image(systemName:"chevron.right")
                    }.frame(minHeight:44)
                }
            }
        }
    }

    private func actions(_ peer:ChatSocialPeer) -> some View {
        let known=model.socialSnapshot?.people.first { $0.id==peer.id } ?? peer
        return Menu("Действия") {
            if known.friends == true {
                Button("Убрать из друзей") { Task { await relation("friend_remove",peer) } }
                if ChatSocialConnector.shared.makeInvite != nil {
                    ForEach([ChatInviteKind.world,.server],id:\.self) { kind in
                        Button("Пригласить в " + kind.title) { Task { await sendInvite(peer,kind:kind) } }
                    }
                }
            } else if known.friends == false && known.outgoing == false {
                Button("Добавить в друзья") { Task { await relation("friend_answer",peer,answer:"accepted") } }
                Button("Отклонить запрос") { Task { await relation("friend_answer",peer,answer:"declined") } }
            } else if known.outgoing == true {
                Button("Отменить запрос") { Task { await relation("friend_remove",peer) } }
            } else {
                Button("Отправить запрос в друзья") { Task { await relation("friend",peer) } }
            }
        }.disabled(working)
    }

    private func relation(_ action:String,_ peer:ChatSocialPeer,answer:String? = nil) async {
        await work {
            let _:Bool=try await model.social(action,peer:peer.id,answer:answer)
            try await model.refreshSocial()
        }
    }

    private func sendInvite(_ peer:ChatSocialPeer,kind:ChatInviteKind) async {
        await work {
            guard let issue=ChatSocialConnector.shared.makeInvite else { return }
            let target=try await issue(kind)
            guard target.kind == kind else { return }
            let _:ChatSocialSent=try await model.social("invite_send",peer:peer.id,
                text:target.reference,answer:target.kind.rawValue)
            try await model.refreshSocial()
        }
    }

    private func load(_ peer:ChatSocialPeer,before:Int64?,quiet:Bool = false) async {
        guard !working else { return }
        do {
            let page:[ChatSocialPost]=try await model.social("history",peer:peer.id,id:before)
            guard !Task.isCancelled,self.peer?.id==peer.id else { return }
            // A failed read never clears the visible list; permission denial does.
            if before == nil {
                let upper=rows.last?.id ?? 0
                let newer=page.filter { $0.id > upper }
                let current=Set(page.map(\.id))
                if rows.count>24, let floor=page.last?.id {
                    rows=rows.filter { $0.id<floor || current.contains($0.id) } + newer
                } else { rows=Array(page.reversed()); older=page.count==24 }
            } else {
                rows=Array(page.reversed()) + rows
                older=page.count==24
            }
        } catch ChatSocialFailure.unavailable {
            if self.peer?.id==peer.id { rows=[]; older=false; issue="Переписка недоступна." }
        } catch is CancellationError {} catch {
            if !quiet { issue=error.localizedDescription }
        }
    }

    private func work(_ run:() async throws -> Void) async {
        guard !working else { return }
        working=true; issue=nil
        defer { working=false }
        do { try await run() } catch is CancellationError {} catch { issue=error.localizedDescription }
    }
}

struct ChatSocialBanner: View {
    @ObservedObject var model: LauncherChatModel
    @State private var dismissed=Set<Int64>()
    @State private var replied=[Int64:String]()
    @State private var response:String?
    @State private var working=false

    var body: some View {
        VStack(alignment:.trailing,spacing:8) {
            if let invite=model.socialSnapshot?.invites.first(where:{
                !$0.outgoing && $0.state=="pending" && $0.remaining>0 && !dismissed.contains($0.id)
            }) {
                VStack(alignment:.leading,spacing:6) {
                    HStack(alignment:.top) {
                        Text(invite.nickname + " приглашает в " + invite.kind.title).font(.subheadline.weight(.semibold))
                        Button("Скрыть",systemImage:"xmark") { dismissed.insert(invite.id) }
                            .labelStyle(.iconOnly).frame(minWidth:44,minHeight:44)
                    }
                    if ChatSocialConnector.shared.join == nil {
                        Text("В этой сборке подключение по приглашению недоступно.").font(.caption)
                    }
                    HStack {
                        Button("Принять") { Task { await answer(invite,accept:true) } }
                            .disabled(working || ChatSocialConnector.shared.join == nil)
                        Button("Отклонить") { Task { await answer(invite,accept:false) } }.disabled(working)
                    }.frame(minHeight:44)
                }.padding(10).background(Lagoon.night,in:RoundedRectangle(cornerRadius:12))
                .accessibilityIdentifier("launcher-social-invite-banner")
            }
            if let response {
                HStack {
                    Text(response).font(.footnote)
                    Button("Скрыть",systemImage:"xmark") { self.response=nil }
                        .labelStyle(.iconOnly).frame(minWidth:44,minHeight:44)
                }.padding(.horizontal,10).background(Lagoon.night,in:RoundedRectangle(cornerRadius:12))
            }
        }.foregroundStyle(.white)
            .frame(maxWidth:280,alignment:.trailing)
            .padding(10)
            .task(id:model.myID) {
                dismissed=[]; replied=[:]; response=nil
                while !Task.isCancelled {
                    do {
                        try await model.refreshSocial()
                        for invite in model.socialSnapshot?.invites ?? [] where invite.outgoing && replied[invite.id] != invite.state {
                            replied[invite.id]=invite.state
                            if invite.state=="pending" { response="Приглашение отправлено · "+invite.nickname }
                            if invite.state=="accepted" { response=invite.nickname+" принял(а) приглашение." }
                            if invite.state=="declined" { response=invite.nickname+" отклонил(а) приглашение." }
                            if invite.state=="expired" { response="Время приглашения истекло · "+invite.nickname }
                        }
                    } catch is CancellationError { return } catch ChatSocialFailure.notConfigured { return } catch {}
                    do { try await Task.sleep(for:.seconds(3)) } catch { return }
                }
            }
    }

    private func answer(_ invite:ChatSocialInvite,accept:Bool) async {
        guard !working else { return }
        working=true
        defer { working=false }
        do {
            let answer:ChatSocialAnswer=try await model.social("invite_answer",id:invite.id,answer:accept ? "accepted" : "declined")
            dismissed.insert(invite.id)
            if accept {
                guard answer.state=="accepted", let kind=answer.kind, let reference=answer.reference,
                      let join=ChatSocialConnector.shared.join else { return }
                do {
                    try await join(.init(kind:kind,reference:reference))
                    response="Подключение подтверждено."
                } catch { response="Приглашение принято, но подключиться не удалось." }
            }
            try await model.refreshSocial()
        } catch is CancellationError {} catch { response="Приглашение уже недоступно." }
    }
}
