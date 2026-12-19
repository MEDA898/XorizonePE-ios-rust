import SwiftUI

struct LauncherChatPanel: View {
    let look: LauncherLook
    let close: () -> Void
    @StateObject private var model = LauncherChatModel()
    @Environment(\.scenePhase) private var scene
    @State private var email = ""
    @State private var password = ""
    @State private var nickname = ""
    @State private var draft = ""
    @State private var registration = false
    @State private var showGuestSignIn = false
    @State private var editNickname = false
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
                Text("Общий чат Horizon PE").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength:4)
                if model.signedIn {
                    Menu {
                        Button("Изменить ник",systemImage:"person.text.rectangle") {
                            nickname=model.profile?.nickname ?? ""
                            editNickname=true
                        }
                        if model.lastBlocked != nil {
                            Button("Снять последнюю блокировку",systemImage:"arrow.uturn.backward") {
                                Task { await model.undoLastBlock() }
                            }
                        }
                        Button(role:.destructive) {
                            model.signOut()
                            draft=""
                            nickname=""
                        } label: { Label("Выйти",systemImage:"rectangle.portrait.and.arrow.right") }
                    } label: {
                        Image(systemName:"ellipsis.circle")
                            .frame(width:44,height:44)
                            .contentShape(Rectangle())
                    }.accessibilityLabel("Настройки аккаунта чата")
                }
                Button(action:close) {
                    Image(systemName:"chevron.down").font(.subheadline.bold()).frame(width:44,height:44)
                        .contentShape(Rectangle())
                }.buttonStyle(ChoicePress()).accessibilityLabel("Свернуть чат")
            }

            if let error=model.problem {
                Text(error).font(.footnote).foregroundStyle(.orange).accessibilityAddTraits(.updatesFrequently)
            }
            if let note=model.note {
                Text(note).font(.footnote).foregroundStyle(.mint).accessibilityAddTraits(.updatesFrequently)
            }

            if !model.configured {
                Text("Чат пока не подключён. Игра доступна как обычно.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if !model.signedIn {
                guestView
            } else if model.profile == nil || editNickname {
                profileForm
            } else {
                transcript(model.messages,empty:"Пока сообщений нет. Напиши первым.",row:messageRow)
                composer
                Text("Сообщения в общем чате могут видеть гости.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            }
        }
        .padding(.horizontal,13).padding(.bottom,12)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
            if look == .panorama { Frost(radius:18) }
            else { RoundedRectangle(cornerRadius:14).fill(panel) }
        }
        .accessibilityIdentifier("launcher-chat-panel")
        .task(id:scene) { if model.configured && scene == .active { await model.readWhileOpen() } }
        .onChange(of:model.signedIn) { _, signedIn in
            if signedIn { showGuestSignIn=false; registration=false; password="" }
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
        if case .unavailable = model.guestFeed {
            signIn
        } else {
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
                EmptyView()
            }
            if showGuestSignIn {
                signIn
                Button("Скрыть форму входа") {
                    showGuestSignIn=false; registration=false; password=""
                }.launcherAction(look).disabled(model.working)
            } else {
                Button("Войти, чтобы написать") { showGuestSignIn=true }
                    .launcherAction(look,primary:true)
                    .accessibilityIdentifier("launcher-chat-guest-sign-in")
            }
        }
    }

    private var signIn: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Почта нужна для входа. Игроки увидят твой ник, а не адрес почты.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            TextField("Почта",text:$email)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.emailAddress)
                .textContentType(.emailAddress).textFieldStyle(.roundedBorder)
            SecureField(registration ? "Новый пароль" : "Пароль",text:$password)
                .textContentType(registration ? .newPassword : .password)
                .textFieldStyle(.roundedBorder)
            ViewThatFits(in:.horizontal) {
                HStack { authButtons }
                VStack(alignment:.leading,spacing:5) { authButtons }
            }
        }
    }

    @ViewBuilder private var authButtons: some View {
        Button(registration ? "Создать аккаунт" : "Войти") {
            let value=password
            password=""
            Task { await model.authenticate(email:email,password:value,registering:registration) }
        }.launcherAction(look,primary:true)
            .disabled(model.working || email.isEmpty || password.isEmpty)
        Button(registration ? "Уже есть аккаунт" : "Регистрация") {
            registration.toggle()
            password=""
        }.launcherAction(look).disabled(model.working)
    }

    private var profileForm: some View {
        VStack(alignment:.leading,spacing:7) {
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
        _ messages:[Message], empty:String, @ViewBuilder row:@escaping (Message)->Row
    ) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:7) {
                    if messages.isEmpty {
                        Text(empty)
                            .font(.subheadline).foregroundStyle(PanelLook.dim)
                            .padding(9).frame(maxWidth:.infinity,alignment:.leading)
                    }
                    ForEach(messages) { message in
                        row(message).id(message.id)
                    }
                }
                .padding(8)
            }
            .frame(height:132)
            .background(.black.opacity(0.19),in:RoundedRectangle(cornerRadius:12))
            .onAppear { if let last=messages.last?.id { reader.scrollTo(last,anchor:.bottom) } }
            .onChange(of:messages.last?.id) { _, last in
                if let last { reader.scrollTo(last,anchor:.bottom) }
            }
        }
    }

    private func readableRow<Message:LauncherChatReadable, Actions:View>(
        _ message:Message, @ViewBuilder actions:()->Actions
    ) -> some View {
        HStack(alignment:.top,spacing:8) {
            Text(verbatim:String(message.nickname.prefix(1)).uppercased())
                .font(.caption.bold()).frame(width:25,height:25)
                .background(.white.opacity(0.14),in:Circle()).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:2) {
                HStack(spacing:7) {
                    Text(verbatim:message.nickname).font(.caption.bold()).foregroundStyle(Lagoon.ice)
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
