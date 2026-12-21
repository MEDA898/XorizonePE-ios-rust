import SwiftUI

private enum AdminSection: String, CaseIterable, Identifiable {
    case stats, registeredAccounts, reports, privateReports, hidden, blocked, permissions, tools, wallpaper
    var id: String { rawValue }
    var title: String {
        switch self {
        case .stats: "Статистика"
        case .registeredAccounts: "Аккаунты"
        case .reports: "Жалобы"
        case .privateReports: "Личные жалобы"
        case .hidden: "Скрытые"
        case .blocked: "Блокировки"
        case .permissions: "Права"
        case .tools: "Мой доступ"
        case .wallpaper: "Обои"
        }
    }
    var symbol: String {
        switch self {
        case .stats: "chart.bar.fill"
        case .registeredAccounts: "person.crop.rectangle.stack"
        case .reports: "flag.fill"
        case .privateReports: "lock.bubble.fill"
        case .hidden: "eye.slash.fill"
        case .blocked: "lock.fill"
        case .permissions: "person.badge.key.fill"
        case .tools: "shield.lefthalf.filled"
        case .wallpaper: "photo"
        }
    }
}

struct ChatAdminDesk<Handle: View>: View {
    @ObservedObject var model: LauncherChatModel
    let close: () -> Void
    let handle: Handle
    let size: CGSize
    var openRights = false
    @Environment(\.dynamicTypeSize) private var type
    @State private var selected: AdminSection?
    @State private var metrics: ChatAdminStats?
    @State private var entries: [ChatAdminEntry] = []
    @State private var people: [ChatAdminPerson] = []
    @State private var person: ChatAdminPerson?
    @State private var search=""
    @State private var submitted=""
    @State private var staffOnly=false
    @State private var more=false
    @State private var request: UUID?
    @State private var issue: String?
    @State private var status: String?
    @State private var confirmation: ChatAdminAction?
    @State private var changing=false
    @State private var decorationDrafts: [UUID:DecorationDraft] = [:]
    @State private var savedDecorations: [UUID:DecorationDraft] = [:]

    private struct DecorationDraft: Equatable {
        var prefix: String?
        var tester: Bool
        var keepsPrefix: Bool
        init(prefix: String?, tester: Bool) {
            let legacyTester = ["тестер","tester"].contains(prefix?.lowercased() ?? "")
            self.prefix = legacyTester ? nil : prefix
            self.tester = tester || legacyTester
            // Normalize old Tester-in-prefix records into the independent flag on saving.
            self.keepsPrefix = !legacyTester
        }
    }
    @State private var privateReviewer=false
    @FocusState private var searching: Bool

    private var sections: [AdminSection] {
        AdminSection.allCases.filter { item in
            if item == .permissions || item == .registeredAccounts { return model.managesPermissions }
            if item == .privateReports { return privateReviewer }
            if let right=ChatAdminRight(rawValue:item.rawValue) { return model.allows(right) }
            return true
        }
    }
    private var section: AdminSection {
        if let selected, sections.contains(selected) { return selected }
        if openRights && sections.contains(.permissions) { return .permissions }
        return sections.first ?? .tools
    }
    private var busy: Bool { request != nil || changing }

    var body: some View {
        VStack(spacing:0) {
            header.layoutPriority(2)
            tabs.layoutPriority(1)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    if let issue {
                        Text(issue).font(.footnote.weight(.medium)).padding(8)
                            .background(Lagoon.night,in:RoundedRectangle(cornerRadius:12))
                    }
                    if let status {
                        Label(status,systemImage:"checkmark.circle.fill").font(.footnote)
                            .padding(8).background(Lagoon.night,in:RoundedRectangle(cornerRadius:12))
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                    content
                    if busy {
                        ProgressView("Обновление…").tint(.white).frame(maxWidth:.infinity)
                    } else if more && person == nil {
                        Button("Показать ещё") { Task { await load(append:true) } }
                            .launcherAction(.panorama)
                    }
                }
                .padding(12).padding(.bottom,40).frame(maxWidth:760)
            }
            .scrollDismissesKeyboard(.interactively)
            .id(section.rawValue + (person?.id.uuidString ?? ""))
            .refreshable { if !busy { await refresh() } }
        }
        .task(id:section) { await load() }
        .task(id:model.myID) {
            privateReviewer=false
            while !Task.isCancelled {
                let allowed=await model.canReviewPrivateReports()
                guard !Task.isCancelled else { return }
                privateReviewer=allowed
                if !allowed && selected == .privateReports { switchTo(.reports) }
                do { try await Task.sleep(for:.seconds(30)) } catch { return }
            }
        }
        .alert(confirmation?.title ?? "",isPresented:Binding(get:{ confirmation != nil },
            set:{ if !$0 { confirmation=nil } }),presenting:confirmation) { action in
                Button(action.title,role:.destructive) { Task { await apply(action) } }
                Button("Отмена",role:.cancel) {}
            } message: { Text(verbatim:$0.explanation) }
    }

    private var header: some View {
        HStack(spacing:2) {
            Text("Админ-панель")
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength:0)
            handle
            Spacer(minLength:0)
            if searching {
                Button { searching=false } label: {
                    Image(systemName:"keyboard.chevron.compact.down").frame(width:44,height:44)
                }.accessibilityLabel("Скрыть клавиатуру")
            } else if section != .wallpaper && section != .registeredAccounts {
                Button { Task { await refresh() } } label: {
                    Image(systemName:"arrow.clockwise").frame(width:44,height:44)
                }.disabled(busy).accessibilityLabel("Обновить раздел")
            }
            Button(action:close) { Image(systemName:"xmark").frame(width:44,height:44) }
                .accessibilityLabel("Закрыть админ-панель")
        }.padding(.horizontal,10).background(Lagoon.night.opacity(0.9))
    }

    private var tabs: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:6) {
                    ForEach(sections) { item in
                        Button { switchTo(item) } label: {
                            Label(item.title,systemImage:item.symbol).font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal:true,vertical:false)
                                .padding(.horizontal,12).frame(minHeight:44)
                                .background(item == section ? Lagoon.blue.opacity(0.78) : .clear,in:Capsule())
                                .contentShape(Rectangle())
                        }.accessibilityAddTraits(item == section ? .isSelected : [])
                            .id(item)
                    }
                }.padding(.horizontal,8).padding(.vertical,4)
            }.disabled(changing).accessibilityIdentifier("launcher-chat-admin-tabs").onChange(of:section) { _,next in reader.scrollTo(next) }
        }.background(Lagoon.night.opacity(0.78))
    }

    @ViewBuilder private var content: some View {
        switch section {
        case .stats:
            if let metrics {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:type.isAccessibilitySize ? 220 : 132))],spacing:10) {
                    metric("Профили","person.2",metrics.players)
                    metric("В ленте","bubble.left.and.bubble.right",metrics.visible)
                    metric("Новые жалобы","flag",metrics.open_reports)
                    metric("Скрыто","eye.slash",metrics.hidden)
                    if let total=metrics.blocked { metric("Блокировки чата","lock",total) }
                }
            }
            if model.allows(.stats) { ReleaseLaunchStatsCard(model:model).id(model.myID) }
        case .registeredAccounts:
            if model.managesPermissions { ReleaseOwnerDirectory(model:model).id(model.myID) }
        case .privateReports:
            if privateReviewer { ChatDMReportQueue(model:model).id(model.myID) }
        case .reports,.hidden,.blocked:
            heading(section == .hidden ? "Скрыто модерацией" :
                    (section == .blocked ? "Заблокированы в общем чате" : "Открытые жалобы"))
            if entries.isEmpty && !busy && issue == nil {
                Text(section == .reports ? "Новых жалоб нет" : "Список пуст")
                    .padding(10).background(Lagoon.night.opacity(0.84),in:Capsule())
            }
            ForEach(entries) { entry in
                moderationCard(entry).disabled(busy)
            }
        case .permissions:
            if let person { permissionEditor(person) }
            else {
                if let profile=model.profile {
                    badgeActions(id:profile.user_id,nickname:profile.nickname,prefix:profile.prefix,tester:profile.is_tester == true)
                }
                directory
            }
        case .wallpaper:
            ChatAdminBackgroundSettings()
        case .tools:
            VStack(alignment:.leading,spacing:12) {
                Text(model.managesPermissions ? "Владелец" : "Мои права").font(.headline)
                if model.allows(.hide) || model.allows(.block) {
                    Text("В общем чате откройте меню «…» у сообщения игрока и выберите действие модерации.")
                }
                ForEach(ChatAdminRight.allCases.filter { model.allows($0) }) { right in
                    Label(right.title,systemImage:"checkmark.circle").font(.subheadline)
                }
                Text("Личные скрытия и блокировки в настройках чата меняют только вашу ленту.").font(.footnote)
            }.adminCard()
        }
    }

    private func heading(_ text:String) -> some View {
        Text(text).font(.headline).accessibilityAddTraits(.isHeader)
            .padding(.horizontal,10).padding(.vertical,6)
            .background(Lagoon.night.opacity(0.85),in:RoundedRectangle(cornerRadius:12))
    }

    private func metric(_ title:String,_ symbol:String,_ value:Int) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Image(systemName:symbol).foregroundStyle(Lagoon.ice).accessibilityHidden(true)
            Text(value,format:.number).font(.title.bold().monospacedDigit()).minimumScaleFactor(0.75)
            Text(title).font(.footnote)
        }.adminCard().accessibilityElement(children:.combine)
    }

    private func moderationCard(_ item:ChatAdminEntry) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text(verbatim:item.nickname).font(.headline).foregroundStyle(Lagoon.ice)
            if item.chat_blocked == true { ChatBanBadge() }
            if let body=item.body {
                Text(verbatim:body).font(.body.weight(.regular)).fixedSize(horizontal:false,vertical:true)
            }
            Text(item.created_at,format:.dateTime.day().month().year().hour().minute()).font(.caption)
            if let hidden=item.moderated_at {
                Text("Скрыто \(hidden.formatted(date:.abbreviated,time:.shortened))").font(.footnote)
                Text(item.guest_visible == true ? "Было доступно гостям" : "Только для вошедших игроков").font(.footnote)
            }
            if let total=item.total {
                Text("Жалоб · \(total)").font(.subheadline.bold())
                if let reason=item.reason {
                    Text(verbatim:reason == "other" ? "Причина не указана" : reason).font(.footnote)
                }
            }
            if item.mine == true {
                Text("Жалобу на ваше сообщение должен рассмотреть другой модератор.").font(.footnote)
            } else if section == .reports {
                if model.allows(.review) {
                    actionButton(.dismiss,item)
                    if model.allows(.hideReported) || model.allows(.hide) { actionButton(.reviewHide,item) }
                } else if model.allows(.hide) { actionButton(.hide,item) }
                if model.allows(.block) && item.chat_blocked != true { actionButton(.block,item) }
            } else if section == .hidden && model.allows(.restore) {
                actionButton(.restore,item)
            } else if section == .blocked && model.allows(.unblock) {
                actionButton(.unblock,item)
            }
        }.adminCard()
    }

    private func actionButton(_ kind:ChatAdminAction.Kind,_ item:ChatAdminEntry) -> some View {
        let request=ChatAdminAction(kind,entry:item)
        return Button { confirmation=request } label: {
            Text(request.title).font(.subheadline.bold())
                .frame(maxWidth:.infinity,minHeight:44).background(Frost(radius:13))
        }
    }

    private var directory: some View {
        VStack(alignment:.leading,spacing:10) {
            heading("Права модераторов")
            VStack(alignment:.leading,spacing:8) {
                Toggle("Только с правами",isOn:$staffOnly)
                    .onChange(of:staffOnly) { _,_ in Task { await load() } }
                HStack {
                    TextField("Поиск по нику",text:$search)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).focused($searching)
                        .submitLabel(.search).onSubmit { findPeople() }
                        .onChange(of:search) { _,value in
                            if value.count>24 { search=String(value.prefix(24)) }
                        }
                    Button(action:findPeople) {
                        Image(systemName:"magnifyingglass").frame(width:44,height:44)
                    }.accessibilityLabel("Найти игрока")
                }
            }.adminCard().disabled(busy)
            if people.isEmpty && !busy {
                Text(staffOnly ? "Список пуст. Выключите фильтр, чтобы выбрать игрока." : "Игрок не найден.")
                    .font(.subheadline).adminCard()
            }
            ForEach(people) { player in
                Button {
                    searching=false; person=player; status=nil
                } label: {
                    HStack {
                        VStack(alignment:.leading) {
                            Text(verbatim:player.nickname).font(.headline)
                            Text("Прав · \(player.capabilities.count)").font(.footnote)
                        }
                        Spacer()
                        Image(systemName:"chevron.right")
                    }.adminCard()
                }.disabled(busy)
            }
        }
    }

    private func permissionEditor(_ player:ChatAdminPerson) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Button("К списку",systemImage:"chevron.left") {
                person=nil; status=nil
                Task { await load() }
            }.frame(minHeight:44)
            Text(verbatim:player.nickname).font(.headline)
            Text(verbatim:player.id.uuidString).font(.caption.monospaced())
            badgeActions(id:player.id,nickname:player.nickname,prefix:player.prefix,tester:player.is_tester == true)
            ForEach(ChatAdminRight.allCases) { right in
                let enabled=player.capabilities.contains(right.rawValue)
                let missing=right.requires.filter { !player.capabilities.contains($0.rawValue) }
                Button {
                    confirmation=ChatAdminAction(person:player,permission:right)
                } label: {
                    HStack(spacing:10) {
                        Image(systemName:enabled ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(enabled ? Lagoon.ice : .white)
                        VStack(alignment:.leading,spacing:3) {
                            Text(right.title).font(.subheadline)
                            if !missing.isEmpty {
                                Text("Также нужно «\(missing.map(\.title).joined(separator:"», «"))»").font(.caption)
                            }
                        }
                        Spacer(minLength:0)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }
                .accessibilityValue(enabled ? "Выдано" : "Не выдано")
                .accessibilityHint(enabled ? "Отозвать право" : "Выдать право")
                .accessibilityIdentifier("admin.right.\(right.rawValue)")
            }
        }.adminCard().disabled(busy)
    }

    private func badgeActions(id:UUID,nickname:String,prefix:String?,tester:Bool) -> some View {
        let current = savedDecorations[id] ?? DecorationDraft(prefix:prefix,tester:tester)
        let draft = decorationDrafts[id] ?? current
        return VStack(alignment:.leading,spacing:7) {
            Text("Префиксы · " + nickname).font(.footnote.weight(.semibold))
            Text("Можно выбрать одну корону и отдельно значок «Тестер». Префиксы не дают прав.")
                .font(.caption).foregroundStyle(PanelLook.dim)
            ForEach(ChatOwnerCrown.allCases,id:\.self) { crown in
                Button {
                    var updated = draft
                    updated.prefix = crown.prefix
                    updated.keepsPrefix = false
                    decorationDrafts[id] = updated
                } label: {
                    Label(crown.rawValue,systemImage:draft.prefix == crown.prefix ? "checkmark.circle.fill" : "circle")
                        .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(draft.prefix == crown.prefix ? .isSelected : [])
            }
            Toggle("Значок «Тестер»",isOn:Binding(get:{draft.tester},set:{ enabled in
                var updated = draft
                updated.tester = enabled
                decorationDrafts[id] = updated
            }))
            if draft.prefix == nil && !draft.tester {
                Text("Предпросмотр: без префиксов").font(.caption)
            } else {
                HStack(spacing:6) {
                    Text("Предпросмотр:").font(.caption)
                    ChatPrefixLabels(prefix:draft.prefix,tester:draft.tester)
                }
            }
            Button("Сохранить префиксы") {
                Task { await saveDecorations(id:id,nickname:nickname,draft:draft) }
            }.launcherAction(.panorama,primary:true).disabled(decorationDrafts[id] == nil)
                .accessibilityIdentifier("admin.player.save-decorations")
        }.disabled(changing || busy)
    }

    private func saveDecorations(id:UUID,nickname:String,draft:DecorationDraft) async {
        guard model.managesPermissions,!changing,!busy else { return }
        changing=true; issue=nil; status=nil
        defer { changing=false }
        do {
            let changed=try await model.setOwnerDecorations(user:id,prefix:draft.prefix,
                tester:draft.tester,keepPrefix:draft.keepsPrefix)
            guard model.managesPermissions else { return }
            savedDecorations[id]=draft
            decorationDrafts[id]=nil
            status = changed ? "Префиксы обновлены · " + nickname : "Префиксы уже в нужном состоянии"
        } catch is CancellationError {} catch { issue=error.localizedDescription }
    }

    private func switchTo(_ item:AdminSection) {
        guard section != item else { return }
        request=nil; person=nil; metrics=nil; entries=[]; people=[]; more=false
        issue=nil; status=nil; confirmation=nil; searching=false
        selected=item
    }

    private func findPeople() {
        searching=false
        Task { await load() }
    }

    private func refresh() async {
        person=nil; status=nil; searching=false
        await load()
    }

    private func load(append:Bool = false) async {
        let ticket=UUID()
        request=ticket; issue=nil
        defer { if request == ticket { request=nil } }
        do {
            switch section {
            case .stats:
                let next=try await model.adminStats()
                guard request == ticket else { return }
                metrics=next
            case .reports,.hidden,.blocked:
                guard let right=ChatAdminRight(rawValue:section.rawValue) else { return }
                let next=try await model.adminEntries(right,before:append ? entries.last?.id : nil)
                guard request == ticket else { return }
                entries=append ? entries+next : next
                more=next.count == 40
            case .permissions:
                if !append { submitted=search.trimmingCharacters(in:.whitespacesAndNewlines) }
                let next=try await model.adminPeople(search:submitted,staffOnly:staffOnly,before:append ? people.last?.id : nil)
                guard request == ticket else { return }
                people=append ? people+next : next
                more=next.count == 40
            case .wallpaper,.tools,.privateReports,.registeredAccounts: break
            }
        } catch is CancellationError {} catch {
            guard request == ticket else { return }
            issue=error.localizedDescription
            entries=[]; metrics=nil; people=[]; more=false
        }
    }

    private func apply(_ action:ChatAdminAction) async {
        guard !changing else { return }
        if case .unblock = action.kind {
            request=nil
        } else if request != nil {
            return
        }
        changing=true; issue=nil; status=nil
        defer { changing=false }
        do {
            let changed=try await model.moderate(action)
            if case .permission(let uid,let permission,let enabled)=action.kind,
               var current=person, current.id == uid, changed {
                current.capabilities.removeAll { $0 == permission.rawValue }
                if enabled { current.capabilities.append(permission.rawValue) }
                person=current
            } else {
                person=nil
                await load()
            }
            status=changed ? "Готово · \(action.nickname)" : "Данные уже изменились. Обновите список."
        } catch is CancellationError {} catch { issue=error.localizedDescription }
    }
}

private extension View {
    func adminCard() -> some View {
        padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(Lagoon.night.opacity(0.84),in:RoundedRectangle(cornerRadius:17,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:17).strokeBorder(Lagoon.edge).allowsHitTesting(false))
    }
}
