import AuthenticationServices
import SwiftUI

struct LauncherChatPanel<Handle: View>: View {
    let look: LauncherLook
    let close: () -> Void
    @ObservedObject var model: LauncherChatModel
    let full: Bool
    let toggleSize: () -> Void
    let handle: Handle

    private enum Route: Equatable {
        case feed, settings, nickname, hidden, blocked, player(Int64)
    }
    @Environment(\.webAuthenticationSession) private var browser
    @Environment(\.dynamicTypeSize) private var type
    @State private var route: Route = .feed
    @State private var socialOpen=false
    @State private var socialPeer:ChatSocialPeer?
    @State private var nickname = ""
    @State private var assistantNick: String?
    @State private var shareSkin = true
    @State private var player: LauncherChatPlayerAppearance?
    @State private var assistantPlayer: AssistantPublicProfileTarget?
    @State private var moderation: ChatAdminAction?
    @State private var unavailable = false
    @State private var selected: LauncherChatMessage?
    @FocusState private var composing: Bool
    @State private var loadingOlderPage=false

    var body: some View {
        VStack(spacing:0) {
            header.layoutPriority(2)
            if let error = model.problem ?? model.feedIssue ?? model.note {
                HStack(spacing:4) {
                    Text(error).font(.footnote.weight(.medium)).foregroundStyle(.white)
                        .lineLimit(full ? 4 : 2).accessibilityAddTraits(.updatesFrequently)
                    Spacer(minLength:0)
                    if model.problem != nil || model.note != nil {
                        icon("xmark.circle","Скрыть уведомление") { model.problem=nil; model.note=nil }
                    }
                }
                .padding(.leading,10).background(Lagoon.night.opacity(0.92))
            }
            content.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }
        .foregroundStyle(.white)
        .tint(Lagoon.ice)
        .buttonStyle(FloatPress())
        .clipShape(RoundedRectangle(cornerRadius:full ? 0 : 23,style:.continuous))
        .overlay {
            if !full {
                RoundedRectangle(cornerRadius:23,style:.continuous)
                    .strokeBorder(.white.opacity(0.28)).allowsHitTesting(false)
            }
        }
        .shadow(color:.black.opacity(0.28),radius:full ? 0 : 14,y:5)
        .assistantKeepOpen(route != .feed || socialOpen || model.working || moderation != nil)
        .accessibilityIdentifier("launcher-chat-panel")
        .assistantEndpoint(.chatPlayerCard) { action in
            guard case .openChatPlayer(let target) = action, route == .feed, !socialOpen,
                  !model.working, !loadingOlderPage, selected == nil, moderation == nil, model.draft.isEmpty,
                  model.configured, model.signedIn, model.myID == target.actor else {
                return "Вернись в общую ленту и заверши текущее действие."
            }
            let latest = model.assistantPublicProfileRows.filter { $0.owner == target.owner }.max { $0.id < $1.id }
            guard let latest, latest.nickname.caseInsensitiveCompare(target.nickname) == .orderedSame,
                  let exact = AssistantPublicProfileIntent.resolve(target.nickname,actor:target.actor,rows:model.assistantPublicProfileRows),
                  exact.owner == target.owner else {
                return "В общем чате больше нет однозначного совпадения с этим ником."
            }
            openPlayer(latest.id)
            assistantPlayer = target
            return nil
        }
        .accessibilityAction(.escape) { if route == .feed { close() } else { back() } }
        .onChange(of:model.signedIn) { _,_ in
            route = .feed; socialOpen=false; socialPeer=nil; nickname = ""; selected = nil; player = nil; assistantPlayer=nil; shareSkin = true
        }
        .onChange(of:model.chatBlocked) { _,blocked in if blocked { composing=false } }
        .onChange(of:model.messages.map(\.id)) { _,available in
            if let selected, !available.contains(selected.id) { self.selected=nil }
            if let moderation, !available.contains(moderation.id) { self.moderation=nil }
        }
        .task(id:model.profile?.avatar_mode) {
            while model.profile?.avatar_mode == "skin" && !Task.isCancelled {
                await model.syncSkinIfEnabled()
                do { try await Task.sleep(for:.seconds(35)) } catch { return }
            }
        }
        .task(id:route) {
            guard case .player(let id) = route else { return }
            do {
                let info = try await model.playerCard(id)
                guard !Task.isCancelled, route == .player(id) else { return }
                if let target = assistantPlayer {
                    let rows = model.assistantPublicProfileRows
                    guard model.myID == target.actor, info?.nickname == target.nickname,
                          rows.contains(where:{ $0.id == id && $0.owner == target.owner && $0.nickname == target.nickname }),
                          AssistantPublicProfileIntent.resolve(target.nickname,actor:target.actor,rows:rows)?.owner == target.owner else {
                        unavailable = true
                        return
                    }
                }
                if let info {
                    player = LauncherChatPlayerAppearance(nickname:info.nickname,prefix:info.prefix,
                        skinFace:info.skin_face,bio:info.bio,custom:info.custom_avatar_hd ?? info.custom_avatar,admin:info.is_admin == true,tester:info.is_tester == true)
                } else { unavailable = true }
            } catch is CancellationError {} catch {
                if !Task.isCancelled && route == .player(id) { unavailable = true }
            }
        }
        .confirmationDialog("Действия с сообщением",
            isPresented:Binding(get:{ selected != nil },set:{ if !$0 { selected=nil } }),
            titleVisibility:.visible,presenting:selected) { message in
                Button("Написать лично") {
                    openPrivateChat(.init(id:message.user_id,nickname:message.nickname,
                        friends:nil,outgoing:nil,thread:nil))
                }
                Button("Скрыть для меня") { Task { await model.hide(message) } }
                Button("Пожаловаться") { Task { await model.report(message) } }
                Button("Скрыть игрока для меня") { Task { await model.block(message) } }
                if model.allows(.hide) {
                    Button("Скрыть для всех",role:.destructive) {
                        moderation=ChatAdminAction(.hide,message:message)
                    }
                }
                if model.allows(.block) && message.chat_blocked != true {
                    Button("Заблокировать в чате",role:.destructive) {
                        moderation=ChatAdminAction(.block,message:message)
                    }
                }
                Button("Отмена",role:.cancel) {}
            } message: { message in
                Text(verbatim:message.nickname + " · " + String(message.body.prefix(90)))
            }
        .chatAdminConfirmation(model:model,action:$moderation)
    }

    private func back() {
        switch route {
        case .hidden, .blocked, .nickname: route = .settings
        default: route = .feed
        }
        player = nil
        assistantPlayer = nil
    }

    private var header: some View {
        HStack(spacing:0) {
            if route == .feed {
                icon("gearshape","Настройки чата") {
                    composing = false
                    route = .settings
                }.accessibilityIdentifier("launcher-chat-settings")
                    .assistantEndpoint(.chatSettings) { action in
                        guard case .renameChat = action, route == .feed, !socialOpen, model.signedIn else {
                            return "Настройки чата недоступны."
                        }
                        composing = false
                        route = .settings
                        return nil
                    }
            } else {
                icon("chevron.left","Назад",back)
            }
            if full {
                Text("Общий чат").font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength:0)
            } else {
                icon("arrow.clockwise","Обновить сообщения") {
                    Task { await model.refreshVisibleFeed() }
                }.disabled(!model.configured || model.working || model.feedRefreshing)
                Spacer(minLength:0)
                handle
                Spacer(minLength:0)
            }
            icon(full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                 full ? "Уменьшить окно" : "На весь экран", toggleSize)
                .accessibilityIdentifier("launcher-chat-resize")
            icon("xmark","Свернуть чат",close)
        }
        .padding(.horizontal,6)
        .background(Lagoon.night.opacity(0.78))
        .overlay(alignment:.bottom) { Divider().overlay(Lagoon.edge).allowsHitTesting(false) }
    }

    private func icon(_ symbol:String, _ label:String, _ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.body.weight(.medium))
                .frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel(label)
    }

    @ViewBuilder private var content: some View {
        switch route {
        case .settings:
            settings
        case .hidden, .blocked:
            ChatRestorationList(model:model,blocked:route == .blocked)
                .id(route == .blocked)
        case .nickname:
            scroll { profileForm }
        case .player(let id):
            if let player {
                LauncherChatPlayerCard(appearance:player,look:look,close:back,socialActions:playerActions(id))
            } else if unavailable {
                Text("Профиль пока недоступен.").padding()
            } else { ProgressView("Загрузка профиля…").padding() }
        case .feed:
            if !model.configured {
                scroll { Text("Чат пока не подключён. Игра доступна как обычно.") }
            } else if !model.signedIn {
                guest
            } else if !model.profileResolved {
                ProgressView("Загрузка профиля…").padding()
            } else if model.profile == nil {
                scroll { profileForm }
            } else if model.profile?.avatar_mode == "pending" && !model.chatBlocked {
                scroll { firstAvatar }
            } else {
                VStack(spacing:0) {
                    if !model.chatBlocked {
                        Picker("Лента",selection:$socialOpen) {
                            Text("Общий чат").tag(false)
                            Text("Личные").tag(true)
                        }.pickerStyle(.segmented).padding(.horizontal,10).padding(.vertical,5)
                        .onChange(of:socialOpen) { _,_ in composing=false }
                    }
                    if socialOpen && !model.chatBlocked {
                        ChatSocialPane(model:model,initial:socialPeer)
                            .id(socialPeer?.id)
                    } else {
                        transcript(model.messages,pending:model.pendingMessage)
                        if model.chatBlocked {
                            ChatBanNotice().layoutPriority(1)
                        } else if model.beforePageID == nil { composer.layoutPriority(1) }
                    }
                }
            }
        }
    }

    private func scroll<Body: View>(@ViewBuilder _ body:()->Body) -> some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) { body() }
                .frame(maxWidth:620,alignment:.leading).padding(14).frame(maxWidth:.infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Lagoon.night.opacity(0.82))
    }

    private var settings: some View {
        scroll {
            HStack {
                Text("Настройки чата").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if model.signedIn {
                    Button(role:.destructive) {
                        route = .feed
                        model.signOut(revoke:true)
                    } label: {
                        Label("Выйти",systemImage:"rectangle.portrait.and.arrow.right")
                            .foregroundStyle(Color(red:1,green:0.73,blue:0.69))
                            .frame(minHeight:44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("launcher-chat-sign-out")
                }
            }
            if model.configured && full {
                action("Обновить сообщения","arrow.clockwise") {
                    route = .feed
                    Task { await model.refreshVisibleFeed() }
                }
            }
            if let profile=model.profile {
                action("Скрыто мной","eye.slash") { route = .hidden }
                action("Мои блокировки","hand.raised") { route = .blocked }
                action("Изменить ник","person.text.rectangle") {
                    nickname = profile.nickname
                    route = .nickname
                }.assistantEndpoint(.nickname) { action in
                    guard case .renameChat = action, route == .settings, !model.working else { return "Профиль недоступен." }
                    nickname = profile.nickname
                    route = .nickname
                    return nil
                }
                DisclosureGroup("Аватар и профиль") {
                    ChatAvatarSettings(model:model,profile:profile)
                    LauncherChatBioEditor(saved:profile.bio,working:model.working,look:.panorama) { bio in
                        Task { await model.setBio(bio) }
                    }
                }
            }
            if let profile=model.profile {
                DisclosureGroup("Пузырьки сообщений") {
                    ChatBubbleSettings(saved:profile.bubble_style,mayShimmer:model.canModerate,
                        working:model.working,save:model.saveBubbleStyle)
                        .id(profile.user_id)
                }
            }
            DisclosureGroup("Фон и частицы") { ChatBackdropSettings() }
        }
    }

    private func action(_ label:String,_ symbol:String,_ perform:@escaping ()->Void) -> some View {
        Button(action:perform) {
            Label(label,systemImage:symbol)
                .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                .padding(.horizontal,12).background(Frost(radius:14)).contentShape(Rectangle())
        }
    }

    private var profileForm: some View {
        Group {
            Text("Ник в чате").font(.headline)
            Text("3–24 символа. Ник чата не меняет имя в Minecraft.").font(.footnote)
            TextField("Ник",text:$nickname).autocorrectionDisabled()
                .textInputAutocapitalization(.never).padding(12)
                .background(.white.opacity(0.1),in:RoundedRectangle(cornerRadius:14))
                .assistantEndpoint(.nickField) { action in
                    guard case .renameChat(let name) = action, route == .nickname,
                          nickname == model.profile?.nickname, !model.working else { return "Поле ника изменилось." }
                    nickname = name
                    assistantNick = name
                    return nil
                }
            Button(assistantNick == nickname ? "Подтвердить ник «" + nickname + "»" : "Сохранить ник") {
                Task {
                    let proposed = nickname.trimmingCharacters(in:.whitespacesAndNewlines)
                    await model.setNickname(proposed)
                    if model.problem == nil && model.profile?.nickname == proposed {
                        if assistantNick == proposed { model.note = "Ник в чате сохранён · " + proposed }
                        assistantNick = nil
                        route = route == .nickname ? .settings : .feed
                    }
                }
            }.launcherAction(.panorama,primary:true)
                .disabled(model.working || !(3...24).contains(nickname.trimmingCharacters(in:.whitespacesAndNewlines).count))
        }
    }

    private var firstAvatar: some View {
        let face = LauncherChatSkinFace.selectedBase64()
        return VStack(alignment:.leading,spacing:12) {
            Text("Аватар в общем чате").font(.headline)
            Text("Лицо скина увидят все, включая гостей. Когда ты меняешь скин, лицо обновится при открытии чата. Весь скин остаётся на устройстве.")
                .font(.subheadline)
            Toggle(isOn:$shareSkin) {
                HStack {
                    LauncherChatPlayerAvatar(appearance:.init(nickname:"Игрок",skinFace:shareSkin ? face : nil),side:40)
                    Text("Показывать лицо скина")
                }
            }.disabled(face == nil)
            if face == nil { Text("Скин недоступен. Пока будет виден значок профиля.").font(.footnote) }
            Button("Продолжить") {
                let pixels = shareSkin ? face : nil
                Task { await model.setAvatar(pixels == nil ? "off" : "skin",pixels:pixels) }
            }.launcherAction(.panorama,primary:true).disabled(model.working)
        }
    }

    private var guest: some View {
        VStack(spacing:0) {
            switch model.guestFeed {
            case .loading: ProgressView("Загрузка сообщений…").frame(maxHeight:.infinity)
            case .retry: Text("Повторяем подключение…").frame(maxHeight:.infinity)
            case .ready(let messages): transcript(messages)
            case .unavailable: Text("Лента пока недоступна.").frame(maxHeight:.infinity)
            }
            Button {
                Task {
                    await model.authenticateGoogle { url,scheme in
                        do {
                            return try await browser.authenticate(using:url,callbackURLScheme:scheme)
                        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                            throw CancellationError()
                        }
                    }
                }
            } label: {
                HStack(spacing:10) {
                    if model.working { ProgressView().tint(.black) }
                    Text("Войти через Google").font(.subheadline.weight(.semibold))
                    Image(systemName:"arrow.right").font(.caption.bold())
                }
                .foregroundStyle(Lagoon.night)
                .frame(maxWidth:360,minHeight:44).background(.white,in:Capsule())
            }
            .disabled(model.working).accessibilityIdentifier("launcher-chat-google-sign-in")
            .padding(8).frame(maxWidth:.infinity).background(Lagoon.night.opacity(0.76))
        }
    }

    private func transcript<Message:LauncherChatReadable>(_ messages:[Message], pending:String? = nil) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8) {
                    if model.hasOlderPage {
                        HStack {
                            Button {
                                guard !loadingOlderPage else { return }
                                loadingOlderPage=true
                                Task {
                                    defer { loadingOlderPage=false }
                                    await model.loadOlderPage()
                                }
                            } label: {
                                HStack(spacing:7) {
                                    if loadingOlderPage {
                                        ProgressView().tint(.white).accessibilityHidden(true)
                                    } else {
                                        Image(systemName:"clock.arrow.circlepath").accessibilityHidden(true)
                                    }
                                    Text(loadingOlderPage ? "Загрузка…" : "Загрузить более ранние")
                                        .fixedSize(horizontal:false,vertical:true)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal,10).padding(.vertical,4)
                                .frame(minHeight:44)
                                .background(Lagoon.night,in:RoundedRectangle(cornerRadius:10))
                                .overlay(RoundedRectangle(cornerRadius:10)
                                    .strokeBorder(Lagoon.ice.opacity(0.65)).allowsHitTesting(false))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ChoicePress())
                            .disabled(loadingOlderPage)
                            .accessibilityLabel("Загрузить более ранние")
                            .accessibilityValue(loadingOlderPage ? "Загрузка" : "")
                            .accessibilityIdentifier("launcher-chat-load-older")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight:44)
                        .disabled(model.feedRefreshing || model.working)
                        .accessibilityIdentifier("launcher-chat-pagination")
                    }
                    if messages.isEmpty && pending == nil {
                        Text("Пока сообщений нет.").font(.subheadline).padding(10)
                            .background(Lagoon.night.opacity(0.82),in:Capsule())
                    }
                    ForEach(messages) { message in
                        if message.moderation_hidden == true {
                            ChatModeratedPlaceholder().id(message.id)
                        } else { row(message).id(message.id) }
                    }
                    if let pending {
                        VStack(alignment:.trailing,spacing:3) {
                            Text("Отправляется…").font(.caption).foregroundStyle(Lagoon.ice)
                            Text(verbatim:pending).font(.subheadline)
                        }.padding(10).background(Lagoon.night.opacity(0.9),in:RoundedRectangle(cornerRadius:16))
                            .frame(maxWidth:.infinity,alignment:.trailing)
                            .accessibilityIdentifier("launcher-chat-pending")
                    }
                    Color.clear.frame(height:1).id("end")
                }
                .frame(maxWidth:740).padding(.horizontal,10).padding(.top,8).frame(maxWidth:.infinity)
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
            .overlay(alignment:.bottomTrailing) {
                if model.beforePageID != nil {
                    Button {
                        guard !model.feedRefreshing, !model.working else { return }
                        Task { await model.loadLatestPage() }
                    } label: {
                        Image(systemName:"arrow.down")
                            .font(.system(size:15,weight:.semibold))
                            .foregroundStyle(.white)
                            .frame(width:34,height:34)
                            .background(Lagoon.night,in:Circle())
                            .overlay(Circle().strokeBorder(Lagoon.ice.opacity(0.65)).allowsHitTesting(false))
                            .frame(width:44,height:44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ChoicePress())
                    .disabled(model.feedRefreshing || model.working)
                    .accessibilityLabel("К последним сообщениям")
                    .accessibilityIdentifier("launcher-chat-scroll-latest")
                    .padding(.trailing,16)
                    .padding(.bottom,10)
                }
            }
            .refreshable { await model.refreshVisibleFeed() }
            .onChange(of:messages.last?.id) { _,_ in reader.scrollTo("end",anchor:.bottom) }
            .onChange(of:pending) { _,_ in reader.scrollTo("end",anchor:.bottom) }
        }
    }

    private func row<Message:LauncherChatReadable>(_ message:Message) -> some View {
        let entry = message as? LauncherChatMessage
        let mine = entry != nil && entry?.user_id == model.myID
        let appearance = LauncherChatPlayerAppearance(nickname:message.nickname,prefix:message.prefix,
            skinFace:message.skin_face,custom:model.pageAvatarHD[message.id] ?? message.custom_avatar_hd ?? message.custom_avatar,admin:message.is_admin == true,tester:message.is_tester == true)
        return HStack(alignment:.top,spacing:4) {
            Button { openPlayer(message.id) } label: {
                LauncherChatPlayerAvatar(appearance:appearance,side:type.isAccessibilitySize ? 36 : 28)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Профиль игрока \(appearance.nickname)")
            VStack(alignment:.leading,spacing:type.isAccessibilitySize ? 4 : 2) {
                if type.isAccessibilitySize {
                    messageIdentity(appearance,id:message.id)
                    messageTime(message.created_at)
                } else {
                    ViewThatFits(in:.horizontal) {
                        HStack(spacing:6) {
                            messageIdentity(appearance,id:message.id).fixedSize(horizontal:true,vertical:false)
                            messageTime(message.created_at).fixedSize()
                        }
                        VStack(alignment:.leading,spacing:2) {
                            messageIdentity(appearance,id:message.id)
                            messageTime(message.created_at)
                        }
                    }
                }
                if message.chat_blocked == true { ChatBanBadge() }
                Text(verbatim:message.body).font(.subheadline.weight(.regular))
                    .fixedSize(horizontal:false,vertical:true)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            if let entry, !mine {
                icon("ellipsis","Действия с сообщением") { composing=false; selected=entry }
            }
        }
        .padding(.horizontal,7)
        .padding(.vertical,type.isAccessibilitySize ? 7 : 3)
        .background {
            ChatBubbleSurface(style:message.bubble_style,mine:mine,
                              mayShimmer:message.is_admin == true)
        }
        .padding(mine ? .leading : .trailing,type.isAccessibilitySize ? 0 : 16)
    }

    private func messageIdentity(_ appearance:LauncherChatPlayerAppearance,id:Int64) -> some View {
        Button { openPlayer(id) } label: {
            ChatIdentity(appearance:appearance).contentShape(Rectangle())
        }
    }

    private func messageTime(_ date:Date) -> some View {
        Text(date,style:.time).font(.caption2).foregroundStyle(.white.opacity(0.76))
    }

    private func playerActions(_ id:Int64) -> AnyView? {
        guard model.signedIn, !model.chatBlocked,
              let message=model.messages.first(where:{ $0.id==id }),
              message.user_id != model.myID, message.chat_blocked != true else { return nil }
        let peer=ChatSocialPeer(id:message.user_id,nickname:message.nickname,
                               friends:nil,outgoing:nil,thread:nil)
        return AnyView(ChatPlayerSocialActions(model:model,peer:peer,openChat:{ openPrivateChat(peer) })
            .id(peer.id))
    }

    private func openPrivateChat(_ peer:ChatSocialPeer) {
        guard model.signedIn, !model.chatBlocked, peer.id != model.myID else { return }
        socialPeer=peer; socialOpen=true; route = .feed; composing=false
    }

    private func openPlayer(_ id:Int64) {
        composing=false; player=nil; assistantPlayer=nil; unavailable=false; route = .player(id)
    }

    private var composer: some View {
        VStack(spacing:4) {
            Text("Сообщения видны всем, включая гостей").font(.caption2)
                .foregroundStyle(.white.opacity(0.86))
                .lineLimit(full ? 3 : 2)
            HStack(spacing:6) {
                TextField("Сообщение",text:$model.draft,axis:.vertical)
                    .focused($composing).lineLimit(1...2)
                    .font(.body.weight(.regular)).textFieldStyle(.plain)
                    .onChange(of:model.draft) { _, text in
                        if text.count > 500 { model.draft=String(text.prefix(500)) }
                    }
                    .padding(.horizontal,14).frame(minHeight:44)
                    .background(.white.opacity(0.12),in:RoundedRectangle(cornerRadius:22))
                    .accessibilityIdentifier("launcher-chat-draft")
                    .assistantEndpoint(.composer) { action in
                        guard case .publicChat(let body,_) = action, model.draft.isEmpty,
                              !model.working, model.signedIn, !model.chatBlocked, model.beforePageID == nil,
                              route == .feed, !socialOpen else { return "Черновик или состояние чата изменились." }
                        model.draft = body
                        return nil
                    }
                Button {
                    let message=model.draft
                    Task {
                        if await model.send(message), model.draft == message { model.draft="" }
                    }
                } label: {
                    Image(systemName:"arrow.up").font(.headline.bold())
                        .frame(width:44,height:44).background(Lagoon.play,in:Circle())
                }
                .accessibilityLabel("Отправить сообщение")
                .assistantEndpoint(.send) { action in
                    guard case .publicChat(let body,true) = action, model.draft == body,
                          !model.working, model.signedIn, !model.chatBlocked, model.beforePageID == nil,
                          model.profile != nil, route == .feed, !socialOpen else { return "Отправка недоступна. Проверь черновик." }
                    let owner = model.myID
                    Task { @MainActor in
                        guard model.myID == owner, model.draft == body, UIApplication.shared.applicationState == .active else { return }
                        let accepted = await model.send(body)
                        guard model.myID == owner else { return }
                        if accepted {
                            if model.draft == body { model.draft = "" }
                            model.note = "Сообщение отправлено в общий чат."
                        } else if model.problem == nil {
                            model.note = "Отправка не подтверждена. Проверь ленту перед повтором."
                        }
                    }
                    return nil
                }
                .disabled(model.working || model.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal,10).padding(.vertical,6)
        .background(Lagoon.night.opacity(0.92))
    }
}
