import Foundation

enum AssistantAdminFailure: String, LocalizedError {
    case denied = "Недостаточно прав для этого действия."
    case missing = "Не нашёл одну проверенную запись с таким точным ником. Проверь ник и доступные записи в админ-панели."
    case message = "На текущей странице нет доступного сообщения этого игрока. Открой чат на нужной странице."
    case changed = "Поменялись права, аккаунт или запись игрока. Запроси действие заново."
    case unchanged = "Сервер не подтвердил изменение. Проверь состояние в админ-панели."
    var errorDescription: String? { rawValue }
}

@MainActor
enum AssistantAdminService {
    struct Checked {
        let target: AssistantAdminTarget
        let moderation: ChatAdminAction?
    }

    static func allowed(_ model:LauncherChatModel, _ intent:AssistantAdminIntent) -> Bool {
        guard model.canModerate, model.signedIn, !model.working else { return false }
        switch intent.change {
        case .block: return model.allows(.block)
        case .unblock: return model.allows(.blocked) && model.allows(.unblock)
        case .tester, .crown: return model.managesPermissions
        }
    }

    static func check(_ intent:AssistantAdminIntent, actor:UUID, model:LauncherChatModel) async throws -> Checked {
        guard actor == model.myID, allowed(model,intent) else { throw AssistantAdminFailure.denied }
        try await model.refreshAdminAccess()
        try Task.checkCancellation()
        guard allowed(model,intent), model.myID == actor, let profile = model.profile, profile.user_id == actor else {
            throw AssistantAdminFailure.denied
        }
        var user = actor, exact = profile.nickname, prefix = profile.prefix, tester = profile.is_tester == true
        var moderation:ChatAdminAction?
        if let name = intent.nickname {
            switch intent.change {
            case .block, .unblock:
                // The authenticated feed binds a public message to its author
                // UUID. The banned list alone has no UUID and is insufficient.
                let messages = try await model.assistantModerationRows()
                let matches = messages.filter { $0.nickname.utf8.elementsEqual(name.utf8) && $0.moderation_hidden != true }
                guard let row = matches.last, row.user_id != actor,
                      Set(matches.map(\.user_id)).count == 1 else { throw AssistantAdminFailure.message }
                user = row.user_id
                exact = row.nickname
                prefix = row.prefix
                tester = row.is_tester == true
                if intent.change == .block {
                    guard row.chat_blocked != true else { throw AssistantAdminFailure.unchanged }
                    moderation = ChatAdminAction(.block,message:row)
                } else {
                    guard row.chat_blocked == true else { throw AssistantAdminFailure.missing }
                    let bans = try await model.adminEntries(.blocked,before:nil).filter { $0.nickname.utf8.elementsEqual(name.utf8) }
                    guard bans.count == 1, let ban = bans.first else { throw AssistantAdminFailure.missing }
                    moderation = ChatAdminAction(.unblock,entry:ban)
                }
            case .tester,.crown:
                let people = try await model.adminPeople(search:name,staffOnly:false,before:nil)
                    .filter { $0.nickname.utf8.elementsEqual(name.utf8) }
                guard people.count == 1, let person = people.first, person.id != actor else { throw AssistantAdminFailure.missing }
                user = person.id
                exact = person.nickname
                prefix = person.prefix
                tester = person.is_tester == true
            }
        } else if !model.managesPermissions { throw AssistantAdminFailure.denied }
        try Task.checkCancellation()
        guard actor == model.myID, allowed(model,intent) else { throw AssistantAdminFailure.changed }
        switch intent.change {
        case .tester(let value) where tester == value: throw AssistantAdminFailure.unchanged
        case .crown(let name,let remove) where (prefix == name) != remove: throw AssistantAdminFailure.unchanged
        case .block,.unblock:
            guard moderation != nil, user != actor else { throw AssistantAdminFailure.denied }
        default: break
        }
        return Checked(target:.init(actor:actor,user:user,exact:exact,record:moderation?.id,
                                    intent:intent,currentPrefix:prefix,currentTester:tester),moderation:moderation)
    }

    static func apply(_ approved:AssistantAdminTarget, model:LauncherChatModel) async throws {
        let current = try await check(approved.intent,actor:approved.actor,model:model)
        try Task.checkCancellation()
        guard current.target == approved, current.target.exact.utf8.elementsEqual(approved.exact.utf8),
              allowed(model,approved.intent), model.myID == approved.actor else { throw AssistantAdminFailure.changed }
        let changed:Bool
        switch approved.intent.change {
        case .crown(let name,let remove):
            guard let crown = ChatOwnerCrown(rawValue:name), crown != .none else { throw AssistantAdminFailure.denied }
            changed = try await model.setOwnerCrown(user:approved.user,crown:remove ? .none : crown)
        case .tester(let on):
            changed = try await model.setTesterBadge(user:approved.user,enabled:on)
        case .block,.unblock:
            guard let action = current.moderation else { throw AssistantAdminFailure.missing }
            changed = try await model.moderate(action)
        }
        guard changed, model.myID == approved.actor else { throw AssistantAdminFailure.unchanged }
    }
}

#if canImport(SwiftUI)
import SwiftUI

private struct AssistantChatKey: EnvironmentKey {
    static let defaultValue: LauncherChatModel? = nil
}
extension EnvironmentValues {
    var assistantChatModel: LauncherChatModel? {
        get { self[AssistantChatKey.self] }
        set { self[AssistantChatKey.self] = newValue }
    }
}

struct AssistantAdminReview: View {
    let intent: AssistantAdminIntent
    let actor: UUID
    @ObservedObject var model: LauncherChatModel
    let finish: (String) -> Void
    @StateObject private var voice = LauncherAssistantSpeech()
    @State private var ticket:AssistantAdminTicket?
    @State private var proof = ""
    @State private var voiceTicket:UUID?
    @State private var operation: Task<Void,Never>?
    @State private var committing = false
    @State private var issue = ""
    @State private var ended = false

    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Label("Проверка в приложении",systemImage:"checkmark.shield").font(.headline)
            if committing {
                ProgressView("Жду ответа сервера…")
            } else if let ticket {
                let target = ticket.target
                Text(target.label).font(.headline)
                Text(verbatim:target.exact).font(.title3.bold())
                Text(verbatim:target.user.uuidString).font(.caption.monospaced())
                if let record = target.record { Text("Запись № " + String(record)).font(.caption) }
                else { Text("Оформление не даёт прав администратора.").font(.caption) }
                Text("Введи точный ник или нажми микрофон и скажи «да».").font(.footnote)
                TextField("Точный ник",text:$proof).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().textFieldStyle(.roundedBorder).disabled(voice.busy)
                Button("Подтвердить ником") { confirm(ticket.id,proof,false) }
                    .disabled(voice.busy || !proof.utf8.elementsEqual(target.exact.utf8))
                Button(voice.busy ? "Завершить запись" : "Подтвердить голосом") {
                    if voice.busy { voice.finishCapture() }
                    else { voiceTicket = ticket.id; voice.begin() }
                }.frame(minHeight:44)
                if let status = voice.status { Text(status).foregroundStyle(.orange) }
                if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            } else { ProgressView("Проверяю права и цель…") }
            Button(committing ? "Закрыть" : "Отмена") { cancel() }.frame(minHeight:44)
        }
        .padding(12).background(Frost(radius:16))
        .task {
            do {
                let checked = try await AssistantAdminService.check(intent,actor:actor,model:model)
                guard !Task.isCancelled, !ended else { return }
                ticket = AssistantAdminTicket(target:checked.target)
                try await Task.sleep(for:.seconds(60))
                if !committing && !Task.isCancelled { end("Срок подтверждения истёк.") }
            } catch { if !Task.isCancelled { fail(error) } }
        }
        .onChange(of:voice.result?.id) { _,_ in
            guard let id = voiceTicket, let result = voice.result else { return }
            voiceTicket = nil
            if result.final { confirm(id,result.text,true) }
            else { issue = "Нужна законченная фраза «да»." }
        }
        .onChange(of:model.myID) { _,_ in cancel() }
        .onChange(of:model.profile) { _,_ in if !committing && !AssistantAdminService.allowed(model,intent) { cancel() } }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)) { _ in cancel() }
        .onDisappear { ended = true; operation?.cancel(); voice.cancel() }
    }

    private func confirm(_ id:UUID,_ value:String,_ spoken:Bool) {
        guard !ended, !committing, UIApplication.shared.applicationState == .active,
              let approved = ticket?.consume(id,actor:model.myID,input:value,voice:spoken) else {
            issue = "Подтверждение не совпало. Действие не выполнено."
            return
        }
        voice.cancel()
        committing = true
        operation = Task { @MainActor in
            do {
                try Task.checkCancellation()
                try await AssistantAdminService.apply(approved,model:model)
                if !Task.isCancelled { end("Сервер подтвердил изменение для " + approved.exact + ".") }
            } catch { if !Task.isCancelled { fail(error) } }
        }
    }

    private func fail(_ error:Error) {
        end((error as? AssistantAdminFailure)?.rawValue ?? "Сервер не подтвердил операцию. Проверь доступ и состояние в админ-панели.")
    }
    private func cancel() { end(committing ? "Результат запроса неизвестен. Проверь состояние в админ-панели." : "Подтверждение отменено.") }
    private func end(_ text:String) {
        guard !ended else { return }
        ended = true
        operation?.cancel()
        voice.cancel()
        finish(text)
    }
}
#endif
