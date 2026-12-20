import Foundation

@main struct SoloRoute {
  struct Failure: Error { let reason: String }
  static func require(_ condition: Bool, _ reason: String) throws {
    if !condition { throw Failure(reason: reason) }
  }

  static func main() throws {
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let root = URL(fileURLWithPath: CommandLine.arguments[2])
    let pack = try LabResourcePack.load(url)
    let route = try LegacyPlayRoute.play(root: root, pack: pack)
    try require(pack.states.count == 176 && pack.layers == 291, "registry or deduplication")
    let a: UInt16 = (35 << 4) | 14
    let b: UInt16 = (300 << 4) | 7
    guard let tile = pack.states.first(where: { $0.wire == b }) else { throw Failure(reason: "Add") }
    let slot = Int(tile.record[1])
    let pixel = 4 * pack.side * pack.side * slot
    try require(slot > 255 && pack.pixels[pixel] == UInt8(b >> 8)
      && pack.pixels[pixel + 1] == UInt8(b & 255), "variant pixel")
    let numeric = try route.createSolo(title: "Numeric", seed: "-123456789")
    try require(numeric.worldSeed == -123456789, "numeric seed")
    let initialAnimals = try numeric.animals()
    try numeric.step(seconds: 0.1, movement: .zero, look: .zero)
    let animated = try numeric.animals()
    try require(!animated.isEmpty && animated != initialAnimals, "animal simulation")
    try numeric.save()
    numeric.close()
    guard let first = try route.solo.worlds().first else { throw Failure(reason: "save missing") }
    let loaded = try route.openSolo(first.id)
    try require(try loaded.animals() == animated, "animal persistence")
    loaded.close()
    print("PASS animal motion and saved pose, \(animated.count / 12) instance boxes")
    let world = try route.createSolo(title: "Переход", seed: "Horizon")
    let expected = "Horizon".utf16.reduce(Int32(0)) { ($0 &* 31) &+ Int32($1) }
    try require(world.worldSeed == Int64(expected), "text seed")
    let y = Int32(try world.camera().position.y)
    try require(world.residentCount == 25, "initial residency")
    let initial = try world.chunkMeshes()
    let prior = Dictionary(uniqueKeysWithValues: initial.map { ($0.revision, $0.data.count) })
    try require(try world.step(seconds: 0, movement: .zero, look: .zero,
                              edit: .place(id: 35, metadata: 14)), "place east")
    let changes = try world.meshChanges(retaining: prior)
    try require(world.changedID == 35 && changes.reuse.count == 23 &&
      Set(changes.uploads.map(\.origin)) == Set([.init(-16,-16), .init(0,-16)]), "boundary mesh revisions")
    for _ in 0..<3 { try world.step(seconds: 0.1, movement: .init(-1,0), look: .zero) }
    try require(try world.step(seconds: 0, movement: .zero, look: .zero,
                              edit: .place(id: 300, metadata: 7)), "place west")
    try require(world.changedID == 300, "extended edit ID")
    world.selectSlot(0)
    world.held = a
    world.selectSlot(7)
    world.held = b
    let savedSlots = world.quickbar
    try require(try world.block(0,y,-3) == a && world.block(-1,y,-3) == b, "seam placement")
    let geometry = try world.chunkMeshes()
    let visible = geometry.contains { chunk in
      chunk.data.withUnsafeBytes { bytes in
        let words = bytes.bindMemory(to: UInt32.self)
        return stride(from: 0, to: words.count, by: 2).contains { index in
          ((words[index] >> 25) << 8 | (words[index+1] >> 24)) == UInt32(slot)
        }
      }
    }
    try require(visible, "metal vertex slice")
    for _ in 0..<145 {
      try world.step(seconds: 0.1, movement: .init(-1,0), look: .zero, jump: true)
    }
    let far = try world.camera()
    try require(far.position.x < -48 && world.residentCount == 25, "walk to eviction, x=\(far.position.x)")
    try require(try world.block(0,y,-3) == nil && world.block(-1,y,-3) == nil, "window eviction")
    try world.save()
    world.close()
    let entries = try route.solo.worlds()
    guard let record = entries.first(where: { $0.name == "Переход" }) else { throw Failure(reason: "world list") }
    let reopened = try route.openSolo(record.id)
    let restored = try reopened.camera()
    try require(restored.position.x == far.position.x && restored.position.y == far.position.y
      && restored.pitch == far.pitch && reopened.held == b, "pose or selection")
    try require(reopened.quickbar.slots == savedSlots.slots && reopened.quickbar.selected == 7,
                "saved quickbar")
    reopened.selectSlot(0)
    try require(reopened.held == a, "restored alternate slot")
    print("PASS all 9 quickbar slots, selection and switching after reopen")
    for _ in 0..<140 {
      try reopened.step(seconds: 0.1, movement: .init(1,0), look: .zero, jump: true)
    }
    try require(try reopened.block(0,y,-3) == a && reopened.block(-1,y,-3) == b, "saved seam")
    try reopened.save()
    reopened.close()
    print("PASS native Play, numeric and text seeds, 11 synthetic IDs / 176 states, layer \(slot)")
    print("PASS seam edited 2 of 25 chunk meshes, 23 buffer revisions retained")
    print("PASS x=\(far.position.x), 25 resident chunks after eviction, camera + held state restored")
    print("PASS after reopen (0,\(y),-3) = 35:14 and (-1,\(y),-3) = 300:7")
  }
}
