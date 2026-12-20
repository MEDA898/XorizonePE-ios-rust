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

struct ChatSocialAuthorStyle: Decodable, Sendable {
    let nickname:String
    let prefix:String?
    let is_admin:Bool?
    let is_tester:Bool?
    let bubble_style:ChatBubbleStyle?
}

struct ChatSocialHistoryPage: Decodable, Sendable {
    let messages:[ChatSocialPost]
    let mine:ChatSocialAuthorStyle?
    let peer:ChatSocialAuthorStyle?
}

struct ChatSocialPane: View {
    @ObservedObject var model: LauncherChatModel
    var initial: ChatSocialPeer?
    @State private var peer: ChatSocialPeer?
    @State private var query=""
    @State private var results:[ChatSocialPeer]=[]
    @State private var rows:[ChatSocialPost]=[]
    @State private var draft=""
    @FocusState private var composing:Bool
    @State private var issue:String?
    @State private var working=false
    @State private var older=false
    @State private var reporting:ChatSocialPost?
    @State private var reportSent:String?
    @State private var stylesForPeer:UUID?
    @State private var mineStyle:ChatSocialAuthorStyle?
    @State private var peerStyle:ChatSocialAuthorStyle?
    @State private var completedSearch=false
    @State private var justRequested=Set<UUID>()

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            if let peer {
                dialogHeader(peer)
                issueLine
                if let reportSent {
                    Text(reportSent).font(.footnote).foregroundStyle(Lagoon.ice)
                        .padding(.horizontal,10).padding(.vertical,4)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                history(peer)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                composer(peer).layoutPriority(1)
            } else {
                issueLine
                directory
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .foregroundStyle(.white)
        .tint(Lagoon.ice)
        .background(Color(red:0.045,green:0.065,blue:0.12))
        .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
        .task {
            if peer == nil { peer=initial }
            do { try await model.refreshSocial() }
            catch is CancellationError {}
            catch { issue=error.localizedDescription }
        }
        .sheet(item:$reporting) { message in
            ChatDMReportForm(model:model,message:message) {
                reportSent=$0 ? "Жалоба отправлена." : "На это сообщение уже отправлена жалоба."
            }
        }
        .task(id:peer?.id) {
            reportSent=nil
            if let peer {
                while !Task.isCancelled {
                    await load(peer,before:nil,quiet:true)
                    do { try await Task.sleep(for:.seconds(5)) } catch { return }
                }
            }
        }
    }

    @ViewBuilder private var issueLine: some View {
        if let issue {
            Text(issue).font(.footnote.weight(.medium)).foregroundStyle(.orange)
                .padding(.horizontal,10).padding(.vertical,4)
        }
    }

    private func dialogHeader(_ peer:ChatSocialPeer) -> some View {
        HStack(spacing:6) {
            Button {
                self.peer=nil; draft=""; rows=[]; older=false
            } label: {
                Image(systemName:"chevron.left").frame(width:44,height:44)
            }.accessibilityLabel("К списку переписок")
            Text(verbatim:peer.nickname).font(.headline).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength:4)
            Button {
                Task { await load(peer,before:nil) }
            } label: {
                Image(systemName:"arrow.clockwise").frame(width:44,height:44)
            }.accessibilityLabel("Обновить переписку").disabled(working)
            actions(peer).frame(minHeight:44)
        }
        .padding(.trailing,8)
        .background(Lagoon.night)
        .overlay(alignment:.bottom) { Divider().overlay(Lagoon.edge).allowsHitTesting(false) }
    }

    private func history(_ peer:ChatSocialPeer) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:6) {
                    if older, let first=rows.first {
                        Button("Более ранние") { Task { await load(peer,before:first.id) } }
                            .frame(minHeight:44)
                    }
                    ForEach(rows) { post in
                        let style = stylesForPeer==peer.id ? (post.mine ? mineStyle : peerStyle) : nil
                        VStack(alignment:.leading,spacing:2) {
                            if let style {
                                ChatIdentity(appearance:.init(nickname:style.nickname,prefix:style.prefix,
                                    admin:style.is_admin == true,tester:style.is_tester == true))
                            }
                            Text(verbatim:post.body).font(.subheadline)
                                .fixedSize(horizontal:false,vertical:true)
                            HStack(spacing:4) {
                                Text(post.created_at,style:.time).font(.caption2)
                                    .foregroundStyle(.white.opacity(0.78))
                                if !post.mine {
                                    Menu {
                                        Button("Пожаловаться",systemImage:"flag") {
                                            composing=false
                                            reporting=post
                                        }
                                    } label: {
                                        Image(systemName:"ellipsis")
                                            .frame(width:44,height:44)
                                            .contentShape(Rectangle())
                                    }
                                    .accessibilityLabel("Действия с личным сообщением")
                                    .accessibilityIdentifier("launcher-dm-message-actions")
                                }
                            }
                        }
                        .padding(.horizontal,9).padding(.vertical,5)
                        .background(ChatBubbleSurface(style:style?.bubble_style,mine:post.mine,
                            mayShimmer:style?.is_admin == true))
                        .padding(post.mine ? .leading : .trailing,16)
                        .frame(maxWidth:.infinity,alignment:post.mine ? .trailing : .leading)
                        .id(post.id)
                    }
                    Color.clear.frame(height:1).id("dm-end")
                }.frame(maxWidth:740)
                    .padding(8).frame(maxWidth:.infinity)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .background {
                if composing {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { composing=false }
                        .accessibilityHidden(true)
                }
            }
            .onChange(of:rows.last?.id) { _,_ in reader.scrollTo("dm-end",anchor:.bottom) }
        }
        .accessibilityIdentifier("launcher-dm-history")
    }

    private func composer(_ peer:ChatSocialPeer) -> some View {
        HStack(spacing:6) {
            TextField("Сообщение",text:$draft,axis:.vertical)
                .focused($composing).lineLimit(1...2)
                .font(.body.weight(.regular)).textFieldStyle(.plain)
                .padding(.horizontal,14).frame(minHeight:44)
                .background(.white.opacity(0.12),in:RoundedRectangle(cornerRadius:22))
                .accessibilityIdentifier("launcher-dm-draft")
            Button {
                Task {
                    let text=draft
                    await work {
                        let message:ChatSocialPost=try await model.social("send",peer:peer.id,text:text)
                        guard self.peer?.id == peer.id else { return }
                        if !rows.contains(where:{ $0.id==message.id }) { rows.append(message) }
                        if draft == text { draft="" }
                    }
                }
            } label: {
                Image(systemName:"arrow.up").font(.headline.bold())
                    .frame(width:44,height:44).background(Lagoon.play,in:Circle())
            }
            .accessibilityLabel("Отправить сообщение")
            .disabled(working || draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal,10).padding(.vertical,6)
        .background(Lagoon.night.opacity(0.92))
        .accessibilityIdentifier("launcher-dm-composer")
    }

    private var directory: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:9) {
                Text("Личные сообщения").font(.headline).accessibilityAddTraits(.isHeader)
                HStack(spacing:8) {
                    Image(systemName:"magnifyingglass").foregroundStyle(Lagoon.ice)
                        .accessibilityHidden(true)
                    TextField("Ник игрока",text:$query).textInputAutocapitalization(.never)
                    Button("Найти") { Task { await work {
                        let keyword=query.trimmingCharacters(in:.whitespacesAndNewlines)
                        let found:[ChatSocialPeer]=try await model.social("find",text:keyword)
                        guard query.trimmingCharacters(in:.whitespacesAndNewlines)==keyword else { return }
                        results=found; completedSearch=true
                    } } }.frame(minHeight:44).disabled(working)
                }
                .padding(.horizontal,9)
                .background(Lagoon.night,in:RoundedRectangle(cornerRadius:9))
                if completedSearch {
                    peerSection("Результаты поиска",people:results)
                    if results.isEmpty { Text("Игроки не найдены. Проверь ник.").font(.footnote) }
                }
                if let snapshot=model.socialSnapshot {
                    let threads=snapshot.people.filter { $0.thread == true }
                    if threads.isEmpty {
                        VStack(alignment:.leading,spacing:4) {
                            Text("Переписок пока нет").font(.subheadline.weight(.semibold))
                            Text("Найди игрока по нику, чтобы написать лично.").font(.footnote)
                                .foregroundStyle(.white.opacity(0.82))
                        }
                        .frame(maxWidth:.infinity,alignment:.leading).padding(10)
                        .background(Lagoon.night,in:RoundedRectangle(cornerRadius:9))
                    }
                    peerSection("Переписки",people:threads)
                    let friends=snapshot.people.filter { $0.friends == true }
                    if friends.isEmpty {
                        Text("Друзья").font(.headline).accessibilityAddTraits(.isHeader)
                        socialHint("Пока нет друзей. Найди игрока по нику и отправь запрос.")
                    } else { peerSection("Друзья",people:friends) }
                    requests(snapshot.people.filter { $0.friends == false })
                    Picker("Кто может написать",selection:Binding(
                        get:{ snapshot.policy },set:{ value in
                            Task { await work {
                                let _:Bool=try await model.social("policy",text:value.rawValue)
                                try await model.refreshSocial()
                            } }
                        })) {
                        ForEach(ChatSocialPolicy.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.pickerStyle(.menu).frame(minHeight:44)
                    Text("Только для новых переписок. Блокировка действует в обе стороны.")
                        .font(.caption).foregroundStyle(.white.opacity(0.82))
                } else if issue == nil {
                    ProgressView("Загрузка переписок…").tint(Lagoon.ice)
                }
            }.frame(maxWidth:740,alignment:.leading)
                .padding(9).frame(maxWidth:.infinity)
        }.scrollDismissesKeyboard(.interactively)
            .onChange(of:query) { _,_ in completedSearch=false; results=[] }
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
                    }.frame(minHeight:44).padding(.horizontal,9)
                        .background(Lagoon.night,in:RoundedRectangle(cornerRadius:9))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func socialHint(_ caption:String) -> some View {
        Text(caption).font(.footnote).foregroundStyle(.white.opacity(0.82))
            .frame(maxWidth:.infinity,alignment:.leading).padding(10)
            .background(Lagoon.night,in:RoundedRectangle(cornerRadius:9))
    }

    private func requests(_ people:[ChatSocialPeer]) -> some View {
        let incoming=people.filter { $0.outgoing == false }
        let outgoing=people.filter { $0.outgoing == true }
        return VStack(alignment:.leading,spacing:8) {
            Text("Запросы в друзья").font(.headline).accessibilityAddTraits(.isHeader)
            if incoming.isEmpty && outgoing.isEmpty {
                socialHint("Нет входящих или исходящих запросов.")
            }
            if !incoming.isEmpty {
                Text("Входящие").font(.caption.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                ForEach(incoming) { requestCard($0,outgoing:false) }
            }
            if !outgoing.isEmpty {
                Text("Исходящие").font(.caption.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                ForEach(outgoing) { requestCard($0,outgoing:true) }
            }
        }
    }

    private func requestCard(_ person:ChatSocialPeer,outgoing:Bool) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Button {
                peer=person; draft=""; rows=[]; older=false
            } label: {
                Label(person.nickname,systemImage:outgoing ? "arrow.up.right" : "arrow.down.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            if outgoing {
                Button("Отменить запрос") { Task { await relation("friend_remove",person) } }
                    .frame(minHeight:44)
            } else {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:8) { incomingActions(person) }
                        .fixedSize(horizontal:true,vertical:false)
                    VStack(alignment:.leading,spacing:4) { incomingActions(person) }
                }
            }
        }
        .padding(.horizontal,9).padding(.bottom,5)
        .background(Lagoon.night,in:RoundedRectangle(cornerRadius:9))
        .disabled(working)
    }

    @ViewBuilder private func incomingActions(_ person:ChatSocialPeer) -> some View {
        Button("Принять") { Task { await relation("friend_answer",person,answer:"accepted") } }
            .buttonStyle(.borderedProminent).tint(Lagoon.play)
            .frame(minHeight:44)
        Button("Отклонить") { Task { await relation("friend_answer",person,answer:"declined") } }
            .buttonStyle(.bordered).frame(minHeight:44)
    }

    @ViewBuilder private func actions(_ peer:ChatSocialPeer) -> some View {
        let known=model.socialSnapshot?.people.first { $0.id==peer.id } ?? peer
        Group {
            if known.friends == true {
                Menu("Вы друзья",systemImage:"checkmark.circle") {
                    Button("Убрать из друзей") { Task { await relation("friend_remove",peer) } }
                    if ChatSocialConnector.shared.makeInvite != nil {
                        ForEach([ChatInviteKind.world,.server],id:\.self) { kind in
                            Button("Пригласить в " + kind.title) { Task { await sendInvite(peer,kind:kind) } }
                        }
                    }
                }
            } else if known.friends == false && known.outgoing == false {
                Menu("Входящая заявка",systemImage:"arrow.down.left") {
                    Button("Принять заявку") { Task { await relation("friend_answer",peer,answer:"accepted") } }
                    Button("Отклонить заявку") { Task { await relation("friend_answer",peer,answer:"declined") } }
                }
            } else if known.outgoing == true || justRequested.contains(peer.id) {
                Menu("Заявка отправлена",systemImage:"clock") {
                    Button("Отменить заявку") { Task { await relation("friend_remove",peer) } }
                }
            } else {
                Button("Добавить в друзья",systemImage:"person.badge.plus") {
                    Task { await relation("friend",peer) }
                }
                .launcherAction(.panorama)
                .accessibilityIdentifier("launcher-dialog-send-friend")
            }
        }
        .font(.subheadline.weight(.semibold))
        .disabled(working)
    }

    private func relation(_ action:String,_ peer:ChatSocialPeer,answer:String? = nil) async {
        guard action != "friend" || !justRequested.contains(peer.id) else { return }
        await work {
            let changed:Bool=try await model.social(action,peer:peer.id,answer:answer)
            if changed && action=="friend" { justRequested.insert(peer.id) }
            if changed && action=="friend_remove" { justRequested.remove(peer.id) }
            try await model.refreshSocial()
            if model.socialSnapshot?.people.contains(where:{ $0.id==peer.id && $0.friends != nil }) == true {
                justRequested.remove(peer.id)
            }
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
            let response=try await model.styledSocialHistory(peer:peer.id,before:before)
            guard !Task.isCancelled,self.peer?.id==peer.id else { return }
            let page=response.messages
            if !page.isEmpty || before == nil {
                stylesForPeer=peer.id; mineStyle=response.mine; peerStyle=response.peer
            }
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
            if self.peer?.id==peer.id {
                rows=[]; older=false; issue="Переписка недоступна."
                stylesForPeer=nil; mineStyle=nil; peerStyle=nil
            }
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

struct ChatPlayerSocialActions: View {
    @ObservedObject var model: LauncherChatModel
    let peer: ChatSocialPeer
    let openChat: () -> Void
    @State private var changing=false
    @State private var snapshotReady=false
    @State private var local: Relation?
    @State private var issue:String?

    private enum Relation { case none, outgoing, incoming, friends }

    private var relation: Relation {
        if let local { return local }
        guard let known=model.socialSnapshot?.people.first(where:{ $0.id==peer.id }) else { return .none }
        if known.friends == true { return .friends }
        if known.friends == false { return known.outgoing == true ? .outgoing : .incoming }
        return .none
    }

    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            Button("Написать лично",systemImage:"bubble.left",action:openChat)
                .launcherAction(.panorama).frame(minHeight:44)
                .accessibilityIdentifier("launcher-player-dm")
            if snapshotReady || model.socialSnapshot != nil {
                switch relation {
                case .none:
                    Button("Добавить в друзья",systemImage:"person.badge.plus") {
                        Task { await update("friend",expected:.none,next:.outgoing) }
                    }.launcherAction(.panorama).frame(minHeight:44)
                        .accessibilityIdentifier("launcher-player-send-friend")
                case .outgoing:
                    Text("Заявка отправлена").font(.footnote.weight(.semibold))
                    Button("Отменить заявку") {
                        Task { await update("friend_remove",expected:.outgoing,next:.none) }
                    }.frame(minHeight:44)
                case .incoming:
                    Text("Входящая заявка").font(.footnote.weight(.semibold))
                    Button("Принять заявку") {
                        Task { await update("friend_answer",answer:"accepted",expected:.incoming,next:.friends) }
                    }.launcherAction(.panorama).frame(minHeight:44)
                    Button("Отклонить заявку") {
                        Task { await update("friend_answer",answer:"declined",expected:.incoming,next:.none) }
                    }.frame(minHeight:44)
                case .friends:
                    Label("Вы друзья",systemImage:"checkmark.circle.fill").font(.subheadline)
                }
            }
            if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
        }
        .disabled(changing)
        .task {
            guard model.socialSnapshot == nil else { return }
            do { try await model.refreshSocial(); snapshotReady=true }
            catch is CancellationError {} catch { issue=error.localizedDescription }
        }
    }

    private func update(_ operation:String,answer:String? = nil,expected:Relation,next:Relation) async {
        guard !changing, relation == expected, model.signedIn, !model.chatBlocked else { return }
        changing=true; issue=nil
        defer { changing=false }
        do {
            let changed:Bool=try await model.social(operation,peer:peer.id,answer:answer)
            // Disable re-sending immediately, even if a refresh is offline.
            if changed { local=next }
            try await model.refreshSocial()
            if let people=model.socialSnapshot?.people,
               people.contains(where:{ $0.id==peer.id }) || next == .none { local=nil }
        } catch is CancellationError {} catch { issue=error.localizedDescription }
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
