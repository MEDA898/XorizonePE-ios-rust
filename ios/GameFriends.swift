import SwiftUI
import UIKit

@_silgen_name("pe_party")
private func partyCommand(_ op:Int32, _ bytes:UnsafeMutablePointer<UInt8>) -> Int32

@MainActor private enum Party {
    static func call(_ op:Int32, _ text:String = "") -> Int32 {
        guard text.utf8.count < 64, !text.utf8.contains(0) else { return -1 }
        var bytes = [UInt8](repeating:0,count:64)
        bytes.replaceSubrange(0..<text.utf8.count,with:text.utf8)
        return partyCommand(op,&bytes)
    }

    static var route:String? {
        var bytes = [UInt8](repeating:0,count:64)
        guard partyCommand(2,&bytes)==1 else { return nil }
        return String(bytes:bytes.prefix { $0 != 0 },encoding:.utf8)
    }

    static func supports(_ kind:ChatInviteKind) -> Bool {
        let mask=call(9)
        return mask > 0 && mask & (kind == .world ? 1 : 2) != 0
    }
}

private struct GameTicket: Decodable {
    let sender, recipient:UUID
    let issued, expires:Date
    let route, reference, kind:String
    let id:Int64
}

// One receiver per accepted invitation. Only the launcher's authenticated
// connection can resolve a reference. No address comes from a social message.
@MainActor private final class Receiver: HorizonInviteResolver, HorizonJoinRuntime {
    let model:LauncherChatModel
    let id:Int64
    let launch:() -> Bool
    var account:UUID? { model.chatBlocked ? nil : model.myID }
    var shareable:HorizonDestination? { nil }
    var receiving:Set<HorizonDestination.Kind> { [.world,.server] }
    private var route:String?
    private var current:UUID?
    private(set) var playing:HorizonAdmission?

    init(_ model:LauncherChatModel, id:Int64, launch:@escaping () -> Bool) {
        self.model=model
        self.id=id
        self.launch=launch
    }

    func reserve(sender:UUID,destination:HorizonDestination) async throws -> HorizonGameOffer {
        throw HorizonInviteFailure.unavailable
    }

    func consumeAccepted(reference:String,kind:HorizonDestination.Kind,recipient:UUID) async throws -> HorizonAdmission {
        guard let ref=UUID(uuidString:reference) else { throw HorizonInviteFailure.rejected }
        let ticket:GameTicket=try await model.gameInvite("consume",ref:ref,kind:kind.rawValue,id:id)
        guard ticket.id==id, ticket.reference==reference, ticket.kind==kind.rawValue,
              ticket.recipient==recipient else { throw HorizonInviteFailure.rejected }
        let destination:HorizonDestination
        switch kind {
        case .world:
            guard ticket.route.utf8.count==9 else { throw HorizonInviteFailure.rejected }
            destination = .privateWorld(ref)
        case .server:
            guard let server=UUID(uuidString:ticket.route) else { throw HorizonInviteFailure.rejected }
            destination = .permittedServer(server)
        }
        route=ticket.route
        let offer=HorizonGameOffer(reference:reference,sender:ticket.sender,destination:destination,
                                   issued:ticket.issued,expires:ticket.expires)
        return HorizonAdmission(offer:offer,inviteID:id,recipient:recipient,attempt:UUID())
    }

    func permits(_ admission:HorizonAdmission) -> Bool {
        admission.inviteID==id && admission.recipient==account && route != nil && !Feedback.shared.starting
    }

    func cancel(attempt:UUID) {
        guard current==attempt else { return }
        current=nil
        _=Party.call(6)
    }

    func enter(_ admission:HorizonAdmission) async throws {
        guard permits(admission), let route, launch() else { throw HorizonInviteFailure.unavailable }
        current=admission.attempt
        var submitted=false
        while current==admission.attempt && Feedback.shared.starting && account==admission.recipient
                && admission.offer.valid(at:Date()) && UIApplication.shared.applicationState == .active {
            try Task.checkCancellation()
            if !submitted && Party.call(0)==1 {
                guard Party.call(admission.offer.destination.kind == .world ? 3 : 4,route)==1 else {
                    throw HorizonInviteFailure.rejected
                }
                submitted=true
            }
            if submitted {
                switch Party.call(5) {
                case 1: playing=admission; return
                case -1: throw HorizonInviteFailure.notJoined
                default: break
                }
            }
            try await Task.sleep(for:.milliseconds(80))
        }
        throw HorizonInviteFailure.notJoined
    }
}

@MainActor final class GameFriends: ObservableObject {
    static let shared=GameFriends()
    @Published private(set) var status:Int32=0
    @Published private(set) var busy=false
    @Published private(set) var note=""
    private var observer:Task<Void,Never>?
    private var sending:Task<Void,Never>?
    private var panel:UIHostingController<FriendPanel>?
    private var epoch=UUID()
    private var pendingWorld:UUID?
    private var account:UUID?
    private weak var launcher:LauncherChatModel?

    func cancelInvitation() {
        guard let ref=pendingWorld else { return }
        // Revoke locally before waiting on any network round trip.
        pendingWorld=nil
        epoch=UUID()
        _=Party.call(7)
        sending?.cancel()
        busy=false
        note="Доступ по приглашению закрыт. Уже подключённый игрок остаётся в мире."
        if let model=launcher, model.myID==account {
            Task { try? await model.cancelWorldInvite(ref) }
        }
    }

    func install(_ model:LauncherChatModel, launch:@escaping () -> Bool) {
        let social=ChatSocialConnector.shared
        social.supports={ Party.supports($0) }
        social.join={ target in
            guard let id=target.inviteID, let kind=HorizonDestination.Kind(rawValue:target.kind.rawValue),
                  Party.supports(target.kind) else { throw HorizonInviteFailure.unavailable }
            let receiver=Receiver(model,id:id,launch:launch)
            let bridge=HorizonInviteBridge(resolver:receiver,runtime:receiver)
            do { try await bridge.join(kind:kind,reference:target.reference) }
            catch {
                if Feedback.shared.starting { GameFriends.shared.failureAlert() }
                throw error
            }
        }
    }

    private func failureAlert() {
        guard let root=UIApplication.shared.windows.first(where:{ $0.isKeyWindow })?.rootViewController else { return }
        let alert=UIAlertController(title:"Войти не удалось",message:"Проверьте доступ к игре или попросите новое приглашение.",preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"Закрыть",style:.cancel))
        root.present(alert,animated:true)
    }

    func monitor(_ model:LauncherChatModel) {
        launcher=model
        observer?.cancel()
        observer=Task {
            while !Task.isCancelled && Feedback.shared.starting {
                let state=Party.call(0)
                if pendingWorld != nil && (state != 4 && state != 6 || model.myID != account ||
                    model.chatBlocked || UIApplication.shared.applicationState == .background) {
                    cancelInvitation()
                }
                if state != status { status=state }
                if state<2 { close() }
                if Party.call(8)==1 && state>=2 { open(model) }
                try? await Task.sleep(for:.milliseconds(80))
            }
        }
    }

    func stop() {
        cancelInvitation()
        epoch=UUID()
        observer?.cancel()
        sending?.cancel()
        busy=false
        note=""
        status=0
        close()
        // The launcher window may simply become visible again without onAppear.
    }

    func close() {
        guard let host=panel else { return }
        panel=nil
        host.view.endEditing(true)
        host.willMove(toParent:nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
    }

    private func open(_ model:LauncherChatModel) {
        guard panel==nil, let parent=UIApplication.shared.windows.first(where:{ $0.isKeyWindow })?.rootViewController else { return }
        let host=UIHostingController(rootView:FriendPanel(model:model,game:self))
        panel=host
        parent.addChild(host)
        host.view.backgroundColor = .clear
        host.view.frame=parent.view.bounds
        host.view.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        parent.view.addSubview(host.view)
        host.didMove(toParent:parent)
    }

    func send(_ peer:ChatSocialPeer, model:LauncherChatModel) {
        guard !busy, let player=model.myID, !model.chatBlocked,
              peer.friends==true,
              status==4 || status==5, status==Party.call(0) else { return }
        let world=status==4
        let ref=UUID(), generation=epoch
        busy=true
        account=player
        pendingWorld=world ? ref : nil
        note=world ? "Открываем одноразовый доступ…" : "Проверяем доступ…"
        sending=Task {
            guard generation==epoch, !Task.isCancelled else { return }
            defer {
                if generation==epoch {
                    if world { pendingWorld=nil; _=Party.call(7) }
                    busy=false
                }
            }
            do {
                if world {
                    guard Party.call(1)==1 else { throw HorizonInviteFailure.busy }
                    for _ in 0..<80 {
                        if Party.route != nil || Party.call(0) != 4 { break }
                        try await Task.sleep(for:.milliseconds(100))
                    }
                }
                try Task.checkCancellation()
                guard let route=Party.route, model.myID==player, Party.call(0)==(world ? 4 : 5),
                      UIApplication.shared.applicationState == .active else { throw HorizonInviteFailure.unavailable }
                let sent:ChatSocialSent=try await model.gameInvite("send",ref:ref,peer:peer.id,
                        kind:world ? "world" : "server",route:route)
                try Task.checkCancellation()
                guard generation==epoch, model.myID==player, !model.chatBlocked,
                      sent.state=="pending", sent.id>0, Party.route==route else { throw HorizonInviteFailure.unavailable }
                note="Приглашение отправлено"
                for _ in 0..<20 {
                    try await Task.sleep(for:.seconds(3))
                    guard Party.route==route, model.myID==player, UIApplication.shared.applicationState == .active else { break }
                    let alive:Bool=try await model.gameInvite("alive",ref:ref,id:sent.id)
                    try Task.checkCancellation()
                    if !alive { break }
                }
                if generation==epoch { note=Party.call(0)==6 ? "Соединение установлено." : "" }
            } catch {
                if generation==epoch {
                    if world { cancelInvitation() }
                    note="Приглашение не подтверждено. Проверьте связь и доступ к игре."
                }
            }
        }
    }
}

private struct FriendPanel:View {
    @ObservedObject var model:LauncherChatModel
    @ObservedObject var game:GameFriends
    @State private var query=""
    @State private var added:[ChatSocialPeer]=[]
    @State private var loaded=false
    @State private var failed=false

    private var friends:[ChatSocialPeer] {
        let text=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return added.filter {
            $0.friends==true && (text.isEmpty || $0.nickname.localizedCaseInsensitiveContains(text))
        }
    }

    var body:some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture { game.close() }
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Label("Пригласить друзей",systemImage:"person.2.fill").font(.headline)
                        Spacer()
                        Button("Закрыть",systemImage:"xmark") { game.close() }
                            .labelStyle(.iconOnly).frame(minWidth:44,minHeight:44)
                    }
                    if !model.signedIn || model.chatBlocked {
                        Text("Нужен доступ к чату Horizon. Войдите в лаунчере.")
                    } else if failed {
                        Text("Список друзей недоступен.")
                    } else if !loaded {
                        ProgressView()
                    } else {
                        TextField("Поиск по нику",text:$query)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                            .accessibilityIdentifier("game-friends-search")
                        if game.status==2 {
                            Text(Party.supports(.world) ? "Дождитесь загрузки личного мира 26.3." : "В сборке не настроена связь между сетями.")
                        } else if game.status==4 {
                            Text("Вход для одного друга. Пробуем прямую связь, иначе используем ретранслятор. Мир остаётся на этом iPhone.").font(.caption)
                            if game.busy {
                                Button("Отменить приглашение",role:.destructive) { game.cancelInvitation() }
                                    .frame(minHeight:44)
                            }
                        } else if game.status==6 {
                            Text("Друг подключается или уже в мире.")
                        } else if game.status==3 {
                            Text("На этом сервере приглашения недоступны.")
                        }
                        if !game.note.isEmpty { Text(game.note).foregroundStyle(green) }
                        if friends.isEmpty { Text(query.isEmpty ? "Добавьте друзей в лаунчере." : "Совпадений нет") }
                        ForEach(friends) { peer in
                            HStack {
                                Text(peer.nickname).lineLimit(2)
                                Spacer()
                                Button("Пригласить") { game.send(peer,model:model) }
                                    .buttonStyle(.borderedProminent).tint(green)
                                    .disabled(game.busy || (game.status != 4 && game.status != 5))
                                    .frame(minHeight:44)
                            }
                        }
                    }
                }.padding(14)
            }.scrollDismissesKeyboard(.interactively)
                .frame(maxWidth:360,maxHeight:340).background(Lagoon.night,in:RoundedRectangle(cornerRadius:16))
                .padding(10)
        }.foregroundStyle(.white).preferredColorScheme(.dark)
            .task(id:model.myID) {
                loaded=false
                failed=false
                added=[]
                guard model.signedIn, !model.chatBlocked else { return }
                do {
                    added=try await model.gameInvite("friends",ref:UUID())
                    loaded=true
                }
                catch is CancellationError {} catch { failed=true }
            }
    }
}
