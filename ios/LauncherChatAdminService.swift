import Foundation

enum ChatAdminRight: String, CaseIterable, Identifiable, Sendable {
    case stats, reports, review, hideReported = "hide_reported", hide, hidden, restore, block, blocked, unblock
    var id: String { rawValue }
    var title: String {
        switch self {
        case .stats: "Смотреть статистику"
        case .reports: "Читать жалобы"
        case .review: "Закрывать жалобы"
        case .hideReported: "Скрывать при закрытии жалобы"
        case .hide: "Скрывать сообщения из чата"
        case .hidden: "Читать скрытые сообщения"
        case .restore: "Возвращать скрытые сообщения"
        case .block: "Запрещать отправку в чат"
        case .blocked: "Видеть список блокировок"
        case .unblock: "Снимать блокировки чата"
        }
    }

    var requires: [Self] {
        switch self {
        case .review: [.reports]
        case .hideReported: [.reports,.review]
        case .restore: [.hidden]
        case .unblock: [.blocked]
        default: []
        }
    }
}

struct ChatAdminStats: Decodable, Sendable {
    let players: Int
    let visible: Int
    let hidden: Int
    let open_reports: Int
    let blocked: Int?
}

struct ChatAdminEntry: Decodable, Identifiable, Sendable {
    let id: Int64
    let nickname: String
    let created_at: Date
    let body: String?
    let total: Int?
    let reason: String?
    let mine: Bool?
    let chat_blocked: Bool?
    let moderated_at: Date?
    let guest_visible: Bool?
}

enum ChatOwnerCrown: String, CaseIterable, Sendable {
    case creator = "Создатель"
    case cofounder = "Сооснователь"
    case none = "Без короны"

    var prefix: String? { self == .none ? nil : rawValue }
}

struct ChatAdminPerson: Decodable, Identifiable, Sendable {
    let id: UUID
    let nickname: String
    var capabilities: [String]
    let prefix: String?
    let is_tester: Bool?
}

struct ChatAdminAction: Sendable {
    enum Kind: Sendable {
        case dismiss, reviewHide, hide, restore, block, unblock
        case permission(UUID,ChatAdminRight,Bool)
    }
    let kind: Kind
    let nickname: String
    let id: Int64
    let excerpt: String

    init(_ kind:Kind, message:LauncherChatMessage) {
        self.kind=kind
        nickname=message.nickname
        id=message.id
        excerpt=String(message.body.prefix(90))
    }
    init(_ kind:Kind, entry:ChatAdminEntry) {
        self.kind=kind
        nickname=entry.nickname
        id=entry.id
        excerpt=String((entry.body ?? "").prefix(90))
    }
    init(person:ChatAdminPerson, permission:ChatAdminRight) {
        kind = .permission(person.id,permission,!person.capabilities.contains(permission.rawValue))
        nickname=person.nickname
        id=0
        excerpt=person.id.uuidString
    }
    var title: String {
        switch kind {
        case .dismiss: "Закрыть жалобу"
        case .reviewHide: "Скрыть и закрыть жалобу"
        case .hide: "Скрыть для всех"
        case .restore: "Вернуть сообщение"
        case .block: "Заблокировать в чате"
        case .unblock: "Разблокировать в чате"
        case .permission(_,_,let enable): enable ? "Выдать право" : "Отозвать право"
        }
    }
    var explanation: String {
        let detail: String
        switch kind {
        case .dismiss: detail="Сообщение останется в чате."
        case .hide,.reviewHide: detail="Игроки и гости больше не увидят это сообщение. Автор увидит отметку о скрытии."
        case .restore: detail="Сообщение снова увидят те, кому оно было доступно."
        case .block: detail="Игрок сможет читать чат и играть, но не сможет писать. Старые сообщения останутся."
        case .unblock: detail="Игрок снова сможет писать. Скрытые сообщения останутся скрытыми."
        case .permission(_,let permission,_): detail=permission.title
        }
        let target = excerpt.isEmpty ? nickname : nickname + " · " + excerpt
        return target + "\n\n" + detail
    }
}

extension LauncherChatModel {
    var legacyModeration: Bool { canModerate && profile?.capabilities == nil }
    var managesPermissions: Bool { canModerate && profile?.is_owner == true }
    func allows(_ right:ChatAdminRight) -> Bool {
        guard canModerate else { return false }
        if legacyModeration { return [.stats,.reports,.review,.hideReported].contains(right) }
        return profile?.capabilities?.contains(right.rawValue) == true
    }

    private struct PageRequest: Encodable {
        let p_section: String
        let p_before_id: Int64?
    }

    func adminStats() async throws -> ChatAdminStats {
        if legacyModeration {
            let page=try await adminQueue(before:nil)
            return ChatAdminStats(players:page.players,visible:page.visible,hidden:page.hidden,
                                  open_reports:page.open_reports,blocked:nil)
        }
        return try await adminRPC("chat_admin_page",body:PageRequest(p_section:"stats",p_before_id:nil),
                                  as:ChatAdminStats.self)
    }

    func adminEntries(_ scope:ChatAdminRight,before:Int64?) async throws -> [ChatAdminEntry] {
        if legacyModeration {
            let page=try await adminQueue(before:before)
            return page.reports.map {
                ChatAdminEntry(id:$0.id,nickname:$0.nickname,created_at:$0.created_at,body:$0.body,
                               total:$0.total,reason:$0.reason,mine:nil,chat_blocked:nil,
                               moderated_at:nil,guest_visible:nil)
            }
        }
        return try await adminRPC("chat_admin_page",body:PageRequest(p_section:scope.rawValue,p_before_id:before),
                                  as:[ChatAdminEntry].self)
    }

    private struct Directory: Encodable {
        let p_query: String
        let p_before_id: UUID?
        let p_staff_only: Bool
    }
    func adminPeople(search:String, staffOnly:Bool, before:UUID?) async throws -> [ChatAdminPerson] {
        let query=Directory(p_query:search,p_before_id:before,p_staff_only:staffOnly)
        return try await adminRPC("chat_admin_people",body:query,as:[ChatAdminPerson].self)
    }

    private struct CrownChange: Encodable {
        let p_user_id: UUID
        let p_prefix: String?

        enum CodingKeys: String, CodingKey { case p_user_id, p_prefix }
        func encode(to encoder: Encoder) throws {
            var body=encoder.container(keyedBy:CodingKeys.self)
            try body.encode(p_user_id,forKey:.p_user_id)
            if let p_prefix { try body.encode(p_prefix,forKey:.p_prefix) }
            else { try body.encodeNil(forKey:.p_prefix) }
        }
    }

    func setOwnerCrown(user:UUID,crown:ChatOwnerCrown) async throws -> Bool {
        guard managesPermissions else { throw CancellationError() }
        let changed=try await adminRPC("chat_owner_set_prefix",
            body:CrownChange(p_user_id:user,p_prefix:crown.prefix),as:Bool.self)
        if changed { await invalidateModeratedFeed(removing:nil) }
        return changed
    }

    private struct DecorationChange: Encodable {
        let p_user_id: UUID
        let p_prefix: String?
        let p_is_tester: Bool
        let p_keep_prefix: Bool

        enum CodingKeys: String, CodingKey { case p_user_id, p_prefix, p_is_tester, p_keep_prefix }
        func encode(to encoder: Encoder) throws {
            var body=encoder.container(keyedBy:CodingKeys.self)
            try body.encode(p_user_id,forKey:.p_user_id)
            if let p_prefix { try body.encode(p_prefix,forKey:.p_prefix) }
            else { try body.encodeNil(forKey:.p_prefix) }
            try body.encode(p_is_tester,forKey:.p_is_tester)
            try body.encode(p_keep_prefix,forKey:.p_keep_prefix)
        }
    }

    func setOwnerDecorations(user: UUID,prefix: String?,tester: Bool,keepPrefix: Bool) async throws -> Bool {
        guard managesPermissions else { throw CancellationError() }
        let changed = try await adminRPC("chat_owner_set_decorations",
            body:DecorationChange(p_user_id:user,p_prefix:prefix,p_is_tester:tester,p_keep_prefix:keepPrefix),as:Bool.self)
        if changed { await invalidateModeratedFeed(removing:nil) }
        return changed
    }

    private struct TesterChange: Encodable {
        let p_user_id: UUID
        let p_enabled: Bool
    }

    func setTesterBadge(user:UUID,enabled:Bool) async throws -> Bool {
        guard managesPermissions else { throw CancellationError() }
        let changed=try await adminRPC("chat_owner_set_tester",
            body:TesterChange(p_user_id:user,p_enabled:enabled),as:Bool.self)
        if changed { await invalidateModeratedFeed(removing:nil) }
        return changed
    }

    private struct Change: Encodable {
        let p_user_id: UUID
        let p_capability: String
        let p_enabled: Bool
    }
    private struct Action: Encodable {
        let p_action: String
        let p_id: Int64
    }

    func moderate(_ request:ChatAdminAction) async throws -> Bool {
        let right: ChatAdminRight
        switch request.kind {
        case .permission(let user,let permission,let enable):
            let change=Change(p_user_id:user,p_capability:permission.rawValue,p_enabled:enable)
            return try await adminRPC("chat_admin_capability",body:change,as:Bool.self)
        case .dismiss: return try await review(request.id,hide:false)
        case .reviewHide: return try await review(request.id,hide:true)
        case .hide: right = .hide
        case .restore: right = .restore
        case .block: right = .block
        case .unblock: right = .unblock
        }
        let action=Action(p_action:right.rawValue,p_id:request.id)
        let changed=try await adminRPC("chat_admin_action",body:action,as:Bool.self)
        if changed { await invalidateModeratedFeed(removing:right == .hide ? request.id : nil) }
        return changed
    }
}
