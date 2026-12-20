import Foundation

/// A destination is an engine-owned ID. A social reference is never parsed as
/// a host, world name, path, connection code or command.
enum HorizonDestination: Equatable, Sendable {
  enum Kind: String, Sendable { case world, server }
  case privateWorld(UUID)
  case permittedServer(UUID)
  var kind: Kind {
    switch self {
    case .privateWorld: return .world
    case .permittedServer: return .server
    }
  }
}

struct HorizonGameOffer: Equatable, Sendable {
  let reference: String
  let sender: UUID
  let destination: HorizonDestination
  let issued: Date
  let expires: Date

  static func validReference(_ s: String) -> Bool {
    guard (16...128).contains(s.utf8.count) else { return false }
    return s.utf8.allSatisfy {
      switch $0 {
      case 48...57, 65...90, 97...122, 45, 95, 126: return true
      default: return false
      }
    }
  }

  func valid(at now: Date) -> Bool {
    Self.validReference(reference) && issued <= now && now < expires
      && expires.timeIntervalSince(issued) <= 60
  }
}

struct HorizonAdmission: Equatable, Sendable {
  let offer: HorizonGameOffer
  let inviteID: Int64
  let recipient: UUID
  let attempt: UUID
}

enum HorizonInviteFailure: LocalizedError {
  case unavailable, rejected, expired, busy, notJoined
  var errorDescription: String? {
    switch self {
    case .unavailable: "В этой игровой сессии приглашения недоступны."
    case .rejected: "Нет доступа к этому приглашению."
    case .expired: "Время приглашения истекло."
    case .busy: "Подключение уже выполняется."
    case .notJoined: "Игровая сессия не подтвердила вход."
    }
  }
}

/// The trusted provider must reserve one offer per send, bind it to exactly
/// one accepted social row (ID, sender, recipient and kind), recheck current
/// friendship, blocks, host consent and ACLs, then consume it atomically.
/// The client never supplies an alleged acceptance or treats the ref as access.
@MainActor protocol HorizonInviteResolver: AnyObject {
  func reserve(sender: UUID, destination: HorizonDestination) async throws -> HorizonGameOffer
  func consumeAccepted(reference: String, kind: HorizonDestination.Kind, recipient: UUID)
    async throws -> HorizonAdmission
}

/// Hosts map IDs to live, allowed sessions. A private target must already have
/// explicit host consent and a private transport. No implicit Open to LAN.
/// A join must recheck the permit at admission, obey cancellation/deadline,
/// and publish playing only after the actual player enters the requested level.
@MainActor protocol HorizonJoinRuntime: AnyObject {
  var account: UUID? { get }
  var shareable: HorizonDestination? { get }
  var receiving: Set<HorizonDestination.Kind> { get }
  func permits(_ admission: HorizonAdmission) -> Bool
  func enter(_ admission: HorizonAdmission) async throws
  var playing: HorizonAdmission? { get }
  func cancel(attempt: UUID)
}

@MainActor final class HorizonInviteBridge {
  private let resolver: HorizonInviteResolver
  fileprivate let runtime: HorizonJoinRuntime
  private let now: () -> Date
  private let waitForDeadline: @MainActor (TimeInterval) async throws -> Void
  private var revision: UInt64 = 0
  private var busy = false
  private var entering: UUID?
  private var timedOut: UUID?
  private var used = [String: Date]()

  init(
    resolver: HorizonInviteResolver, runtime: HorizonJoinRuntime,
    now: @escaping () -> Date = Date.init,
    waitForDeadline: @escaping @MainActor (TimeInterval) async throws -> Void = { remaining in
      try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
    }
  ) {
    self.resolver = resolver
    self.runtime = runtime
    self.now = now
    self.waitForDeadline = waitForDeadline
  }

  func invalidate() {
    revision &+= 1
    if let attempt = entering { stopEntering(attempt) }
  }

  private func stopEntering(_ attempt: UUID) {
    guard entering == attempt else { return }
    entering = nil
    runtime.cancel(attempt: attempt)
  }

  private func check(_ player: UUID, _ ticket: UInt64) throws {
    try Task.checkCancellation()
    guard runtime.account == player, revision == ticket else { throw HorizonInviteFailure.rejected }
  }

  func issue(_ kind: HorizonDestination.Kind) async throws -> String {
    guard let player = runtime.account, let destination = runtime.shareable,
      destination.kind == kind
    else {
      throw HorizonInviteFailure.unavailable
    }
    let ticket = revision
    try check(player, ticket)
    let offer = try await resolver.reserve(sender: player, destination: destination)
    try check(player, ticket)
    guard destination == runtime.shareable, offer.sender == player,
      offer.destination == destination,
      HorizonGameOffer.validReference(offer.reference)
    else { throw HorizonInviteFailure.rejected }
    guard offer.valid(at: now()) else { throw HorizonInviteFailure.expired }
    return offer.reference
  }

  func join(kind: HorizonDestination.Kind, reference: String) async throws {
    guard !busy else { throw HorizonInviteFailure.busy }
    guard let player = runtime.account, runtime.receiving.contains(kind), runtime.playing == nil
    else {
      throw HorizonInviteFailure.unavailable
    }
    let start = now()
    used = used.filter { $0.value > start }
    guard HorizonGameOffer.validReference(reference), used[reference] == nil else {
      throw HorizonInviteFailure.rejected
    }
    busy = true
    defer {
      busy = false
      entering = nil
    }
    let ticket = revision
    try check(player, ticket)
    let admission = try await resolver.consumeAccepted(
      reference: reference, kind: kind, recipient: player)
    try check(player, ticket)
    let offer = admission.offer
    guard admission.inviteID > 0, admission.recipient == player, offer.sender != player,
      offer.reference == reference, offer.destination.kind == kind
    else { throw HorizonInviteFailure.rejected }
    guard offer.valid(at: now()) else { throw HorizonInviteFailure.expired }
    guard runtime.playing == nil, runtime.receiving.contains(kind), runtime.permits(admission)
    else { throw HorizonInviteFailure.unavailable }
    // Wall-clock adjustments cannot extend the already validated lifetime.
    let remaining = min(offer.expires.timeIntervalSince(now()), offer.expires.timeIntervalSince(offer.issued))
    guard remaining > 0 else { throw HorizonInviteFailure.expired }
    used[reference] = offer.expires
    let attempt = admission.attempt
    entering = attempt
    let expiry = Task { @MainActor [weak self, waitForDeadline] in
      do { try await waitForDeadline(remaining) }
      catch { return }
      guard !Task.isCancelled, let self, self.entering == attempt else { return }
      self.timedOut = attempt
      self.stopEntering(attempt)
    }
    defer {
      expiry.cancel()
      if timedOut == attempt { timedOut = nil }
    }
    do {
      try await withTaskCancellationHandler {
        try await runtime.enter(admission)
      } onCancel: { [weak self] in
        Task { @MainActor in self?.stopEntering(attempt) }
      }
      try check(player, ticket)
      guard entering == attempt, offer.valid(at: now()) else {
        throw HorizonInviteFailure.expired
      }
      guard runtime.playing == admission else { throw HorizonInviteFailure.notJoined }
    } catch {
      stopEntering(attempt)
      if timedOut == attempt { throw HorizonInviteFailure.expired }
      throw error
    }
  }
}

#if HPE_SOCIAL_015
  /// Explicit, opt-in adapter for the separate 015 Swift patch. The application
  /// retains the bridge for one account/session and calls refresh on state changes.
  @MainActor enum HorizonSocialInvites {
    private static var installed: HorizonInviteBridge?
    private static var generation: UInt64 = 0

    static func refresh(_ bridge: HorizonInviteBridge?) {
      generation &+= 1
      let ticket = generation
      let social = ChatSocialConnector.shared
      social.makeInvite = nil
      social.join = nil
      installed?.invalidate()
      installed = bridge
      guard let bridge, bridge.runtime.account != nil else { return }
      if bridge.runtime.shareable != nil {
        social.makeInvite = { [weak bridge] kind in
          guard let bridge, generation == ticket, installed === bridge,
            let gameKind = HorizonDestination.Kind(rawValue: kind.rawValue)
          else {
            throw HorizonInviteFailure.unavailable
          }
          let ref = try await bridge.issue(gameKind)
          return ChatInviteTarget(kind: kind, reference: ref)
        }
      }
      if !bridge.runtime.receiving.isEmpty && bridge.runtime.playing == nil {
        social.join = { [weak bridge] target in
          guard let bridge, generation == ticket, installed === bridge,
            let kind = HorizonDestination.Kind(rawValue: target.kind.rawValue)
          else {
            throw HorizonInviteFailure.unavailable
          }
          try await bridge.join(kind: kind, reference: target.reference)
        }
      }
    }
  }
#endif
