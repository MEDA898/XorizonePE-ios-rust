import Foundation

@main struct Creation {
  struct Issue: Error { let message: String }
  static func check(_ ok: Bool, _ reason: String) throws {
    if !ok { throw Issue(message: reason) }
  }
  static func main() throws {
    let zip = URL(fileURLWithPath: CommandLine.arguments[1])
    let support = URL(fileURLWithPath: CommandLine.arguments[2])
    let pack = try LabResourcePack.load(zip)
    let route = try LegacyPlayRoute.play(root: support, pack: pack)
    try check(pack.completeSky && pack.unavailableArt.isEmpty && pack.titleArt.count == 11 && pack.titleArt[10]?.width == 256 &&
      pack.titleArt[5]?.pixels[1] == 6 && pack.titleArt[6]?.width == 128, "title art")
    print("PASS six distinct synthetic faces, ASCII and Cyrillic grids, custom Horizon logo and two control states")

    let key = "test.solo." + UUID().uuidString
    let settings = UserDefaults(suiteName: key)!
    defer { settings.removePersistentDomain(forName: key) }
    settings.set(65, forKey: "gameRenderScale")
    settings.set(true, forKey: "hz")
    settings.set(125.0, forKey: "peSwipeSpeed")
    settings.set(true, forKey: "gyroEnabled")
    settings.set(true, forKey: "hpe.solo.view")
    settings.set(90, forKey: "hpe.solo.fov")
    settings.set(0, forKey: "hpe.solo.effects")
    settings.set(40, forKey: "hpe.solo.steps")
    let profile = LabSettings(defaults: settings, documents: support, maximumFPS: 120)
    try check(profile.gyro.enabled && profile.fps == 120 && profile.sensitivity == 1.25 &&
      profile.renderScale == 0.65 && abs(profile.verticalFOV - .pi/2) < 0.001 &&
      profile.effectVolume == 0 && profile.stepVolume == 0.4, "settings")
    print("PASS shared launcher profile plus local FOV and volume overrides")

    let rules = HorizonRules(mode: .gathering, flat: true, structures: false,
                             caves: false, commands: false, bonus: true)
    let session = try route.createSolo(title: "Старт", seed: "Horizon", rules: rules)
    try check(try session.camera().position.y == 4 && session.block(0,4,-3) == 54 << 4,
              "flat terrain and starter chest")
    try check(session.inventory.isEmpty && !session.grantSelected(), "no grant without command setting")
    try check(try !session.step(seconds: 0, movement: .zero, look: .zero,
                                edit: .place(id: 5, metadata: 0)), "empty placement")
    try check(try session.step(seconds: 0, movement: .zero, look: .zero, edit: .mine), "break chest")
    try check(!session.starterAvailable && session.inventory[17 << 4] == 4, "loot")
    try check(session.craft(5 << 4) && session.inventory[5 << 4] == 12, "craft")
    try check(try session.step(seconds: 0, movement: .zero, look: .zero,
                               edit: .place(id: 5, metadata: 0)), "place from inventory")
    try check(session.inventory[5 << 4] == 11, "placement cost")
    try check(session.craft(58 << 4) && session.inventory[5 << 4] == 7, "four planks")
    let after = session.inventory
    try check(!session.craft(24 << 4) && session.inventory == after, "failed craft keeps inventory")
    try session.save()
    session.close()
    guard let record = try route.solo.worlds().first else { throw Issue(message: "list") }
    try check(record.rules == rules && record.generator == 2, "saved settings")
    try route.solo.update(record.id, title: "Продолжение")
    try route.solo.update(record.id, archived: true)
    try check(try route.solo.worlds().isEmpty, "archive")
    try route.solo.update(record.id, archived: false)
    let restored = try route.openSolo(record.id)
    try check(try restored.block(0,4,-3) == 5 << 4 && restored.inventory == after &&
              !restored.starterAvailable, "restore")
    restored.close()
    print("PASS flat world, loot once, crafting, counted placement, rename, archive, restore and reopen")

    let cmd = HorizonRules(mode: .gathering, commands: true)
    let first = try route.createSolo(title: "A", seed: "123456", rules: cmd)
    let second = try route.createSolo(title: "B", seed: "123456", rules: cmd)
    try check(first.grantSelected() && first.inventory[first.held] == 16, "local grant")
    first.held = 12 << 4
    try check(first.grantSelected() && first.craft(24 << 4) &&
              first.inventory[12 << 4] == 12 && first.inventory[24 << 4] == 1, "sandstone recipe")
    let shapeA = try first.chunkMeshes()
    let shapeB = try second.chunkMeshes()
    try check(shapeA.count == 25 && shapeA.elementsEqual(shapeB, by: {
      $0.origin == $1.origin && $0.data == $1.data
    }), "deterministic signed mesh")
    let noCaves = try route.createSolo(title: "No caves", seed: "123456", rules: HorizonRules(caves: false))
    var cut = 0
    for x in stride(from: Int32(-32), to: 48, by: 2) {
      for z in stride(from: Int32(-32), to: 48, by: 2) {
        for y in Int32(7)...26 {
          if try first.block(x,y,z) == 0 && noCaves.block(x,y,z) == 16 { cut += 1 }
        }
      }
    }
    try check(cut > 0, "caves flag")
    noCaves.close()
    let withBuildings = try route.createSolo(title: "Flat", seed: "123456",
      rules: HorizonRules(flat: true, structures: true))
    // For this exact seed the origin area has no buildings. Move both players
    // east until the independently calculated roof at (99, 7, 30) is resident.
    let plain = try route.createSolo(title: "Plain", seed: "123456",
      rules: HorizonRules(flat: true, structures: false))
    for _ in 0..<180 {
      for game in [plain, withBuildings] {
        try game.step(seconds: 0.1, movement: .init(1,0), look: .zero)
      }
    }
    var roofs = 0
    for x in Int32(96)...102 {
      for z in Int32(27)...33 {
        if try withBuildings.block(x,7,z) == 80 && plain.block(x,7,z) == 0 { roofs += 1 }
      }
    }
    try check(roofs == 49, "structure flag for known seed at (99,7,30)")
    plain.close()
    withBuildings.close()
    print("PASS three native recipes, refused craft preserved counts, \(cut) sampled cave differences, \(roofs) flat roof blocks")
    first.close()
    second.close()
    let prior = HorizonSoloLibrary.Record(id: 7331, name: "Preview 33", seed: 123456,
                                           generator: 1, view: [], held: 80)
    let legacy = try HorizonNativeSession(library: route.solo, record: prior)
    try legacy.save()
    legacy.close()
    let old = try route.openSolo(prior.id)
    try check(try old.block(0,0,0) == 1 << 4 && old.worldSeed == 123456, "legacy generation")
    old.close()
    print("PASS synthetic Preview 33 generator-1 save reopened without migration")
    print("PASS enabled local grant, 25 identical signed-chunk meshes across two new Horizon worlds, seed 123456")
  }
}
