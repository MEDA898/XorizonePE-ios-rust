import AuthenticationServices
import SwiftUI

struct LauncherChatPanel: View {
    let look: LauncherLook
    let close: () -> Void
    @ObservedObject var model: LauncherChatModel
    @Environment(\.webAuthenticationSession) private var browser
    @State private var nickname = ""
    @State private var draft = ""
    @State private var editNickname = false
    @State private var showSettings = false
    @State private var playerMessage: Int64?
    @State private var playerAppearance: LauncherChatPlayerAppearance?
    @State private var playerUnavailable = false
    @State private var pendingModeration: Moderation?

    private struct Moderation: Identifiable {
        let message: LauncherChatMessage
        let isBlock: Bool
        var id: String { "\(message.id):\(isBlock)" }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:8) {
                Image(systemName:"bubble.left.and.bubble.right.fill")
                    .foregroundStyle(look == .panorama ? Lagoon.ice : green)
                    .accessibilityHidden(true)
                Text("Общий чат Horizon PE").font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength:4)
                if model.signedIn {
                    Menu {
                        if model.profile != nil {
                            Button("Настройки чата",systemImage:"gearshape") {
                                closePlayer()
                                editNickname=false
                                showSettings=true
                            }
                        }
                        if model.lastBlocked != nil {
                            Button("Снять последнюю блокировку",systemImage:"arrow.uturn.backward") {
                                Task { await model.undoLastBlock() }
                            }
                        }
                        Button(role:.destructive) {
                            model.signOut(revoke:true)
                            draft=""
                            nickname=""
                            showSettings=false
                            editNickname=false
                            closePlayer()
                        } label: { Label("Выйти",systemImage:"rectangle.portrait.and.arrow.right") }
                    } label: {
                        Image(systemName:"ellipsis.circle")
                            .frame(width:44,height:44)
                            .contentShape(Rectangle())
                    }.accessibilityLabel("Настройки аккаунта чата")
                }
                if model.configured {
                    Button {
                        Task { await model.refreshVisibleFeed() }
                    } label: {
                        Image(systemName:"arrow.clockwise").font(.subheadline.bold()).frame(width:44,height:44)
                            .contentShape(Rectangle())
                    }.buttonStyle(ChoicePress()).disabled(model.feedRefreshing || model.working)
                     .accessibilityLabel("Обновить сообщения")
                }
                Button(action:close) {
                    Image(systemName:"xmark").font(.subheadline.bold()).frame(width:44,height:44)
                        .contentShape(Rectangle())
                }.buttonStyle(ChoicePress()).accessibilityLabel("Свернуть чат")
            }

            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    if let error=model.problem {
                        Text(error).font(.footnote).foregroundStyle(.orange).accessibilityAddTraits(.updatesFrequently)
                    }
                    if let issue=model.feedIssue {
                        Text(issue).font(.footnote).foregroundStyle(.orange).accessibilityAddTraits(.updatesFrequently)
                    }
                    if let note=model.note {
                        Text(note).font(.footnote).foregroundStyle(.mint).accessibilityAddTraits(.updatesFrequently)
                    }
        
                    if !model.configured {
                        Text("Чат пока не подключён. Игра доступна как обычно.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else if playerMessage != nil {
                        playerCard
                    } else if !model.signedIn {
                        guestView
                    } else if !model.profileResolved {
                        ProgressView("Загрузка профиля…").font(.footnote)
                    } else if model.profile == nil || editNickname {
                        profileForm
                    } else if showSettings {
                        settings
                    } else {
                        transcript(model.messages,empty:"Пока сообщений нет. Напиши первым.",
                                   pending:model.pendingMessage,row:messageRow)
                        Text("Новые сообщения публичные: их видят и гости без аккаунта.")
                            .font(.footnote).foregroundStyle(PanelLook.dim)
                        composer
                    }
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                .padding(.bottom,10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal,13)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
            if look == .panorama { Frost(radius:18) }
            else { RoundedRectangle(cornerRadius:14).fill(panel) }
        }
        .clipShape(RoundedRectangle(cornerRadius:look == .panorama ? 18 : 14))
        .contentShape(RoundedRectangle(cornerRadius:look == .panorama ? 18 : 14))
        .accessibilityAction(.escape) { close() }
        .accessibilityIdentifier("launcher-chat-panel")
        .task(id:playerMessage) {
            guard let id=playerMessage else { return }
            do {
                let info = try await model.playerCard(id)
                guard !Task.isCancelled, playerMessage == id else { return }
                if let info {
                    playerAppearance=LauncherChatPlayerAppearance(nickname:info.nickname,prefix:info.prefix,
                                                                 skinFace:info.skin_face,bio:info.bio)
                } else { playerUnavailable=true }
            } catch is CancellationError {} catch {
                if !Task.isCancelled && playerMessage == id { playerUnavailable=true }
            }
        }
        .onChange(of:model.signedIn) { _, _ in
            closePlayer(); showSettings=false; editNickname=false; pendingModeration=nil
        }
        .confirmationDialog("Действие с сообщением",
            isPresented:Binding(get:{ pendingModeration != nil },set:{ if !$0 { pendingModeration=nil } }),
            titleVisibility:.visible,presenting:pendingModeration) { request in
                Button(request.isBlock ? "Заблокировать" : "Отправить жалобу",role:.destructive) {
                    pendingModeration=nil
                    Task {
                        if request.isBlock { await model.block(request.message) }
                        else { await model.report(request.message) }
                    }
                }
                Button("Отмена",role:.cancel) { pendingModeration=nil }
            } message: { request in
                Text(request.isBlock ? "Ты перестанешь видеть сообщения этого игрока." :
                     "Сообщение будет отправлено на проверку.")
            }
    }

    @ViewBuilder private var guestView: some View {
        switch model.guestFeed {
        case .loading:
            ProgressView("Загрузка сообщений…").font(.footnote)
        case .retry:
            Text("Лента чата пока недоступна. Повторяем подключение…")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        case .ready(let messages):
            transcript(messages,empty:"Пока сообщений нет.") { message in
                readableRow(message) { EmptyView() }
            }
        case .unavailable:
            Text("Лента пока недоступна.").font(.footnote).foregroundStyle(PanelLook.dim)
        }
        googleSignIn
    }

    private var googleSignIn: some View {
        Button {
            Task {
                await model.authenticateGoogle { url, scheme in
                    do {
                        return try await browser.authenticate(using:url,callbackURLScheme:scheme)
                    } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                        throw CancellationError()
                    }
                }
            }
        } label: {
            Label("Войти через Google",systemImage:"person.crop.circle.badge.checkmark")
        }
        .launcherAction(look,primary:true).disabled(model.working)
        .accessibilityIdentifier("launcher-chat-google-sign-in")
    }

    private func closePlayer() {
        playerMessage=nil; playerAppearance=nil; playerUnavailable=false
    }

    private func openPlayer(_ id:Int64) {
        guard id != playerMessage else { return }
        playerAppearance=nil; playerUnavailable=false; playerMessage=id
    }

    @ViewBuilder private var playerCard: some View {
        if let appearance=playerAppearance {
            LauncherChatPlayerCard(appearance:appearance,look:look,close:closePlayer)
        } else {
            VStack(alignment:.leading,spacing:9) {
                Button("Назад к чату",systemImage:"chevron.left",action:closePlayer).launcherAction(look)
                if playerUnavailable {
                    Text("Профиль пока недоступен.").foregroundStyle(PanelLook.dim)
                } else {
                    ProgressView("Загрузка профиля…")
                }
            }
        }
    }

    private var settings: some View {
        VStack(alignment:.leading,spacing:10) {
            Button("Назад к чату",systemImage:"chevron.left") {
                showSettings=false
            }.launcherAction(look)
            Button("Изменить ник",systemImage:"person.text.rectangle") {
                nickname=model.profile?.nickname ?? ""
                editNickname=true
            }.launcherAction(look)
            LauncherChatBioEditor(saved:model.profile?.bio,working:model.working,look:look) { bio in
                Task { await model.setBio(bio) }
            }
            Divider()
            Text("Скин в чате").font(.subheadline.bold())
            Text("По кнопке ниже в чате появится только аватар текущего скина. Его увидят и гости.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            Button(model.profile?.skin_face == nil ? "Показать мой скин" : "Обновить аватар",
                   systemImage:"person.crop.square") {
                guard let face=LauncherChatSkinFace.selectedBase64() else {
                    model.problem="Не удалось прочитать текущий скин."
                    return
                }
                Task { await model.setSkinFace(face) }
            }.launcherAction(look).disabled(model.working)
            if model.profile?.skin_face != nil {
                Button("Скрыть мой скин",role:.destructive) {
                    Task { await model.setSkinFace(nil) }
                }.launcherAction(look).disabled(model.working)
            }
        }
    }

    private var profileForm: some View {
        VStack(alignment:.leading,spacing:7) {
            if editNickname {
                Button("Назад к настройкам",systemImage:"chevron.left") { editNickname=false }
                    .launcherAction(look)
            }
            Text("Ник в чате").font(.subheadline.bold())
            Text("3–24 символа. Ник чата не меняет имя в Minecraft.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            TextField("Ник",text:$nickname)
                .autocorrectionDisabled().textFieldStyle(.roundedBorder)
            Button("Сохранить ник") {
                Task {
                    await model.setNickname(nickname)
                    if model.problem == nil && model.profile != nil { editNickname=false }
                }
            }.launcherAction(look,primary:true)
                .disabled(model.working || !(3...24).contains(nickname.trimmingCharacters(in:.whitespacesAndNewlines).count))
        }
    }

    private func transcript<Message:LauncherChatReadable, Row:View>(
        _ messages:[Message], empty:String, pending:String? = nil,
        @ViewBuilder row:@escaping (Message)->Row
    ) -> some View {
        let pendingID="horizon-chat-pending"
        return ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:7) {
                    if messages.isEmpty && pending == nil {
                        Text(empty)
                            .font(.subheadline).foregroundStyle(PanelLook.dim)
                            .padding(9).frame(maxWidth:.infinity,alignment:.leading)
                    }
                    ForEach(messages) { message in
                        row(message).id(message.id)
                    }
                    if let pending {
                        VStack(alignment:.leading,spacing:2) {
                            Text("Отправляется…").font(.caption.bold()).foregroundStyle(Lagoon.ice)
                            Text(verbatim:pending).font(.subheadline)
                        }
                        .padding(5)
                        .accessibilityElement(children:.combine)
                        .accessibilityIdentifier("launcher-chat-pending")
                        .id(pendingID)
                    }
                }
                .padding(8)
            }
            .frame(height:132)
            .background(.black.opacity(0.19),in:RoundedRectangle(cornerRadius:12))
            .onAppear {
                if pending != nil { reader.scrollTo(pendingID,anchor:.bottom) }
                else if let last=messages.last?.id { reader.scrollTo(last,anchor:.bottom) }
            }
            .onChange(of:messages.last?.id) { _, last in
                if pending != nil { reader.scrollTo(pendingID,anchor:.bottom) }
                else if let last { reader.scrollTo(last,anchor:.bottom) }
            }
            .onChange(of:pending) { _, next in
                if next != nil { reader.scrollTo(pendingID,anchor:.bottom) }
                else if let last=messages.last?.id { reader.scrollTo(last,anchor:.bottom) }
            }
        }
    }

    private func readableRow<Message:LauncherChatReadable, Actions:View>(
        _ message:Message, @ViewBuilder actions:()->Actions
    ) -> some View {
        let appearance=LauncherChatPlayerAppearance(nickname:message.nickname,prefix:message.prefix,
                                                    skinFace:message.skin_face)
        return HStack(alignment:.top,spacing:8) {
            Button { openPlayer(message.id) } label: {
                LauncherChatPlayerAvatar(appearance:appearance,side:29)
                    .frame(minWidth:36,minHeight:40)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
             .accessibilityLabel("Профиль: \(appearance.nickname)")
            VStack(alignment:.leading,spacing:2) {
                HStack(spacing:7) {
                    if let prefix=message.prefix, !prefix.isEmpty {
                        Text(verbatim:prefix)
                            .font(.caption2.weight(.bold)).lineLimit(1)
                            .foregroundStyle(look == .panorama ? Color(red:0.72,green:0.94,blue:1) : .white)
                            .padding(.horizontal,6).padding(.vertical,2)
                            .background(look == .panorama ? Color(red:0.12,green:0.34,blue:0.50).opacity(0.82) : Color(red:0.22,green:0.31,blue:0.46),in:Capsule())
                            .accessibilityLabel("Префикс: \(prefix)")
                    }
                    Button { openPlayer(message.id) } label: {
                        Text(verbatim:appearance.nickname).font(.caption.bold()).foregroundStyle(Lagoon.ice)
                            .lineLimit(1)
                    }.buttonStyle(.plain)
                     .accessibilityLabel("Профиль: \(appearance.nickname)")
                    Text(message.created_at,style:.time).font(.caption2).foregroundStyle(PanelLook.dim)
                }
                Text(verbatim:message.body).font(.subheadline)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:2)
            actions()
        }
        .padding(5)
    }

    private func messageRow(_ message:LauncherChatMessage) -> some View {
        readableRow(message) {
            if model.myID != message.user_id {
                Menu {
                    Button("Пожаловаться",systemImage:"flag") {
                        pendingModeration=Moderation(message:message,isBlock:false)
                    }
                    Button("Скрыть для меня",systemImage:"eye.slash") {
                        Task { await model.hide(message) }
                    }
                    Button(role:.destructive) {
                        pendingModeration=Moderation(message:message,isBlock:true)
                    } label: { Label("Заблокировать",systemImage:"hand.raised") }
                } label: {
                    Image(systemName:"ellipsis").frame(width:36,height:40)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Действия с сообщением")
            }
        }
    }

    private var composer: some View {
        HStack(spacing:8) {
            TextField("Написать сообщение…",text:$draft,axis:.vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .onChange(of:draft) { _, text in if text.count > 500 { draft=String(text.prefix(500)) } }
            Button {
                let message=draft
                Task {
                    if await model.send(message), draft == message { draft="" }
                }
            } label: {
                Image(systemName:"paperplane.fill").font(.subheadline.bold())
                    .frame(width:44,height:44).contentShape(Rectangle())
            }
            .launcherAction(look,primary:true)
            .accessibilityLabel("Отправить сообщение")
            .disabled(model.working || draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
    }
}
