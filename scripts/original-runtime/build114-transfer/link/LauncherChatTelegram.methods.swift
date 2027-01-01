
// The same already-authenticated account and no-redirect transport as Chat.
// Never send account UUID, Google token, or bridge secret to Telegram.
struct HorizonTelegramLinkCode: Decodable {
    let ok: Bool
    let link_code: String
    let expires_in: Int
}

// Informational only: no feature gates, purchase actions or persistent client grants.
enum HorizonPlanReport: Equatable {
    case unknown
    case free
    case premiumUntil(Date)
    case premiumLifetime
}

private struct HorizonTelegramStatus: Decodable {
    let ok: Bool
    let linked: Bool
    let tier: String?
    let premium: Bool?
    let lifetime: Bool?
    let expiresAt: String?
    let remainingDays: Int?

    enum CodingKeys: String, CodingKey {
        case ok, linked, tier, premium, lifetime
        case expiresAt = "expires_at"
        case remainingDays = "remaining_days"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decode(Bool.self, forKey: .ok)
        linked = try c.decode(Bool.self, forKey: .linked)
        // Keep the existing link exchange usable if optional plan fields are
        // missing/malformed. Such values can never become a paid plan.
        remainingDays = try? c.decode(Int.self, forKey: .remainingDays)
        tier = try? c.decode(String.self, forKey: .tier)
        premium = try? c.decode(Bool.self, forKey: .premium)
        lifetime = try? c.decode(Bool.self, forKey: .lifetime)
        if let text = try? c.decode(String.self, forKey: .expiresAt) { expiresAt = text }
        else if (try? c.decodeNil(forKey: .expiresAt)) == true { expiresAt = nil }
        else { expiresAt = "" } // required field absent, or neither null nor string
    }

    func report(at now: Date) -> HorizonPlanReport {
        guard ok else { return .unknown }
        // Free may still have the timestamp of a previous, expired grant.
        if tier == "free", premium == false, lifetime == false { return .free }
        guard tier == "premium", premium == true else { return .unknown }
        if lifetime == true, expiresAt == nil { return .premiumLifetime }
        guard lifetime == false, let expiresAt, !expiresAt.isEmpty else { return .unknown }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fraction = iso.date(from: expiresAt)
        iso.formatOptions = [.withInternetDateTime]
        guard let expiry = fraction ?? iso.date(from: expiresAt) else { return .unknown }
        return expiry > now ? .premiumUntil(expiry) : .free
    }
}

extension LauncherChatModel {
    var horizonPlanSession: UUID { generation }

    private func telegramRequest<T: Decodable>(_ operation: String, as type: T.Type) async throws -> T {
        guard let transport, let actor = myID else { throw ChatFailure.response(401, "") }
        let epoch = generation
        let bearer = try await access()
        try Task.checkCancellation()
        guard generation == epoch, myID == actor else { throw CancellationError() }
        let data = try await transport.request(["functions", "v1", "hpe-premium-bridge"],
                    body: JSONEncoder().encode(["op": operation]), bearer: bearer)
        try Task.checkCancellation()
        guard generation == epoch, myID == actor else { throw CancellationError() }
        return try transport.decode(type, from: data)
    }

    // A one-shot, account-bound read, not a local entitlement. Never cached,
    // persisted or passed into the game. Existing foreground/link refreshes use
    // this same request. A network error supplies no plan to the caller.
    func fetchHorizonAccountReport() async throws -> (account: UUID, linked: Bool, plan: HorizonPlanReport, remainingDays: Int?) {
        guard let actor = myID else { throw ChatFailure.response(401, "") }
        let epoch = generation
        let value = try await telegramRequest("app_status", as: HorizonTelegramStatus.self)
        try Task.checkCancellation()
        guard generation == epoch, myID == actor else { throw CancellationError() }
        guard value.ok else { throw ChatFailure.signature }
        telegramLinkedAccount = value.linked ? actor : nil
        return (actor, value.linked, value.report(at: Date()), value.remainingDays.flatMap { $0 >= 0 ? $0 : nil })
    }

    func refreshTelegramConnection() async throws -> Bool {
        guard let actor = myID else { return false }
        let epoch = generation
        let value = try await fetchHorizonAccountReport()
        try Task.checkCancellation()
        guard generation == epoch, myID == actor, value.account == actor else { throw CancellationError() }
        return value.linked
    }

    func issueTelegramLinkCode() async throws -> HorizonTelegramLinkCode {
        let reply = try await telegramRequest("issue_link", as: HorizonTelegramLinkCode.self)
        guard reply.ok, reply.expires_in == 300, reply.link_code.utf8.count == 48,
              reply.link_code.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw ChatFailure.signature }
        return reply
    }
}
