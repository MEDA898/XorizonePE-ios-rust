import Foundation

struct LabResourceError: LocalizedError {
  let code: UInt8
  var errorDescription: String? {
    switch code {
    case 1: "Не удалось прочитать файлы ресурсов."
    case 2: "В пакете есть недопустимое имя файла или ссылка."
    case 3: "Нужен обычный ZIP без шифрования или папка ресурсов."
    case 4: "Размер или число файлов пакета превышает допустимое значение."
    case 5: "Не найден однозначный манифест voxel-legacy-resources.json."
    case 6: "Нужны ресурсы версии 1.12.2 с версией данных 1343."
    case 7: "Не удалось загрузить ни одну из поддерживаемых кубических моделей и её текстур."
    default: "Не удалось обработать ресурсы."
    }
  }
}

/// Immutable, bounded snapshot. No pointers or bookmarks escape the selection.
struct LabResourcePack: Sendable {
  let pixels: Data
  let side: Int
  let layers: Int
  let mask: UInt32
  let audio: [Int: Data]

  enum Cue: Int, CaseIterable {
    case destroy, place, step
    func key(_ id: UInt8) -> Int { Int(id) * 3 + rawValue }
  }

  static func load(_ url: URL) throws -> Self {
    guard url.isFileURL, !url.path.utf8.contains(0) else { throw LabResourceError(code: 2) }
    var code: UInt8 = 0
    guard let handle = url.path.withCString({ hpelab_pack_open($0, &code) }) else {
      throw LabResourceError(code: code)
    }
    defer { hpelab_pack_close(handle) }
    var side = 0, layers = 0
    var mask: UInt32 = 0
    guard let data = hpelab_pack_tiles(handle, &side, &layers, &mask),
      side == 32, layers == 115, mask != 0
    else { throw LabResourceError(code: 8) }
    var audio = [Int: Data]()
    for id: UInt8 in [1, 2, 3, 4, 5, 12, 17, 18] {
      for cue in Cue.allCases {
        var size = 0
        if let pcm = hpelab_pack_audio(handle, id, UInt8(cue.rawValue), &size), size > 44 {
          audio[cue.key(id)] = Data(bytes: pcm, count: size)
        }
      }
    }
    return Self(
      pixels: Data(bytes: data, count: layers * side * side * 4),
      side: side, layers: layers, mask: mask, audio: audio)
  }
}

/// The launcher presents a title only after it can open the isolated store.
/// Reopening a world follows precisely the same resource binding as creation.
struct LegacyPlayRoute: Identifiable {
  let id = UUID()
  let pack: LabResourcePack?
  private let store: LabWorldStore

  init(root: URL, pack: LabResourcePack?) {
    self.store = LabWorldStore(root: root)
    self.pack = pack
  }

  static func play(root: URL, pack: LabResourcePack) throws -> Self {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let route = Self(root: root, pack: pack)
    _ = try route.worldIDs()
    return route
  }

  func worldIDs() throws -> [UInt64] { try store.worldIDs() }

  func title(_ id: UInt64) -> String { store.title(id) }

  func create(seed: Int64, title: String = "") throws -> LabSession {
    try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
    return bind(try store.create(seed: seed, title: title))
  }

  func reopen(_ id: UInt64) throws -> LabSession { bind(try store.reopen(id)) }

  func preview(_ selectedFile: URL) throws -> LabSession {
    bind(try LabSession(region: selectedFile))
  }

  private func bind(_ game: LabSession) -> LabSession {
    if let pack { game.setTextures(pack.mask) }
    return game
  }
}
