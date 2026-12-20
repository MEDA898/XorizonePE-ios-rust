#if HPE_LEGACY_NATIVE_COPY
import Foundation
import Darwin

/// Source snapshots live under app-owned Application Support, distinct from
/// the Rust overlay store. A published snapshot is never updated in place.
actor LabNativeCopyLibrary {
  static let shared=LabNativeCopyLibrary(appSupport:.applicationSupportDirectory)

  struct Entry: Codable, Identifiable, Sendable {
    let id: UUID
    let overlayID: UInt64
    let name: String
    let seed: Int64
    let spawnX,spawnY,spawnZ: Double
    let regions: [String]
    var spawn: LabNativeCopy.Position { .init(x:spawnX,y:spawnY,z:spawnZ) }
  }
  enum Problem: LocalizedError {
    case unavailable, snapshot, region, cap, changed, corrupt
    var errorDescription: String? {
      switch self {
      case .unavailable: "Не удалось получить доступ к выбранной папке копии."
      case .snapshot: "Выбери обычную папку копии с level.dat и папкой region, без ссылок."
      case .region: "Не найден один из файлов региона вокруг указанной стартовой точки."
      case .cap: "Проверенный набор файлов превышает лимит 64 МБ."
      case .changed: "Копия изменилась во время импорта. Закрой её в игре и повтори."
      case .corrupt: "Не удаётся прочитать запись локальной копии. Запись и её сохранения не удалены."
      }
    }
  }

  private let appSupport: URL
  private let fm=FileManager.default
  private var library: URL {
    appSupport.appendingPathComponent("HorizonLegacyLab/NativeCopies",isDirectory:true)
  }
  init(appSupport:URL) { self.appSupport=appSupport }

  /// Do not hide a damaged entry or silently replace its storage identity.
  func entries() throws -> [Entry] {
    guard fm.fileExists(atPath:library.path) else { return [] }
    try requireDirectory(library)
    let children=try fm.contentsOfDirectory(at:library,includingPropertiesForKeys:nil,
                                            options:.skipsHiddenFiles)
    return try children.compactMap { folder -> Entry? in
      guard let id=UUID(uuidString:folder.lastPathComponent) else { return nil }
      return try readEntry(id)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  func stage(selected:URL, seed:Int64, spawn:LabNativeCopy.Position) throws -> Entry {
    guard selected.isFileURL, selected.startAccessingSecurityScopedResource() else {
      throw Problem.unavailable
    }
    defer { selected.stopAccessingSecurityScopedResource() }
    try requireDirectory(selected)
    let source=selected.resolvingSymlinksInPath().standardizedFileURL
    let regions=try Self.requiredRegions(spawn)
    let sourceFD=source.path.withCString { Darwin.open($0,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC) }
    guard sourceFD>=0 else { throw Problem.snapshot }
    defer { Darwin.close(sourceFD) }
    let regionsFD="region".withCString {
      Darwin.openat(sourceFD,$0,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
    }
    guard regionsFD>=0 else { throw Problem.snapshot }
    defer { Darwin.close(regionsFD) }
    try fm.createDirectory(at:library,withIntermediateDirectories:true)
    try requireDirectory(library)

    let existing=Set(try entries().map(\.overlayID))
    var overlay=UInt64.random(in:1...UInt64.max)
    while existing.contains(overlay) { overlay=UInt64.random(in:1...UInt64.max) }
    let entry=Entry(id:UUID(),overlayID:overlay,name:String(source.lastPathComponent.prefix(80)),
                    seed:seed,spawnX:spawn.x,spawnY:spawn.y,spawnZ:spawn.z,regions:regions)
    // The validation path must also be an app-owned staged copy so native
    // side effects stay inside temporary private Application Support.
    let transaction=library.appendingPathComponent(".import-"+entry.id.uuidString,isDirectory:true)
    let validation=transaction.appendingPathComponent("Validation",isDirectory:true)
    let item=validation.appendingPathComponent("HorizonLegacyLab/NativeCopies/\(entry.id.uuidString)",
                                               isDirectory:true)
    let snapshot=item.appendingPathComponent("Snapshot",isDirectory:true)
    let destinationRegions=snapshot.appendingPathComponent("region",isDirectory:true)
    defer { try? fm.removeItem(at:transaction) }
    try fm.createDirectory(at:destinationRegions,withIntermediateDirectories:true)

    var remaining=64*1024*1024
    try copyBounded(parent:sourceFD,name:"level.dat",to:snapshot.appendingPathComponent("level.dat"),
                    remaining:&remaining,maxFile:4*1024*1024)
    for region in regions {
      try Task.checkCancellation()
      try copyBounded(parent:regionsFD,name:region,to:destinationRegions.appendingPathComponent(region),
                      remaining:&remaining,maxFile:64*1024*1024)
    }

    // Validate the actual snapshot, including the native radius-1 starting
    // chunk window and selected seed, without writing the permanent overlay.
    let probe=try LabNativeCopy(appSupport:validation,authorizedCopy:snapshot,
                                overlayID:entry.overlayID,seed:entry.seed,spawn:entry.spawn)
    probe.close()
    try Task.checkCancellation()
    let record=item.appendingPathComponent("manifest.json")
    try JSONEncoder().encode(entry).write(to:record,options:.atomic)
    try fm.setAttributes([.posixPermissions:0o400],ofItemAtPath:record.path)
    // Same-volume rename publishes the completed snapshot and its ID together.
    try fm.moveItem(at:item,to:library.appendingPathComponent(entry.id.uuidString,isDirectory:true))
    return entry
  }

  func reopen(_ id:UUID) throws -> LabNativeCopy {
    let entry=try readEntry(id)
    let snapshot=library.appendingPathComponent(id.uuidString,isDirectory:true)
      .appendingPathComponent("Snapshot",isDirectory:true)
    // No create-new path, deletion or ID rotation on failure.
    return try LabNativeCopy(appSupport:appSupport,authorizedCopy:snapshot,
                             overlayID:entry.overlayID,seed:entry.seed,spawn:entry.spawn)
  }

  private func readEntry(_ id:UUID) throws -> Entry {
    let folder=library.appendingPathComponent(id.uuidString,isDirectory:true)
    do {
      try requireDirectory(folder)
      let manifest=folder.appendingPathComponent("manifest.json")
      let metadata=try manifest.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
      guard metadata.isRegularFile==true,metadata.isSymbolicLink != true,
            let len=metadata.fileSize,len>0,len<=4096 else { throw Problem.corrupt }
      let input=try FileHandle(forReadingFrom:manifest)
      defer { try? input.close() }
      guard let data=try input.read(upToCount:4097),data.count==len else { throw Problem.corrupt }
      let entry=try JSONDecoder().decode(Entry.self,from:data)
      guard entry.id==id,entry.overlayID != 0,entry.regions == (try Self.requiredRegions(entry.spawn))
      else { throw Problem.corrupt }
      return entry
    } catch { throw Problem.corrupt }
  }

  private func requireDirectory(_ url:URL) throws {
    let values=try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
    guard values.isDirectory==true,values.isSymbolicLink != true else { throw Problem.snapshot }
  }

  private func copyBounded(parent:Int32,name:String,to target:URL,remaining:inout Int,maxFile:Int) throws {
    // openat + no-follow keeps all reads on the selected directory descriptors,
    // even if a provider mutates a directory or link during import.
    let fd=name.withCString { Darwin.openat(parent,$0,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC) }
    guard fd>=0 else { throw name=="level.dat" ? Problem.snapshot : Problem.region }
    defer { Darwin.close(fd) }
    var before=stat()
    guard Darwin.fstat(fd,&before)==0,(before.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG),
          let expected=Int(exactly:before.st_size),expected>0 else { throw Problem.snapshot }
    guard expected<=remaining,expected<=maxFile else { throw Problem.cap }
    let input=FileHandle(fileDescriptor:fd,closeOnDealloc:false)
    guard fm.createFile(atPath:target.path,contents:nil,attributes:[.posixPermissions:0o600])
    else { throw Problem.snapshot }
    let output=try FileHandle(forWritingTo:target)
    defer { try? output.close() }
    var copied=0
    while let bytes=try input.read(upToCount:131_072),!bytes.isEmpty {
      try Task.checkCancellation()
      guard bytes.count<=expected-copied else { throw Problem.changed }
      try output.write(contentsOf:bytes)
      copied += bytes.count
    }
    var after=stat()
    guard copied==expected,Darwin.fstat(fd,&after)==0,after.st_size==before.st_size,
          before.st_mtimespec.tv_sec==after.st_mtimespec.tv_sec,
          before.st_mtimespec.tv_nsec==after.st_mtimespec.tv_nsec else { throw Problem.changed }
    try output.synchronize()
    try fm.setAttributes([.posixPermissions:0o400],ofItemAtPath:target.path)
    remaining -= copied
  }

  /// A radius-1 starting window can straddle at most 4 Anvil regions.
  /// Negative coordinates use mathematical floor, not truncation toward zero.
  static func requiredRegions(_ p:LabNativeCopy.Position) throws -> [String] {
    guard p.x.isFinite,p.y.isFinite,p.z.isFinite,abs(p.x)<29_999_968,abs(p.z)<29_999_968,
          (0..<256).contains(p.y) else { throw LabNativeCopy.Failure.input }
    let cx=Int(floor(p.x/16)),cz=Int(floor(p.z/16))
    let minX=Int(floor(Double(cx-1)/32)),maxX=Int(floor(Double(cx+1)/32))
    let minZ=Int(floor(Double(cz-1)/32)),maxZ=Int(floor(Double(cz+1)/32))
    return (minX...maxX).flatMap { x in (minZ...maxZ).map { z in "r.\(x).\(z).mca" } }
  }
}
#endif
