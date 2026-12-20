#if HPE_NATIVE_LEGACY || HPE_LEGACY_NATIVE_COPY
import Foundation
#if canImport(Metal)
import Metal
#endif

/// Shared player, CPU geometry and controls for native Horizon worlds.
/// Imported copies retain their own explicit constructor and storage root.
typealias LabNativeCopy = HorizonNativeSession
final class HorizonNativeSession: @unchecked Sendable {
  struct Position: Sendable {
    let x,y,z: Double
  }
  struct Camera {
    let position: Position
    let yaw,pitch: Double
  }
  struct Chunk {
    let revision: UInt64
    let origin: SIMD2<Int32>
    let data: Data
  }
  #if canImport(Metal)
  struct MetalChunk {
    let revision: UInt64
    let origin: SIMD2<Int32>
    let buffer: MTLBuffer
    var vertexCount: Int { buffer.length/(2*MemoryLayout<UInt32>.stride) }
  }
  #endif
  enum Edit {
    case none, mine, place(id: UInt16, metadata: UInt8)
  }
  enum Failure: LocalizedError {
    case selection, input, open, closed, step, camera, mesh, save, buffer, materials

    var errorDescription: String? {
      switch self {
      case .selection: "Не удалось получить доступ к выбранной копии мира."
      case .input: "Недопустимый сид, позиция или параметры мира."
      case .open: "Не удалось открыть мир. Проверьте доступ к сохранению."
      case .closed: "Мир уже закрыт."
      case .step: "Ядро не смогло выполнить шаг в мире."
      case .camera: "Положение камеры в мире недоступно."
      case .mesh: "Ядро не смогло передать данные чанков для отрисовки."
      case .save: "Не удалось сохранить мир. Можно повторить попытку."
      case .buffer: "Не удалось выделить Metal-буфер чанка."
      case .materials: "Не удалось подключить поддерживаемые текстуры пакета."
      }
    }
  }

  // The lock protects all handle/scope access after initialization.
  private let lock=NSLock()
  private var handle: OpaquePointer?
  // Region reads are lazy. Hold access across the whole lifetime, not just open.
  private var scopedCopy: URL?

  #if HPE_NATIVE_LEGACY
  private var library: HorizonSoloLibrary?
  private var metadata: HorizonSoloLibrary.Record?
  var worldSeed: Int64? { lock.lock(); defer { lock.unlock() }; return metadata?.seed }
  init(library: HorizonSoloLibrary, record: HorizonSoloLibrary.Record) throws {
    self.library = library
    self.metadata = record
    limited = record.mode == .gathering
    commands = record.rules?.commands == true
    let starter = record.rules?.bonus == true && record.bonusTaken != true
    self.slots = record.slots ?? Array(repeating: record.held, count: 9)
    self.activeSlot = record.selected ?? 0
    self.hasSavedSlots = record.slots != nil
    let result = library.folder.path.withCString { base in
      record.view.withUnsafeBufferPointer { camera in
        hpelab_solo_open_config(base, record.id, record.seed, 2,
                                camera.baseAddress, camera.count, record.rules?.flags ?? 0)
      }
    }
    guard let opened = result else { throw Failure.open }
    let words = (record.items ?? [:]).flatMap { [$0.key, UInt16($0.value)] }
    let flags: UInt8 = (limited ? 1 : 0) | (commands ? 2 : 0) | (starter ? 4 : 0)
    let ok = words.withUnsafeBufferPointer { hpelab_bag_restore(opened, flags, $0.baseAddress, $0.count) }
    guard ok == 1 else { hpelab_native_close(opened); throw Failure.open }
    handle = opened
  }
  #else
  var worldSeed: Int64? { nil }
  #endif

  private(set) var limited = false
  private(set) var commands = false
  private static func snapshot(_ active: OpaquePointer) throws -> (items: [UInt16:Int], starter: Bool) {
    var words = [UInt16](repeating: 0, count: 8193)
    let size = words.withUnsafeMutableBufferPointer {
      hpelab_bag_snapshot(active, $0.baseAddress, $0.count)
    }
    guard size > 0, size <= words.count, size % 2 == 1 else { throw Failure.save }
    var items = [UInt16:Int]()
    for n in stride(from: 1, to: size, by: 2) { items[words[n]] = Int(words[n+1]) }
    return (items, words[0] == 1)
  }

  var inventory: [UInt16:Int] { (try? withHandle { try Self.snapshot($0).items }) ?? [:] }
  var starterAvailable: Bool { (try? withHandle { try Self.snapshot($0).starter }) ?? false }

  func grantSelected() -> Bool {
    (try? withHandle { hpelab_bag_action($0, 1, slots[activeSlot]) == 1 }) ?? false
  }

  func craft(_ target: UInt16) -> Bool {
    (try? withHandle { active in
      guard hpelab_bag_action(active, 2, target) == 1 else { return false }
      slots[activeSlot] = target
      return true
    }) ?? false
  }

  private var slots = [UInt16](repeating: 5 << 4, count: 9)
  private var activeSlot = 0
  private var hasSavedSlots = false
  var quickbar: (slots: [UInt16], selected: Int) {
    lock.lock(); defer { lock.unlock() }
    return (slots, activeSlot)
  }
  func selectSlot(_ index: Int) {
    lock.lock(); defer { lock.unlock() }
    if slots.indices.contains(index) { activeSlot = index }
  }
  var held: UInt16 {
    get { lock.lock(); defer { lock.unlock() }; return slots[activeSlot] }
    set {
      lock.lock(); defer { lock.unlock() }
      if newValue >= 16 { slots[activeSlot] = newValue }
    }
  }

  func block(_ x: Int32, _ y: Int32, _ z: Int32) throws -> UInt16? {
    try withHandle { UInt16(exactly: hpelab_native_cell($0, x, y, z)) }
  }
  var residentCount: Int { (try? withHandle { hpelab_native_chunk_count($0) }) ?? 0 }

  #if HPE_LEGACY_NATIVE_COPY && canImport(Darwin)
  init(appSupport: URL, authorizedCopy: URL, overlayID: UInt64,
       seed: Int64, spawn: Position, radius: UInt8 = 1) throws {
    guard appSupport.isFileURL,authorizedCopy.isFileURL,overlayID != 0,
          (1...4).contains(radius),spawn.x.isFinite,spawn.y.isFinite,spawn.z.isFinite,
          !appSupport.path.utf8.contains(0),!authorizedCopy.path.utf8.contains(0)
    else { throw Failure.input }
    let scoped=authorizedCopy.startAccessingSecurityScopedResource()
    var keepScope=false
    defer {
      if scoped && !keepScope { authorizedCopy.stopAccessingSecurityScopedResource() }
    }
    let expected=appSupport.resolvingSymlinksInPath()
      .appendingPathComponent("HorizonLegacyLab/NativeCopies",isDirectory:true)
      .standardizedFileURL.path
    let realCopy=authorizedCopy.resolvingSymlinksInPath().standardizedFileURL.path
    let isStaged=realCopy.hasPrefix(expected+"/")
    guard scoped || isStaged,
          (try? authorizedCopy.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]))
            .map({ $0.isDirectory == true && $0.isSymbolicLink != true }) == true
    else { throw Failure.selection }
    try FileManager.default.createDirectory(at:appSupport,withIntermediateDirectories:true)
    guard let opened=appSupport.path.withCString({ base in
      realCopy.withCString { source in
        hpelab_native_open_copy(base,source,overlayID,seed,radius,spawn.x,spawn.y,spawn.z)
      }
    }) else { throw Failure.open }
    handle=opened
    if scoped { scopedCopy=authorizedCopy; keepScope=true }
  }

  #endif

  deinit { close() }

  @discardableResult
  func step(seconds: Double, movement: SIMD2<Double>, look: SIMD2<Double>,
            jump: Bool = false, edit: Edit = .none) throws -> Bool {
    guard (0...0.25).contains(seconds),movement.x.isFinite,movement.y.isFinite,
          look.x.isFinite,look.y.isFinite else { throw Failure.input }
    let action: UInt8
    let id: UInt16
    let metadata: UInt8
    switch edit {
    case .none: action=0; id=0; metadata=0
    case .mine: action=1; id=0; metadata=0
    case let .place(block,variant):
      guard block>0,block<=4095,variant<=15 else { throw Failure.input }
      action=2; id=block; metadata=variant
    }
    return try withHandle { active in
      let code=hpelab_native_step(active,seconds,movement.x,movement.y,look.x,look.y,
                                 jump ? 1 : 0,action,id,metadata)
      guard code == 1 || code == 2 else { throw Failure.step }
      return code == 2
    }
  }

  /// Rust emits positions relative to the current chunk anchor, sharing the
  /// terrain's view space even at large or negative world coordinates.
  func animals() throws -> [Float] {
    try withHandle { active in
      var boxes = [Float](repeating: 0, count: 768)
      let count = boxes.withUnsafeMutableBufferPointer {
        hpelab_native_instances(active, $0.baseAddress, $0.count)
      }
      guard count <= 64 else { throw Failure.mesh }
      boxes.removeLast(768 - count * 12)
      return boxes
    }
  }

  var changedID: UInt16 { (try? withHandle { hpelab_native_changed_id($0) }) ?? 0 }

  /// x/y/z are the absolute player feet position in the world,
  /// not a chunk-relative renderer anchor.
  func camera() throws -> Camera {
    try withHandle { active in
      var values=[Double](repeating:0,count:5)
      let ok=values.withUnsafeMutableBufferPointer {
        hpelab_native_camera(active,$0.baseAddress,$0.count)
      }
      guard ok == 1,values.allSatisfy(\.isFinite) else { throw Failure.camera }
      return Camera(position:Position(x:values[0],y:values[1],z:values[2]),
                    yaw:values[3],pitch:values[4])
    }
  }

  func configureMaterials(_ pack: LabResourcePack?) throws {
    guard let pack else { return }
    // Retain fallback mappings when the package has no numeric registry.
    let known:[UInt8]=[1,2,3,4,5,12,17,18]
    let entries=known.filter { pack.mask & (UInt32(1)<<UInt32($0)) != 0 }
      .map { HPELabNativeMaterial(id:UInt16($0),metadata:0,slot:$0,opaque:$0 == 18 ? 0 : 1) }
    try withHandle { active in
      let code=entries.withUnsafeBufferPointer {
        hpelab_native_materials(active,$0.baseAddress,$0.count,pack.mask)
      }
      guard code==1 else { throw Failure.materials }
      if !pack.states.isEmpty {
        let words = pack.states.flatMap(\.record)
        let ok = words.withUnsafeBufferPointer {
          hpelab_native_palette(active, $0.baseAddress, $0.count, pack.layers)
        }
        guard ok == 1 else { throw Failure.materials }
      }
    }
    let wires = pack.availableStates.map(\.wire)
    guard !wires.isEmpty else { throw Failure.materials }
    let knownStates = Set(wires)
    var ids = Set<UInt16>()
    let diverse = wires.filter { ids.insert($0 >> 4).inserted }
    let primary = Set(diverse)
    let choices = diverse + wires.filter { !primary.contains($0) }
    lock.lock(); defer { lock.unlock() }
    let old = slots[activeSlot]
    for index in slots.indices where !hasSavedSlots || !knownStates.contains(slots[index]) {
      slots[index] = choices[index % choices.count]
    }
    if !hasSavedSlots, knownStates.contains(old) {
      if let index = slots.firstIndex(of: old) { activeSlot = index }
      else { slots[activeSlot] = old }
    }
    hasSavedSlots = true
  }

  /// Matches the existing chunk renderer's packed uint2 and signed X/Z origin.
  func chunkMeshes() throws -> [Chunk] { try meshChanges(retaining: [:]).uploads }

  /// Cache keys are per session and retire whenever any visible face could
  /// change. Count both shared and fresh buffers against the same mesh budget.
  func meshChanges(retaining sizes: [UInt64: Int]) throws -> (reuse: [UInt64], uploads: [Chunk]) {
    try withHandle { active in
      let count=hpelab_native_chunk_count(active)
      guard count>0,count<=81 else { throw Failure.mesh }
      let maxBytes=64*1024*1024
      var bytesRead=0
      var reuse = [UInt64]()
      var chunks=[Chunk]()
      chunks.reserveCapacity(count)
      for index in 0..<count {
        let revision = hpelab_native_mesh_revision(active, index)
        guard revision > 0 else { throw Failure.mesh }
        if let bytes = sizes[revision] {
          guard bytes >= 0, bytes <= maxBytes - bytesRead else { throw Failure.mesh }
          bytesRead += bytes
          reuse.append(revision)
          continue
        }
        var mesh=HPELabNativeMeshView(origin_x:0,origin_z:0,words:nil,word_count:0)
        guard hpelab_native_mesh(active,index,&mesh)==1,
              mesh.word_count<=1<<20,mesh.word_count%12==0 else { throw Failure.mesh }
        if mesh.word_count==0 { continue }
        guard let words=mesh.words else { throw Failure.mesh }
        let bytes=mesh.word_count*MemoryLayout<UInt32>.stride
        guard bytesRead<=maxBytes-bytes else { throw Failure.mesh }
        bytesRead += bytes
        chunks.append(Chunk(revision: revision, origin:SIMD2(mesh.origin_x,mesh.origin_z),
                            data:Data(bytes:words,count:bytes)))
      }
      return (reuse, chunks)
    }
  }

  #if canImport(Metal)
  /// Uploads the exact native mesh. A renderer uses the same buffer offsets
  /// as LabRenderer's chunk shader, subtracting its signed X/Z camera anchor.
  func metalGeometry(device: MTLDevice, reusing previous: [MetalChunk] = []) throws -> [MetalChunk] {
    let byRevision = Dictionary(uniqueKeysWithValues: previous.map { ($0.revision, $0) })
    let changes = try meshChanges(retaining: byRevision.mapValues { $0.buffer.length })
    let retained = changes.reuse.compactMap { byRevision[$0] }
    return try retained + changes.uploads.map { chunk in
      let buffer=chunk.data.withUnsafeBytes { bytes -> MTLBuffer? in
        guard let pointer=bytes.baseAddress else { return nil }
        return device.makeBuffer(bytes:pointer,length:bytes.count,options:.storageModeShared)
      }
      guard let buffer else { throw Failure.buffer }
      return MetalChunk(revision:chunk.revision, origin:chunk.origin,buffer:buffer)
    }
  }

  #endif

  func save() throws {
    try withHandle { active in
      guard hpelab_native_save(active)==1 else { throw Failure.save }
      #if HPE_NATIVE_LEGACY
      if let library, var record = metadata {
        var camera = [Double](repeating: 0, count: 5)
        guard hpelab_native_camera(active, &camera, 5) == 1 else { throw Failure.camera }
        let new = record.view.isEmpty
        record.view = camera
        record.held = slots[activeSlot]
        record.slots = slots
        record.selected = activeSlot
        if record.rules != nil {
          let bag = try Self.snapshot(active)
          record.items = bag.items
          record.bonusTaken = record.rules?.bonus == true && !bag.starter
        }
        record.modified = Date()
        try library.persist(record, new: new)
        metadata = record
      }
      #endif
    }
  }

  func close() {
    lock.lock()
    defer { lock.unlock() }
    if let handle { hpelab_native_close(handle); self.handle=nil }
    #if canImport(Darwin)
    scopedCopy?.stopAccessingSecurityScopedResource()
    #endif
    scopedCopy=nil
  }

  private func withHandle<T>(_ perform:(OpaquePointer) throws -> T) throws -> T {
    lock.lock()
    defer { lock.unlock() }
    guard let handle else { throw Failure.closed }
    return try perform(handle)
  }
}
#endif
