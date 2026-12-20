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
    case 9: "Текстурпак не меняет ни один из поддерживаемых блоков 1.12.2."
    case 10: "Не удалось применить включённый текстурпак 1.12.2."
    default: "Не удалось обработать ресурсы."
    }
  }
}

/// Immutable, bounded snapshot. No pointers or bookmarks escape the selection.
struct LabResourcePack: Sendable {
  struct Choice: Sendable {
    let title: String
    let record: [UInt16]
    var wire: UInt16 { record[0] }
  }
  struct TitleImage: Sendable {
    let width: Int
    let height: Int
    let pixels: Data
  }
  let titleArt: [Int: TitleImage]
  var completeSky: Bool {
    guard let first = titleArt[0] else { return false }
    return (1...5).allSatisfy { titleArt[$0]?.width == first.width }
  }
  var unavailableArt: [String] {
    let paths = (0...5).map { "minecraft/textures/gui/title/background/panorama_\($0).png" }
      + ["minecraft/textures/font/ascii.png", "horizon/textures/gui/title/logo.png",
         "horizon/textures/gui/title/button.png", "horizon/textures/gui/title/button_pressed.png",
         "minecraft/textures/font/unicode_page_04.png"]
    return paths.indices.compactMap { titleArt[$0] == nil ? "assets/" + paths[$0] : nil }
  }
  let states: [Choice]
  var availableStates: [(wire: UInt16, title: String)] {
    if !states.isEmpty { return states.map { ($0.wire, $0.title) } }
    // Minimal compatibility for a local pack with no numeric registry.
    let basic: [(UInt16, String)] = [
      (1, "Камень"), (2, "Трава"), (3, "Земля"), (4, "Кладка"),
      (5, "Доски"), (12, "Песок"), (17, "Бревно"), (18, "Листва"),
    ]
    return basic.filter { mask & (1 << $0.0) != 0 }.map { ($0.0 << 4, $0.1) }
  }
  let pixels: Data
  let side: Int
  let layers: Int
  let mask: UInt32
  let audio: [Int: Data]

  enum Cue: Int, CaseIterable {
    case destroy, place, step
    func key(_ id: UInt8) -> Int { Int(id) * 3 + rawValue }
  }

  static func load(_ url: URL, textureOverlay: URL? = nil) throws -> Self {
    guard url.isFileURL, !url.path.utf8.contains(0) else { throw LabResourceError(code: 2) }
    var code: UInt8 = 0
    let opened: OpaquePointer?
    #if HPE_LEGACY_NATIVE_COPY
    if let textureOverlay {
      guard textureOverlay.isFileURL, !textureOverlay.path.utf8.contains(0) else {
        throw LabResourceError(code: 10)
      }
      opened = url.path.withCString { base in
        textureOverlay.path.withCString { hpelab_pack_open_overlay(base, $0, &code) }
      }
    } else {
      opened = url.path.withCString { hpelab_pack_open($0, &code) }
    }
    #else
    guard textureOverlay == nil else { throw LabResourceError(code: 10) }
    opened = url.path.withCString { hpelab_pack_open($0, &code) }
    #endif
    guard let handle = opened else { throw LabResourceError(code: code) }
    defer { hpelab_pack_close(handle) }
    var side = 0, layers = 0
    var mask: UInt32 = 0
    let count = hpelab_pack_choices(handle)
    guard count <= 4096 else { throw LabResourceError(code: 4) }
    var states = [Choice]()
    for index in 0..<count {
      var record = [UInt16](repeating: 0, count: 7)
      var label = [UInt8](repeating: 0, count: 512)
      let size = hpelab_pack_choice(handle, index, &record, 7, &label, 512)
      guard size > 0, size <= 512 else { throw LabResourceError(code: 5) }
      states.append(Choice(title: String(decoding: label.prefix(size), as: UTF8.self), record: record))
    }
    guard let data = hpelab_pack_tiles(handle, &side, &layers, &mask),
      side == 32, (115...2048).contains(layers), mask != 0 || !states.isEmpty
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
    var titleArt = [Int: TitleImage]()
    for n in 0..<11 {
      var width = 0, height = 0
      if let bytes = hpelab_pack_title(handle, n, &width, &height),
         (1...1024).contains(width), (1...512).contains(height) {
        titleArt[n] = TitleImage(width: width, height: height,
                                 pixels: Data(bytes: bytes, count: width * height * 4))
      }
    }
    return Self(
      titleArt: titleArt, states: states, pixels: Data(bytes: data, count: layers * side * side * 4),
      side: side, layers: layers, mask: mask, audio: audio)
  }
}

/// The launcher presents a title only after it can open the isolated store.
/// Reopening a world follows precisely the same resource binding as creation.
struct LegacyPlayRoute: Identifiable {
  let id = UUID()
  let pack: LabResourcePack?
  let store: LabWorldStore

  init(root: URL, pack: LabResourcePack?) {
    self.store = LabWorldStore(root: root)
    self.pack = pack
  }

  static func play(root: URL, pack: LabResourcePack) throws -> Self {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let route = Self(root: root, pack: pack)
    #if !HPE_NATIVE_LEGACY
    _ = try route.worldIDs()
    #endif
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
