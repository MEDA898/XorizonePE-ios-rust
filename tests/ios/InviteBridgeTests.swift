import Foundation

/// Deterministic service fixture. No schema changes and no backend requests.
@MainActor private final class TestResolver: HorizonInviteResolver {
  var offer: HorizonGameOffer?
  var accepted: HorizonAdmission?
  var consumeCount = 0
  var reserveCount = 0
  var onConsume: (() -> Void)?
  var onReserve: (() -> Void)?
  func reserve(sender: UUID, destination: HorizonDestination) async throws -> HorizonGameOffer {
    reserveCount += 1
    onReserve?()
    guard let offer else { throw HorizonInviteFailure.unavailable }
    return offer
  }
  func consumeAccepted(reference: String, kind: HorizonDestination.Kind, recipient: UUID)
    async throws -> HorizonAdmission
  {
    consumeCount += 1
    onConsume?()
    guard let pass = accepted else { throw HorizonInviteFailure.rejected }
    accepted = nil
    return pass
  }
}

/// A permitted-server attempt can fail or be cancelled before the first frame.
/// It never publishes an actual joined event.
@MainActor private final class UnreadyServer: HorizonJoinRuntime {
  var account: UUID?
  var shareable: HorizonDestination?
  var receiving: Set<HorizonDestination.Kind> = [.server]
  var permitted = true
  var calls = 0
  var cancelled = [UUID]()
  var playing: HorizonAdmission? { nil }
  func permits(_ admission: HorizonAdmission) -> Bool { permitted }
  func enter(_ admission: HorizonAdmission) async throws { calls += 1 }
  func cancel(attempt: UUID) { cancelled.append(attempt) }
}

@main struct InviteBridgeTests {
  @MainActor static func expectFailure(_ work: () async throws -> Void) async {
    do {
      try await work()
      preconditionFailure("invalid admission accepted")
    } catch {}
  }
  @MainActor static func main() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = LabWorldStore(root: root)
    let game = try store.create(seed: 800, id: 91)
    let before = try game.mesh()
    let host = UUID()
    let friend = UUID()
    let stranger = UUID()
    let room = HorizonLabRoom(session: game, owner: host, invited: friend)
    let service = TestResolver()
    let sender = HorizonLabInviteRuntime(account: host, room: room)
    let receiver = HorizonLabInviteRuntime(account: friend, room: room)
    let senderBridge = HorizonInviteBridge(resolver: service, runtime: sender)
    let receiverBridge = HorizonInviteBridge(resolver: service, runtime: receiver)
    let ui = ChatSocialConnector.shared
    HorizonSocialInvites.refresh(senderBridge)
    precondition(ui.makeInvite == nil && ui.join == nil)
    room.allowSelectedFriend()
    HorizonSocialInvites.refresh(senderBridge)
    let send = ui.makeInvite!
    await expectFailure { _ = try await send(.server) }
    precondition(service.reserveCount == 0)
    let ref = "Horizon_Example-~001"
    let now = Date()
    func offer(
      _ sender: UUID, _ target: HorizonDestination, _ key: String, _ offset: Double = 0,
      _ life: Double = 60
    ) -> HorizonGameOffer {
      let at = now.addingTimeInterval(offset)
      return HorizonGameOffer(
        reference: key, sender: sender, destination: target, issued: at,
        expires: at.addingTimeInterval(life))
    }
    let good = offer(host, room.destination, ref)
    service.offer = good
    let sent = try await send(.world)
    precondition(sent.kind == .world && sent.reference == ref)
    HorizonSocialInvites.refresh(receiverBridge)
    await expectFailure { _ = try await send(.world) }
    let join = ui.join!
    for bad in [
      "https://host/123456789", "/tmp/world-1234567", "a b34567890123456",
      String(repeating: "x", count: 129), "short", String(repeating: "я", count: 20),
    ] {
      await expectFailure { try await join(ChatInviteTarget(kind: .world, reference: bad)) }
    }
    precondition(service.consumeCount == 0)
    await expectFailure { try await join(sent) }  // Pending row, no accepted admission.
    func pass(_ who: UUID, _ offer: HorizonGameOffer, _ id: Int64 = 31) -> HorizonAdmission {
      HorizonAdmission(offer: offer, inviteID: id, recipient: who, attempt: UUID())
    }
    for invalid in [
      pass(stranger, good), pass(friend, good, 0),
      pass(friend, offer(stranger, room.destination, ref)),
      pass(friend, offer(host, .privateWorld(UUID()), ref)),
      pass(friend, offer(host, .permittedServer(UUID()), ref)),
      pass(friend, offer(host, room.destination, ref, -60)),
      pass(friend, offer(host, room.destination, ref, 20)),
      pass(friend, offer(host, room.destination, ref, 0, 61)),
      pass(friend, offer(host, room.destination, ref + "x")),
    ] {
      service.accepted = invalid
      await expectFailure { try await join(sent) }
      precondition(room.guest == nil)
    }
    service.onConsume = { receiverBridge.invalidate() }
    service.accepted = pass(friend, good)
    await expectFailure { try await join(sent) }
    service.onConsume = nil
    let permit = pass(friend, good)
    service.accepted = permit
    try await join(sent)
    precondition(room.playing == permit && receiver.playing == permit)
    let visitor = room.guest!
    precondition(
      visitor.visibleHost() == game.camera().eye && visitor.camera()?.eye != game.camera().eye)
    let initial = visitor.camera()!.eye
    precondition(visitor.edit(material: 5))
    precondition(visitor.step(seconds: 0.1, move: .init(1, 0), look: .zero, jump: false))
    precondition(initial != visitor.camera()!.eye)
    let edited = try game.mesh()
    let shared = try visitor.mesh()
    precondition(edited == shared && edited != before)
    try game.save()
    let persisted = try store.reopen(game.id).mesh()
    precondition(persisted == edited)
    room.close()
    precondition(receiver.playing == nil && !visitor.edit(material: 4))
    room.allowSelectedFriend()
    let count = service.consumeCount
    service.accepted = permit
    await expectFailure { try await join(sent) }
    precondition(service.consumeCount == count && room.guest == nil)
    let server = UnreadyServer()
    server.account = friend
    let serverBridge = HorizonInviteBridge(resolver: service, runtime: server)
    HorizonSocialInvites.refresh(serverBridge)
    let serverTarget = ChatInviteTarget(kind: .server, reference: ref)
    let serverPass = pass(friend, offer(host, .permittedServer(UUID()), ref))
    server.permitted = false
    service.accepted = serverPass
    await expectFailure { try await ui.join!(serverTarget) }
    precondition(server.calls == 0)
    server.permitted = true
    service.accepted = serverPass
    service.onConsume = { server.account = stranger }
    await expectFailure { try await ui.join!(serverTarget) }
    precondition(server.calls == 0)
    server.account = friend
    service.onConsume = nil
    service.accepted = serverPass
    await expectFailure { try await ui.join!(serverTarget) }
    precondition(server.calls == 1 && server.cancelled == [serverPass.attempt])
    HorizonSocialInvites.refresh(nil)
    precondition(ui.makeInvite == nil && ui.join == nil)
    print(
      "PASS 015 Swift callbacks → trusted-provider fixture → two local players, distinct poses, shared edits, save/reopen, revoke, replay and unconfirmed server rejection"
    )
  }
}
