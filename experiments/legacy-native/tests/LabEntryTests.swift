import Foundation

@main struct LabEntryTests {
  static func main() throws {
    let name = UUID().uuidString
    precondition(LabTone.wave(frequency: 330).count == 4454)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let defaults = UserDefaults(suiteName: name)!
    defer {
      defaults.removePersistentDomain(forName: name)
      try? FileManager.default.removeItem(at: root)
    }
    defaults.set(true, forKey: "hz")
    defaults.set(130, forKey: "peSwipeSpeed")
    defaults.set("Blocks", forKey: "peTouchProfile")
    let path = root.appendingPathComponent("options.txt")
    let options = "fov:0.5\nrenderDistance:3\ngamma:0.7\nmaxFps:90\n"
    try options.write(to: path, atomically: true, encoding: .utf8)
    let supplied = root.appendingPathComponent("horizon-graphics-1.12.2.txt")
    let suppliedText = "resolutionScale:75\nsky:true\nfog:true\nbatteryMode:false\n"
    try suppliedText.write(to: supplied, atomically: true, encoding: .utf8)
    let s = LabSettings(defaults: defaults, documents: root, maximumFPS: 120)
    precondition(s.fps == 90 && s.sensitivity == 1.3 && s.drawDistance == 48)
    precondition(abs(s.verticalFOV - .pi / 2) < 0.0001 && abs(s.brightness - 1.10) < 0.0001)
    precondition(TouchPlacement("jump", in: s.controls).custom)
    precondition(s.sky && s.fog && s.renderScale == 0.75)
    precondition(
      s.drawableSize(points: CGSize(width: 400, height: 800), displayScale: 3)
        == CGSize(width: 900, height: 1800))
    let shared = root.appendingPathComponent("horizon-graphics.txt")
    try "fog:false\nresolutionScale:65\nbatteryMode:true\n".write(
      to: shared, atomically: true, encoding: .utf8)
    let battery = LabSettings(defaults: defaults, documents: root, maximumFPS: 120)
    precondition(!battery.fog && battery.sky && battery.renderScale == 0.75 && battery.fps == 60)
    defaults.set(100, forKey: "gameRenderScale")
    let explicit = LabSettings(defaults: defaults, documents: root, maximumFPS: 60)
    precondition(explicit.renderScale == 1)
    precondition(explicit.drawableSize(points: CGSize(width: 400, height: 800), displayScale: 3)
      == CGSize(width: 1200, height: 2400))
    defaults.set(false, forKey: "touchHUD")
    defaults.set(true, forKey: "gyroEnabled")
    defaults.set(true, forKey: "gyroInvertHorizontal")
    defaults.set(150, forKey: "gyroSensitivityHorizontal")
    let input = LabSettings(defaults: defaults, documents: root, maximumFPS: 60)
    precondition(!input.showTouchHUD && input.gyro.enabled)
    var gyro = input.gyro
    precondition(gyro.sample(x: 1, y: 1, at: 1, orientation: .left) == .zero)
    let turn = gyro.sample(x: 1, y: 1, at: 1 + 1.0 / 60, orientation: .left)
    precondition(abs(turn.x + 0.025) < 0.0001 && abs(turn.y - 1.0 / 60) < 0.0001)
    precondition(gyro.sample(x: 1, y: 1, at: 1.04, orientation: .right) == .zero)
    precondition(gyro.sample(x: 1, y: 1, at: 5, orientation: .right) == .zero)
    gyro.reset()
    precondition(gyro.sample(x: 1, y: 1, at: 5.02, orientation: .right) == .zero)
    let unchanged = try String(contentsOf: supplied, encoding: .utf8)
    precondition(unchanged == suppliedText)
    let store = LabWorldStore(root: root)
    let empty = try store.worldIDs()
    precondition(empty.isEmpty)
    let pose: SIMD3<Float>
    let edited: Data
    let flock: [Float]
    do {
      let game = try store.create(seed: -501, id: 44)
      let first = try game.mesh()
      precondition(!first.isEmpty && first.count % 48 == 0)
      precondition(game.edit(material: 5))
      edited = try game.mesh()
      precondition(first != edited)
      let before = game.camera()
      let initialFlock = game.instances()
      game.step(seconds: 0.1, move: .init(1, 0), look: .init(0.1, 0.2), jump: false)
      pose = game.camera().eye
      flock = game.instances()
      precondition(flock.count == 27 * 12 && initialFlock != flock)
      precondition(before.eye != pose)
      try game.save()
    }
    let listed = try store.worldIDs()
    precondition(listed == [44])
    let reopened = try store.reopen(listed[0])
    let restored = try reopened.mesh()
    precondition(reopened.instances() == flock)
    let occupant = reopened.attachGuest()!
    precondition(occupant.instances().count == 384 && occupant.instances() != reopened.instances())
    precondition(
      occupant.camera()?.eye != reopened.camera().eye
        && occupant.visibleHost() == reopened.camera().eye)
    precondition(reopened.attachGuest() == nil)
    precondition(occupant.edit(material: 4))
    let ownerMesh = try reopened.mesh()
    let guestMesh = try occupant.mesh()
    precondition(guestMesh == ownerMesh && guestMesh != restored)
    precondition(occupant.step(seconds: 0.1, move: .init(1, 0), look: .zero, jump: false))
    precondition(reopened.camera().eye == pose)
    occupant.leave()
    precondition(occupant.camera() == nil && !occupant.edit(material: 4))
    let next = reopened.attachGuest()!
    precondition(next.camera() != nil && occupant.camera() == nil)
    next.leave()
    let untouched = try String(contentsOf: path, encoding: .utf8)
    precondition(restored == edited && pose == reopened.camera().eye && untouched == options)
    do {
      _ = try store.create(seed: 42, id: 44)
      preconditionFailure("Existing world overwritten")
    } catch LabFailure.create {}
    print(
      "PASS Swift entry → native create, edit, move, save, close, list, reopen; identical mesh (\(edited.count/8) vertices), pose, controls, FPS and graphics"
    )
  }
}
