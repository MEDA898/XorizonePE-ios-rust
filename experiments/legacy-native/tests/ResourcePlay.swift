import Foundation

@main struct ResourcePlay {
  static func main() throws {
    let source = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: false)
    let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    let pack = try LabResourcePack.load(source)
    let plankTop = 1 + 6 * 5 + 2
    let offset = 4 * pack.side * pack.side * plankTop
    precondition(pack.pixels[offset..<(offset + 4)].elementsEqual([112, 67, 36, 255]))
    precondition(pack.mask == (1 << 2 | 1 << 5))
    let route = try LegacyPlayRoute.play(root: root, pack: pack)
    let id: UInt64, edited: Data, pose: SIMD3<Float>, animals: [Float]
    let title = "Долина у моста"
    do {
      let game = try route.create(seed: -501, title: title)
      id = game.id
      let before = try game.mesh()
      let step = pack.audio[LabResourcePack.Cue.step.key(game.ground)]
      precondition(step?.starts(with: "RIFF".utf8) == true)
      precondition(game.edit(material: 5))
      let wav = pack.audio[LabResourcePack.Cue.place.key(game.editedMaterial)]
      precondition(wav?.starts(with: "RIFF".utf8) == true && (wav?.count ?? 0) > 1000)
      edited = try game.mesh()
      precondition(before != edited)
      let tops = { (mesh: Data) in
        stride(from: 7, to: mesh.count, by: 8).filter { mesh[$0] == UInt8(plankTop) }.count
      }
      precondition(tops(edited) == tops(before) + 6)
      game.step(seconds: 0.1, move: .init(1, 0), look: .init(0.1, 0.1), jump: false)
      animals = game.instances(fullScene: true)
      precondition(animals.count == (3 * 9 + 2 * 12) * 12)
      pose = game.camera().eye
      try game.save()
      print("Synthetic archive loaded. Plank top layer \(plankTop), \(wav!.count) bytes of PCM WAV. Edited and saved.")
    }
    let returned = try LegacyPlayRoute.play(root: root, pack: LabResourcePack.load(source))
    let worlds = try returned.worldIDs()
    precondition(worlds == [id] && returned.title(id) == title)
    let game = try returned.reopen(id)
    let actual = try game.mesh()
    precondition(actual == edited && pose == game.camera().eye)
    precondition(animals == game.instances(fullScene: true))
    print("Restored the named world and all five animals.")
    print("Reopened private save. All \(actual.count / 8) textured and fallback vertices and player position match.")
  }
}
