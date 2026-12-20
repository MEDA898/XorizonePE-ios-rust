#if HPE_NATIVE_LEGACY
import Foundation

struct HorizonRules: Codable, Sendable, Equatable {
  enum Mode: String, Codable, Sendable {
    case building, gathering
    var title: String { self == .building ? "Строительство" : "Сбор ресурсов" }
  }
  var mode = Mode.building
  var flat = false
  var structures = true
  var caves = true
  var commands = false
  var bonus = false
  var flags: UInt8 {
    var flags: UInt8 = 16
    if flat { flags |= 1 }
    if structures { flags |= 2 }
    if caves && !flat { flags |= 4 }
    if bonus { flags |= 8 }
    return flags
  }
}

/// No imported world path enters this namespace. Only the generated world ID
/// is used in paths. A display name and user-entered seed are metadata.
struct HorizonSoloLibrary: Sendable {
  struct Record: Codable, Identifiable, Sendable {
    let id: UInt64
    var name: String
    let seed: Int64
    let generator: Int
    var view: [Double]
    var held: UInt16
    // Absent in the initial development snapshot.
    var slots: [UInt16]?
    var selected: Int?
    var rules: HorizonRules?
    var items: [UInt16: Int]?
    var bonusTaken: Bool?
    var modified: Date?
    var archived: Bool?
    var mode: HorizonRules.Mode { rules?.mode ?? .building }
  }
  let support: URL
  var folder: URL {
    support.appendingPathComponent("HorizonSolo", isDirectory: true)
      .appendingPathComponent("1.12.2", isDirectory: true)
  }

  private func ensure(_ dir: URL) throws {
    let fm = FileManager.default
    if !fm.fileExists(atPath: dir.path) {
      try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    }
    let info = try dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard info.isDirectory == true, info.isSymbolicLink != true else { throw LabFailure.load }
  }

  private func prepare() throws {
    guard support.isFileURL, !support.path.utf8.contains(0) else { throw LabFailure.load }
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    try ensure(folder.deletingLastPathComponent())
    try ensure(folder)
  }

  private func path(_ id: UInt64) -> URL {
    folder.appendingPathComponent(String(format: "%016llx.json", id))
  }

  func worlds() throws -> [Record] { try listing().records.filter { $0.archived != true } }

  func update(_ id: UInt64, title: String? = nil, archived: Bool? = nil) throws {
    try prepare()
    var record = try read(id)
    if let title {
      let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty, name.unicodeScalars.count <= 48,
            name.rangeOfCharacter(from: .controlCharacters) == nil else { throw LabFailure.title }
      record.name = name
    }
    if let archived { record.archived = archived }
    try persist(record, new: false)
  }

  func listing() throws -> (records: [Record], unreadable: Int) {
    try prepare()
    let files = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    var unreadable = 0
    let records = files.compactMap { url -> Record? in
      guard url.pathExtension == "json",
            let id = UInt64(url.deletingPathExtension().lastPathComponent, radix: 16),
            path(id).lastPathComponent == url.lastPathComponent else { return nil }
      do { return try read(id) }
      catch { unreadable += 1; return nil }
    }.sorted {
      if $0.modified == $1.modified { return $0.id > $1.id }
      return ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast)
    }
    return (records, unreadable)
  }

  private func read(_ id: UInt64) throws -> Record {
    let file = path(id)
    let attrs = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
    guard attrs.isRegularFile == true, attrs.isSymbolicLink != true,
          let n = attrs.fileSize, n > 0, n <= 131072 else { throw LabFailure.load }
    let input = try FileHandle(forReadingFrom: file)
    defer { try? input.close() }
    let record = try JSONDecoder().decode(Record.self, from: input.read(upToCount: 131073) ?? Data())
    guard (record.generator == 1 && record.rules == nil) || (record.generator == 2 && record.rules != nil),
          record.id == id, id > 0, record.view.count == 5,
          !record.name.isEmpty, record.name.unicodeScalars.count <= 48,
          record.view.allSatisfy(\.isFinite) else { throw LabFailure.load }
    if let items = record.items {
      guard items.count <= 4096, items.allSatisfy({ $0.key >= 16 && (1...9999).contains($0.value) })
      else { throw LabFailure.load }
    }
    if let slots = record.slots {
      guard slots.count == 9, slots.allSatisfy({ $0 >= 16 }),
            let selected = record.selected, slots.indices.contains(selected),
            slots[selected] == record.held else { throw LabFailure.load }
    } else if record.selected != nil { throw LabFailure.load }
    return record
  }

  func persist(_ record: Record, new: Bool) throws {
    try prepare()
    let file = path(record.id)
    if !new {
      let old = try read(record.id)
      guard old.seed == record.seed, old.generator == record.generator, old.rules == record.rules
      else { throw LabFailure.save }
    }
    let bytes = try JSONEncoder().encode(record)
    guard bytes.count <= 131072 else { throw LabFailure.save }
    if new {
      let stage = folder.appendingPathComponent(".new-" + UUID().uuidString)
      try bytes.write(to: stage, options: .withoutOverwriting)
      defer { try? FileManager.default.removeItem(at: stage) }
      try FileManager.default.moveItem(at: stage, to: file)
    } else {
      try bytes.write(to: file, options: .atomic)
    }
  }

  func create(title: String, input: String, pack: LabResourcePack?, rules: HorizonRules = HorizonRules()) throws -> HorizonNativeSession {
    try prepare()
    let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard name.unicodeScalars.count <= 48, name.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw LabFailure.title }
    let text = Array(input.utf8)
    var seed: Int64 = 0
    guard text.withUnsafeBufferPointer({
      hpelab_solo_seed($0.baseAddress, $0.count, Int64.random(in: Int64.min...Int64.max), &seed)
    }) == 1 else { throw LabFailure.create }
    let id = UInt64.random(in: 1...UInt64.max)
    guard !FileManager.default.fileExists(atPath: path(id).path) else { throw LabFailure.create }
    let record = Record(id: id, name: name.isEmpty ? "Мир \(id & 65535)" : name,
                        seed: seed, generator: 2, view: [], held: 5 << 4, rules: rules)
    let session = try HorizonNativeSession(library: self, record: record)
    try session.configureMaterials(pack)
    try session.save()
    return session
  }

  func reopen(_ id: UInt64, pack: LabResourcePack?) throws -> HorizonNativeSession {
    try prepare()
    let record = try read(id)
    guard record.archived != true else { throw LabFailure.load }
    let session = try HorizonNativeSession(library: self, record: record)
    try session.configureMaterials(pack)
    return session
  }
}

extension LegacyPlayRoute {
  var solo: HorizonSoloLibrary { HorizonSoloLibrary(support: store.root) }

  func createSolo(title: String, seed: String, rules: HorizonRules = HorizonRules()) throws -> HorizonNativeSession {
    try solo.create(title: title, input: seed, pack: pack, rules: rules)
  }
  func openSolo(_ id: UInt64) throws -> HorizonNativeSession { try solo.reopen(id, pack: pack) }
}
#endif
