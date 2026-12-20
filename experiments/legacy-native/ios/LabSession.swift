import Foundation

enum LabFailure: LocalizedError {
  case load, create, save, mesh, metal, title, preview
  var errorDescription: String? {
    switch self {
    case .load: "Этот мир повреждён или создан другой версией. Файлы оставлены без изменений."
    case .create: "Не удалось создать отдельный мир. Проверьте свободное место."
    case .save: "Не удалось сохранить мир. Окно останется открытым для повторной попытки."
    case .mesh: "Не удалось подготовить геометрию мира."
    case .preview: "Нужна копия r.X.Z.mca версии 1343 с полным участком 4 × 4 чанка."
    case .title: "Название мира должно содержать не более 48 символов без переносов строк."
    case .metal: "Не удалось запустить Metal."
    }
  }
}

/// A read-only view of the launcher's controls and options. No profile preparation
/// or setting writes are performed by the experimental host.
struct LabSettings {
  let fps: Int
  let sensitivity: Float
  let controls: String
  let showTouchHUD: Bool
  let gyro: LabGyroInput
  let verticalFOV: Float
  let drawDistance: Float
  let brightness: Float
  let effectVolume, stepVolume: Float
  let renderScale: CGFloat
  let sky: Bool
  let fog: Bool

  private static func settings(_ fileURL: URL) -> [String: String] {
    guard let file = try? FileHandle(forReadingFrom: fileURL) else { return [:] }
    defer { try? file.close() }
    guard let data = try? file.read(upToCount: 262145), data.count <= 262144 else { return [:] }
    var result = [String: String]()
    for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
      let pair = line.split(separator: ":", maxSplits: 1)
      if pair.count == 2 { result[String(pair[0])] = String(pair[1]) }
    }
    return result
  }

  func drawableSize(points: CGSize, displayScale: CGFloat) -> CGSize {
    let ratio = displayScale * renderScale
    return CGSize(
      width: max(1, (points.width * ratio).rounded()),
      height: max(1, (points.height * ratio).rounded()))
  }

  init(defaults: UserDefaults, documents: URL, maximumFPS: Int) {
    let profile =
      TouchProfile(rawValue: defaults.string(forKey: "peTouchProfile") ?? "") ?? .horizon
    controls = (try? profile.read(in: documents)) ?? profile.initial
    showTouchHUD = defaults.object(forKey: "touchHUD") == nil || defaults.bool(forKey: "touchHUD")
    gyro = LabGyroInput(defaults: defaults)
    let speed = defaults.double(forKey: "peSwipeSpeed")
    sensitivity = Float(TouchProfile.validSpeed(speed) ? min(10, speed / 100) : 1)
    let values = Self.settings(documents.appendingPathComponent("options.txt")).compactMapValues {
      s -> Float? in
      guard let n = Float(s), n.isFinite else { return nil }
      return n
    }
    var graphics = Self.settings(documents.appendingPathComponent("horizon-graphics-1.12.2.txt"))
    let shared = Self.settings(documents.appendingPathComponent("horizon-graphics.txt"))
    graphics.merge(shared) { _, value in value }
    let selected = defaults.integer(forKey: "gameRenderScale")
    let percent = [50, 65, 75, 100].contains(selected) ? selected : 75
    renderScale = CGFloat(percent) / 100
    func ownNumber(_ key: String, _ fallback: Float, _ bounds: ClosedRange<Float>) -> Float {
      let name = "hpe.solo." + key
      guard defaults.object(forKey: name) != nil else { return fallback }
      let value = defaults.float(forKey: name)
      return value.isFinite ? min(bounds.upperBound, max(bounds.lowerBound, value)) : fallback
    }
    let own = defaults.bool(forKey: "hpe.solo.view")
    func flag(_ key: String) -> Bool {
      let name = "hpe.solo." + key
      return defaults.object(forKey: name) == nil || defaults.bool(forKey: name)
    }
    effectVolume = ownNumber("effects", 100, 0...100) / 100
    stepVolume = ownNumber("steps", 100, 0...100) / 100
    sky = own ? flag("sky") : graphics["sky"] != "false"
    fog = own ? flag("fog") : graphics["fog"] != "false"
    let limit = defaults.bool(forKey: "hz") && graphics["batteryMode"] != "true" ? 120 : 60
    let cap = Int(max(10, min(120, values["maxFps"] ?? 120)))
    fps = max(1, min(maximumFPS, limit, cap))
    let degrees = own ? ownNumber("fov", 70, 30...110) : min(110, max(30, 70 + 40 * (values["fov"] ?? 0)))
    verticalFOV = degrees * .pi / 180
    drawDistance = min(128, max(32, 16 * (values["renderDistance"] ?? 12)))
    let gamma = own ? ownNumber("light", 50, 0...100) / 100 : max(0, min(1, values["gamma"] ?? 0.5))
    brightness = 0.75 + 0.5 * gamma
  }
}

/// Reads the same gyro keys as the launcher. No setting writes.
struct LabGyroInput {
  enum Orientation: Equatable { case portrait, upsideDown, left, right }
  let enabled: Bool
  private let invertX: Double, invertY: Double, horizontal: Double, vertical: Double
  private let deadzone: Double, smoothing: Double
  private var last: Double?
  private var orientation: Orientation?
  private var filtered = SIMD2<Double>.zero

  init(defaults: UserDefaults) {
    func read(_ key: String, _ fallback: Double, _ range: ClosedRange<Double>) -> Double {
      let value = defaults.object(forKey: key) == nil ? fallback : defaults.double(forKey: key)
      return value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
    }
    enabled = defaults.bool(forKey: "gyroEnabled")
    invertX = defaults.bool(forKey: "gyroInvertHorizontal") ? -1 : 1
    invertY = defaults.bool(forKey: "gyroInvertVertical") ? -1 : 1
    horizontal = read("gyroSensitivityHorizontal", 100, 25...300) / 100
    vertical = read("gyroSensitivityVertical", 100, 25...300) / 100
    deadzone = read("gyroDeadzone", 0.012, 0...0.08)
    smoothing = read("gyroSmoothing", 0, 0...80) / 100
  }

  mutating func reset() { last = nil; orientation = nil; filtered = .zero }

  mutating func sample(x: Double, y: Double, at time: Double,
                       orientation next: Orientation) -> SIMD2<Float> {
    guard enabled, x.isFinite, y.isFinite, time.isFinite else { reset(); return .zero }
    guard let previous = last, next == orientation, time > previous, time - previous < 0.25
    else {
      reset()
      last = time
      orientation = next
      return .zero
    }
    last = time
    let axes: SIMD2<Double>
    switch next {
    case .left: axes = .init(x, -y)
    case .right: axes = .init(-x, y)
    case .portrait: axes = .init(-y, -x)
    case .upsideDown: axes = .init(y, x)
    }
    let dt = min(0.04, time - previous)
    let raw = axes * (dt * 180 / .pi)
    let retain = pow(smoothing, dt * 60)
    let limit = deadzone * dt * 60
    filtered.x = abs(raw.x) < limit ? 0 : filtered.x * retain + raw.x * horizontal * (1 - retain)
    filtered.y = abs(raw.y) < limit ? 0 : filtered.y * retain + raw.y * vertical * (1 - retain)
    let yaw = min(5, max(-5, filtered.x * invertX))
    let down = min(5, max(-5, filtered.y * invertY))
    // Same device axes as 26.3. Legacy consumes radians with +pitch up.
    return .init(Float(yaw * .pi / 180), Float(-down * .pi / 180))
  }
}

struct LabWorldStore {
  let root: URL

  func worldIDs() throws -> [UInt64] {
    let fm = FileManager.default
    var worlds = root
    for part in ["HorizonLegacyLab", "1.12.2", "worlds"] {
      worlds.appendPathComponent(part, isDirectory: true)
      guard fm.fileExists(atPath: worlds.path) else { return [] }
      let attrs = try worlds.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
      guard attrs.isDirectory == true, attrs.isSymbolicLink != true else { throw LabFailure.load }
    }
    return try fm.contentsOfDirectory(
      at: worlds, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
      options: .skipsHiddenFiles
    ).compactMap { url -> UInt64? in
      let name = url.lastPathComponent
      guard let id = UInt64(name, radix: 16), name == String(format: "%016llx", id),
        let attrs = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
        attrs.isDirectory == true, attrs.isSymbolicLink != true
      else { return nil }
      return id
    }.sorted()
  }

  func title(_ id: UInt64) -> String {
    var bytes = [UInt8](repeating: 0, count: 192)
    let n = root.path.withCString { hpelab_world_title($0, id, &bytes, 192) }
    return n > 0 ? String(decoding: bytes.prefix(n), as: UTF8.self) : "Мир " + String(id)
  }
  func create(seed: Int64, id: UInt64 = .random(in: 1...UInt64.max), title: String = "") throws -> LabSession {
    guard title.unicodeScalars.count <= 48,
      title.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw LabFailure.title }
    return try LabSession(root: root, id: id, seed: seed, title: title)
  }
  func reopen(_ id: UInt64) throws -> LabSession {
    try LabSession(root: root, id: id, seed: nil)
  }
}

/// One serial owner. Pointer lifetimes stay inside the class.
final class LabSession {
  struct Region {
    let x: Int32, z: Int32, substitutions: Int32
  }
  let preview: Region?
  let id: UInt64
  fileprivate let handle: OpaquePointer
  private(set) var revision: UInt64 = 0
  private(set) weak var guest: LabGuest?

  fileprivate init(root: URL, id: UInt64, seed: Int64?, title: String = "") throws {
    self.id = id
    self.preview = nil
    let opened = root.path.withCString { path in
      title.withCString { hpelab_open_named(path, id, seed ?? 0, seed == nil ? 0 : 1, $0) }
    }
    guard let h = opened else {
      throw seed == nil ? LabFailure.load : LabFailure.create
    }
    handle = h
  }
  init(region: URL) throws {
    guard region.isFileURL, !region.path.utf8.contains(0) else { throw LabFailure.preview }
    var details = [Int32](repeating: 0, count: 3)
    guard let opened = region.path.withCString({ hpelab_preview_region($0, &details, 3) })
    else { throw LabFailure.preview }
    self.id = 0
    self.handle = opened
    self.preview = Region(x: details[0], z: details[1], substitutions: details[2])
  }
  deinit { hpelab_close(handle) }
  func setTextures(_ mask: UInt32) {
    hpelab_texture_mask(handle, mask)
    revision &+= 1
  }
  var editedMaterial: UInt8 { hpelab_changed_material(handle) }
  var ground: UInt8 { hpelab_ground(handle) }

  func step(seconds: Float, move: SIMD2<Float>, look: SIMD2<Float>, jump: Bool) {
    hpelab_step(handle, 0, seconds, move.x, move.y, look.x, look.y, jump ? 1 : 0)
  }
  func camera() -> (eye: SIMD3<Float>, direction: SIMD3<Float>) {
    var c = [Float](repeating: 0, count: 6)
    let success = hpelab_camera(handle, 0, &c, 6)
    precondition(success == 1)
    return (.init(c[0], c[1], c[2]), .init(c[3], c[4], c[5]))
  }
  func edit(material: UInt8) -> Bool { edit(seat: 0, material: material) }
  fileprivate func edit(seat: UInt64, material: UInt8) -> Bool {
    guard hpelab_edit(handle, seat, material) == 1 else { return false }
    revision &+= 1
    return true
  }
  func attachGuest() -> LabGuest? {
    let seat = hpelab_attach_guest(handle)
    guard seat != 0 else { return nil }
    let joined = LabGuest(host: self, seat: seat)
    guest = joined
    return joined
  }
  func instances(seat: UInt64 = 0, fullScene: Bool = false) -> [Float] {
    let capacity = fullScene ? 768 : 384
    var out = [Float](repeating: 0, count: capacity)
    let n = hpelab_instances(handle, seat, &out, capacity)
    out.removeLast(capacity - n * 12)
    return out
  }
  func mesh() throws -> Data {
    var count = 0
    guard let words = hpelab_mesh(handle, &count), count > 0, count % 12 == 0 else {
      throw LabFailure.mesh
    }
    return Data(bytes: words, count: count * MemoryLayout<UInt32>.stride)
  }
  func chunkMeshes() throws -> [(origin: SIMD2<Int32>, data: Data)] {
    let count = hpelab_mesh_chunk_count(handle)
    guard count >= 0, count <= 4096 else { throw LabFailure.mesh }
    var chunks: [(origin: SIMD2<Int32>, data: Data)] = []
    var totalWords = 0
    for slot in 0..<count {
      var x: Int32 = 0, z: Int32 = 0
      var words = 0
      let buffer = hpelab_mesh_chunk(handle, slot, &x, &z, &words)
      if words == 0 { continue }
      guard let buffer, words > 0, words % 12 == 0,
        words <= 4 * 1024 * 1024 - totalWords else { throw LabFailure.mesh }
      totalWords += words
      chunks.append((.init(x, z), Data(bytes: buffer, count: words * 4)))
    }
    return chunks
  }

  func save() throws {
    guard hpelab_save(handle) == 1 else { throw LabFailure.save }
  }
}

/// Locally attached visitor. No direct file, save or address access.
final class LabGuest {
  private weak var host: LabSession?
  private let seat: UInt64
  fileprivate init(host: LabSession, seat: UInt64) {
    self.host = host
    self.seat = seat
  }
  deinit { leave() }
  func leave() {
    if let host { hpelab_detach_guest(host.handle, seat) }
    host = nil
  }
  func camera() -> (eye: SIMD3<Float>, direction: SIMD3<Float>)? {
    var c = [Float](repeating: 0, count: 6)
    guard let host, hpelab_camera(host.handle, seat, &c, 6) == 1 else { return nil }
    return (.init(c[0], c[1], c[2]), .init(c[3], c[4], c[5]))
  }
  func step(seconds: Float, move: SIMD2<Float>, look: SIMD2<Float>, jump: Bool) -> Bool {
    guard let host else { return false }
    return hpelab_step(host.handle, seat, seconds, move.x, move.y, look.x, look.y, jump ? 1 : 0)
      == 1
  }
  func edit(material: UInt8) -> Bool { host?.edit(seat: seat, material: material) ?? false }
  func instances() -> [Float] { host?.instances(seat: seat) ?? [] }
  func visibleHost() -> SIMD3<Float>? { host?.camera().eye }
  func mesh() throws -> Data {
    guard let host else { throw LabFailure.load }
    return try host.mesh()
  }
}

/// Original, softly damped edit feedback. Fallback when a pack lacks an edit sound.
enum LabTone {
  static func wave(frequency: Double) -> Data {
    let rate = 22050
    let count = 2205
    var data = Data()
    func ascii(_ text: String) { data.append(contentsOf: text.utf8) }
    func little<T: FixedWidthInteger>(_ x: T) {
      var n = x.littleEndian
      withUnsafeBytes(of: &n) { data.append(contentsOf: $0) }
    }
    ascii("RIFF")
    little(UInt32(36 + 2 * count))
    ascii("WAVEfmt ")
    little(UInt32(16))
    little(UInt16(1))
    little(UInt16(1))
    little(UInt32(rate))
    little(UInt32(2 * rate))
    little(UInt16(2))
    little(UInt16(16))
    ascii("data")
    little(UInt32(2 * count))
    for i in 0..<count {
      let t = Double(i) / Double(rate)
      let envelope = min(1, t * 900) * exp(-45 * t)
      little(Int16(6000 * envelope * sin(2 * Double.pi * t * frequency)))
    }
    return data
  }
}
