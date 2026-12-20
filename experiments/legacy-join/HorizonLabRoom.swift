import Foundation

/// A host-authorized room for two local players in the lab. Deliberately no
/// listener, external transport, production runtime or database dependency.
@MainActor final class HorizonLabRoom {
  let destination = HorizonDestination.privateWorld(UUID())
  let owner: UUID
  let invited: UUID
  private weak var session: LabSession?
  private var consent = false
  private(set) var guest: LabGuest?
  private var admission: HorizonAdmission?

  init(session: LabSession, owner: UUID, invited: UUID) {
    self.session = session
    self.owner = owner
    self.invited = invited
  }
  func allowSelectedFriend() { consent = owner != invited }
  func close() {
    consent = false
    disconnect()
  }
  var available: Bool { consent && session != nil && guest == nil }
  var playing: HorizonAdmission? {
    guard consent, session != nil, guest?.camera() != nil else { return nil }
    return admission
  }
  func permits(_ pass: HorizonAdmission) -> Bool {
    available && pass.offer.sender == owner && pass.recipient == invited
      && pass.offer.destination == destination && pass.inviteID > 0 && pass.offer.valid(at: Date())
  }
  fileprivate func enter(_ pass: HorizonAdmission) throws {
    guard permits(pass), let guest = session?.attachGuest(), guest.camera() != nil else {
      throw HorizonInviteFailure.unavailable
    }
    self.guest = guest
    self.admission = pass
  }
  fileprivate func disconnect(attempt: UUID? = nil) {
    guard attempt == nil || admission?.attempt == attempt else { return }
    guest?.leave()
    guest = nil
    admission = nil
  }
}

@MainActor final class HorizonLabInviteRuntime: HorizonJoinRuntime {
  let account: UUID?
  private let room: HorizonLabRoom
  init(account: UUID, room: HorizonLabRoom) {
    self.account = account
    self.room = room
  }
  var shareable: HorizonDestination? {
    room.available && account == room.owner ? room.destination : nil
  }
  var receiving: Set<HorizonDestination.Kind> {
    room.available && account == room.invited ? [.world] : []
  }
  func permits(_ admission: HorizonAdmission) -> Bool {
    account == admission.recipient && room.permits(admission)
  }
  func enter(_ admission: HorizonAdmission) async throws {
    try Task.checkCancellation()
    guard permits(admission) else { throw HorizonInviteFailure.rejected }
    try room.enter(admission)
  }
  var playing: HorizonAdmission? {
    guard let active = room.playing, active.recipient == account else { return nil }
    return active
  }
  func cancel(attempt: UUID) { room.disconnect(attempt: attempt) }
}
