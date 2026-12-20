import SwiftUI
import Foundation
import UniformTypeIdentifiers
import UIKit
#if HORIZON_LEGACY_RESOURCE_FIXTURE || HPE_NATIVE_LEGACY
import CryptoKit
#endif
#if HPE_NATIVE_LEGACY
import Darwin
#endif

private typealias ZipProgress = @convention(c) (UnsafeMutableRawPointer?, Int32, UInt64, UInt64) -> Void
private typealias ZipCancelled = @convention(c) (UnsafeMutableRawPointer?) -> Int32
private typealias ZipError = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>) -> Void

@_silgen_name("voxel_unpack_resources")
private func unpackResources(_ zip:UnsafePointer<CChar>, _ output:UnsafePointer<CChar>,
    _ context:UnsafeMutableRawPointer, _ progress:ZipProgress, _ cancelled:ZipCancelled, _ failed:ZipError) -> Int32

private final class ResourceTransfer: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var committing = false
    var explanation: String? // Worker only; Rust invokes callbacks synchronously.
    let report: @Sendable (Int32, UInt64, UInt64) -> Void

    init(report: @escaping @Sendable (Int32, UInt64, UInt64) -> Void) { self.report = report }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func cancel() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !committing else { return false }
        stopped = true
        return true
    }
    func beginCommit() throws {
        lock.lock(); defer { lock.unlock() }
        if stopped { throw CancellationError() }
        committing = true
    }
}

enum PersonalResources {
    static let root = Resources.docs.appendingPathComponent(ResourcePackageRemoval.installedName,isDirectory:true)
    static let backup = Resources.docs.appendingPathComponent(ResourcePackageRemoval.recoveryName,isDirectory:true)
    static let maxDownload:Int64 = 1_073_741_824

    static var isInstalled: Bool {
        ResourcePackageRemoval.canLaunch(from:Resources.docs)
    }

    fileprivate static func install(_ archive:URL, accessFiles:Bool, transfer:ResourceTransfer) throws {
        if transfer.isCancelled { throw CancellationError() }
        let access = accessFiles && archive.startAccessingSecurityScopedResource()
        defer { if access { archive.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let staging = Resources.docs.appendingPathComponent(".voxel-import-"+UUID().uuidString,isDirectory:true)
        defer { try? fm.removeItem(at:staging) }
        let owner = Unmanaged.passRetained(transfer)
        defer { owner.release() }
        let result = archive.path.withCString { src in staging.path.withCString { dst in
            unpackResources(src, dst, owner.toOpaque(), { context, phase, done, total in
                guard let context else { return }
                Unmanaged<ResourceTransfer>.fromOpaque(context).takeUnretainedValue().report(phase,done,total)
            }, { context in
                guard let context else { return 1 }
                return Unmanaged<ResourceTransfer>.fromOpaque(context).takeUnretainedValue().isCancelled ? 1 : 0
            }, { context, reason in
                guard let context else { return }
                Unmanaged<ResourceTransfer>.fromOpaque(context).takeUnretainedValue().explanation = String(cString:reason)
            })
        }}
        if transfer.isCancelled { throw CancellationError() }
        guard result == 1 else {
            throw Resources.Problem(detail:transfer.explanation ?? "Не удалось установить ZIP.")
        }
        try ResourcePackageRemoval.recordOwnedFiles(in:staging)
        try transfer.beginCommit()
        transfer.report(3,0,0)
        if !fm.fileExists(atPath:root.path), fm.fileExists(atPath:backup.path) {
            try fm.moveItem(at:backup,to:root)
        }
        try ResourcePackageRemoval.retireRecovery(in:Resources.docs)
        let hadOld = fm.fileExists(atPath:root.path)
        if hadOld { try fm.moveItem(at:root,to:backup) }
        do { try fm.moveItem(at:staging,to:root) }
        catch {
            if hadOld && !fm.fileExists(atPath:root.path) { try? fm.moveItem(at:backup,to:root) }
            throw error
        }
        if hadOld { try? ResourcePackageRemoval.retireRecovery(in:Resources.docs) }
    }

    static func releaseLink(_ input:String) -> URL? {
        guard let u=URL(string:input.trimmingCharacters(in:.whitespacesAndNewlines)),
              u.scheme=="https", u.host?.lowercased()=="github.com", u.user==nil, u.password==nil,
              u.port==nil, u.fragment==nil,u.query==nil else {return nil}
        let p=u.pathComponents
        guard p.count==7, p[3]=="releases", p[4]=="download",
              p[6].lowercased().hasSuffix(".zip") else { return nil }
        return u
    }
}

private struct ResourceReleaseUnavailable: LocalizedError {
    var errorDescription: String? { "GitHub не нашёл ZIP по ссылке. Используй импорт ZIP из Файлов." }
}

private final class ResourceDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress:@Sendable (Int64,Int64)->Void
    private let finish:@Sendable (Result<URL,Error>)->Void
    private var result:Result<URL,Error>?
    init(progress:@escaping @Sendable (Int64,Int64)->Void, finish:@escaping @Sendable (Result<URL,Error>)->Void) {
        self.progress=progress; self.finish=finish
    }
    private func problem(_ msg:String) -> Result<URL,Error> {
        .failure(Resources.Problem(detail:msg))
    }
    func start(_ url:URL) -> URLSessionDownloadTask {
        let c=URLSessionConfiguration.ephemeral
        c.timeoutIntervalForResource=1800
        let session=URLSession(configuration:c,delegate:self,delegateQueue:nil)
        let task = session.downloadTask(with:url)
        task.resume()
        return task
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        guard let u=request.url, u.scheme=="https", u.user==nil, u.password==nil,
              let domain=u.host?.lowercased(),
              domain=="github.com" || domain.hasSuffix(".githubusercontent.com") else {
            completionHandler(nil); return
        }
        completionHandler(request)
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didWriteData:Int64,
                    totalBytesWritten:Int64,totalBytesExpectedToWrite:Int64) {
        if totalBytesWritten>PersonalResources.maxDownload || totalBytesExpectedToWrite>PersonalResources.maxDownload {
            result=problem("Архив слишком большой. Максимум — 1 ГБ.")
            downloadTask.cancel()
        } else { progress(totalBytesWritten,totalBytesExpectedToWrite) }
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didFinishDownloadingTo location:URL) {
        guard result==nil else{return}
        guard let http=downloadTask.response as? HTTPURLResponse else {
            result=problem("Не удалось получить ZIP с GitHub.");return
        }
        if http.statusCode==404 || http.statusCode==410 {
            result = .failure(ResourceReleaseUnavailable()); return
        }
        guard http.statusCode==200 else {
            result=problem("GitHub не отдал ZIP. Проверь прямую ссылку на файл релиза. Если архив приватный, скачай его в Safari после входа и выбери «Импорт из Файлов».")
            return
        }
        do {
            let size=try location.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            guard size>0,Int64(size)<=PersonalResources.maxDownload else {
                result=problem("Архив пуст или слишком большой.");return
            }
            let staged=FileManager.default.temporaryDirectory.appendingPathComponent("voxel-"+UUID().uuidString+".zip")
            try FileManager.default.moveItem(at:location,to:staged)
            result = .success(staged)
        } catch { result = .failure(error) }
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
        finish(result ?? .failure(error ?? Resources.Problem(detail:"Загрузка ZIP не завершилась.")))
        session.finishTasksAndInvalidate()
    }
}

@MainActor
private final class ResourceTransferModel: ObservableObject {
    enum Phase: Int { case idle, downloading, checking, unpacking, installing, cancelling, removing }
    enum Source { case download, files, removal }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var fraction: Double? = nil
    @Published private(set) var detail = ""
    @Published private(set) var issue: String? = nil
    @Published private(set) var notice: String? = nil
    @Published private(set) var installed = PersonalResources.isInstalled
    @Published private(set) var removable = ResourcePackageRemoval.hasRemovablePackage(in:Resources.docs)
    @Published private(set) var source: Source? = nil
    private var request: URLSessionDownloadTask?
    private var transfer: ResourceTransfer?
    private var identity: UUID?
    private var finished: (() -> Void)?

    var busy: Bool { phase != .idle }
    var canCancel: Bool { busy && phase != .installing && phase != .cancelling && phase != .removing }
    var progressTitle: String {
        switch phase {
        case .idle: return ""
        case .downloading: return "Скачивание ZIP"
        case .checking: return "Проверка архива"
        case .unpacking: return "Распаковка файлов"
        case .installing: return "Подключение пакета"
        case .cancelling: return "Отмена и очистка временных файлов"
        case .removing: return "Удаление пакета"
        }
    }

    private func start(_ source: Source, finished: @escaping () -> Void) -> UUID {
        let id = UUID()
        identity = id
        self.source = source
        self.finished = finished
        issue = nil; notice = nil; fraction = nil; detail = ""
        phase = source == .download ? .downloading : .checking
        transfer = ResourceTransfer { [weak self] stage, done, total in
            DispatchQueue.main.async { [weak self] in self?.report(id,stage,done,total) }
        }
        return id
    }

    func download(_ urls: [URL], finished: @escaping () -> Void) {
        guard !busy, let url = urls.first else { return }
        let id = start(.download,finished:finished)
        download(id,url,fallback:Array(urls.dropFirst()))
    }

    private func download(_ id: UUID, _ url: URL, fallback: [URL]) {
        request = ResourceDownload(progress: { [weak self] done, total in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.identity == id, self.phase == .downloading else { return }
                self.fraction = total > 0 ? min(1,Double(done)/Double(total)) : nil
                self.detail = Self.bytes(done,total)
            }
        }, finish: { [weak self] result in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.identity == id else {
                    if case .success(let zip) = result { try? FileManager.default.removeItem(at:zip) }
                    return
                }
                self.request = nil
                if self.phase == .cancelling {
                    if case .success(let zip) = result { try? FileManager.default.removeItem(at:zip) }
                    self.complete(id,nil)
                    return
                }
                switch result {
                case .success(let zip): self.extract(id,zip,downloaded:true)
                case .failure(let error) where error is ResourceReleaseUnavailable && !fallback.isEmpty:
                    self.fraction = nil; self.detail = ""
                    self.download(id,fallback[0],fallback:Array(fallback.dropFirst()))
                case .failure(let error): self.complete(id,error)
                }
            }
        }).start(url)
    }

    func importZIP(_ file: URL, finished: @escaping () -> Void) {
        guard !busy else {
            ResourceZIPPicker.removeImportedCopy(file)
            return
        }
        guard file.isFileURL, file.pathExtension.caseInsensitiveCompare("zip") == .orderedSame else {
            pickingFailed(Resources.Problem(detail:"Выбери ZIP-архив с ресурсами игры."))
            ResourceZIPPicker.removeImportedCopy(file)
            return
        }
        let id = start(.files,finished:finished)
        extract(id,file,downloaded:false)
    }

    func removePackage(finished: @escaping () -> Void) {
        guard !busy, removable, !Feedback.shared.starting else { return }
        phase = .removing
        source = .removal
        issue = nil; notice = nil; fraction = nil; detail = ""
        let documents = Resources.docs
        Task {
            defer {
                installed = PersonalResources.isInstalled
                removable = ResourcePackageRemoval.hasRemovablePackage(in:documents)
                phase = .idle
                finished()
            }
            do {
                let keptOtherFiles = try await Task.detached(priority:.userInitiated) {
                    try ResourcePackageRemoval.remove(in:documents)
                }.value
                notice = keptOtherFiles
                    ? "Пакет отключён, подтверждённые файлы пакета удалены. Остальные файлы оставлены на месте."
                    : "Пакет удалён. Сохранения и настройки на месте."
            } catch {
                issue = error.localizedDescription
            }
        }
    }

    func pickingFailed(_ error: Error) {
        guard !(error is CancellationError), (error as NSError).code != NSUserCancelledError else { return }
        issue = "Не удалось открыть выбранный ZIP. \(error.localizedDescription)"
    }

    func cancel() {
        guard canCancel, let transfer, transfer.cancel() else { return }
        phase = .cancelling; fraction = nil; detail = ""
        request?.cancel()
    }

    private func extract(_ id: UUID, _ file: URL, downloaded: Bool) {
        guard let transfer else {
            if downloaded { try? FileManager.default.removeItem(at:file) }
            return
        }
        phase = .checking; fraction = nil
        detail = downloaded ? "" : "Выбран архив: " + file.lastPathComponent
        Task {
            do {
                try await Task.detached(priority:.userInitiated) {
                    defer {
                        if downloaded { try? FileManager.default.removeItem(at:file) }
                        else { ResourceZIPPicker.removeImportedCopy(file) }
                    }
                    if !downloaded {
                        let home = URL(fileURLWithPath:NSHomeDirectory(),isDirectory:true)
                            .standardizedFileURL.resolvingSymlinksInPath()
                        let owned = file.standardizedFileURL.resolvingSymlinksInPath()
                        let info = try owned.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
                        guard owned.path.hasPrefix(home.path + "/"), info.isRegularFile == true,
                              let bytes = info.fileSize, bytes > 0 else {
                            throw Resources.Problem(detail:"Не удалось получить локальную копию ZIP из «Файлов».")
                        }
                        try PersonalResources.install(owned,accessFiles:false,transfer:transfer)
                    } else {
                        try PersonalResources.install(file,accessFiles:false,transfer:transfer)
                    }
                }.value
                complete(id,nil)
            } catch { complete(id,error) }
        }
    }

    private func report(_ id: UUID, _ stage: Int32, _ done: UInt64, _ total: UInt64) {
        guard identity == id, phase != .cancelling else { return }
        switch stage {
        case 0:
            phase = .checking
        case 1:
            phase = .unpacking
            fraction = total > 0 ? min(1,Double(done)/Double(total)) : nil
            detail = Self.bytes(Int64(done),Int64(total))
        case 3:
            phase = .installing
            fraction = nil
            detail = "Заменяем пакет после полной проверки."
        default: break
        }
    }

    private func complete(_ id: UUID, _ error: Error?) {
        guard identity == id else { return }
        let cancelled = phase == .cancelling || error is CancellationError
        phase = .idle; identity = nil; transfer = nil; request = nil
        fraction = nil; detail = ""
        installed = PersonalResources.isInstalled
        removable = ResourcePackageRemoval.hasRemovablePackage(in:Resources.docs)
        let completion = finished
        finished = nil
        defer { completion?() }
        if cancelled {
            notice = "Операция отменена. Данные игры не изменились."
        } else if let error {
            issue = (error as? Resources.Problem)?.detail ?? error.localizedDescription
        } else {
            notice = "Ресурсы игры загружены."
        }
    }

    private static func bytes(_ done: Int64, _ total: Int64) -> String {
        let value = ByteCountFormatter.string(fromByteCount:done,countStyle:.file)
        guard total > 0 else { return value }
        return "\(value) из \(ByteCountFormatter.string(fromByteCount:total,countStyle:.file))"
    }
}

#if HORIZON_LEGACY_RESOURCE_FIXTURE || HPE_NATIVE_LEGACY
// Only opt-in internal builds expose the separate, manually requested archive.
@MainActor private final class LegacyResourceFixture: ObservableObject {
    private static let release = "https://github.com/MEDA898/XorizonePE-ios-rust/releases/download/Resources-games-1-12-2-java/resources-1.12.2.zip"
    private nonisolated static let digest = "ef25eb1089dc81abf4107100c58af81ee4008a6d88fa879fba5c3884a8e39f66"
    #if HPE_NATIVE_LEGACY
    static let nativeDownload = LegacyResourceFixture()
    #endif
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    @Published private(set) var downloading = false
    @Published private(set) var received: Int64 = 0
    @Published private(set) var total: Int64 = 0
    private var request: URLSessionDownloadTask?

    var fraction: Double? {
        guard downloading, total > 0 else { return nil }
        return min(1, Double(received) / Double(total))
    }
    var downloadSize: String {
        let n = ByteCountFormatter.string(fromByteCount:received,countStyle:.file)
        guard total > 0 else { return n }
        return "\(n) из \(ByteCountFormatter.string(fromByteCount:total,countStyle:.file))"
    }

    func download() {
        guard !busy, let url = PersonalResources.releaseLink(Self.release) else { return }
        busy = true
        downloading = true
        received = 0
        total = 0
        status = "Скачиваю архив…"
        request = ResourceDownload(progress: { [weak self] done, expected in
            Task { @MainActor in
                guard let self, self.downloading else { return }
                self.received = max(self.received, done)
                self.total = max(self.total, expected)
            }
        }, finish: { [weak self] result in
            Task { @MainActor in
                guard let self else {
                    if case .success(let archive) = result { try? FileManager.default.removeItem(at:archive) }
                    return
                }
                self.request = nil
                self.downloading = false
                defer { self.busy = false }
                do {
                    let archive = try result.get()
                    self.status = "Проверяю целостность архива…"
                    #if HPE_NATIVE_LEGACY
                    let pack = try await Task.detached(priority:.utility) {
                        defer { try? FileManager.default.removeItem(at:archive) }
                        return try Self.installNative(archive, fromRelease:true)
                    }.value
                    LegacySelection.shared.didInstall(pack)
                    self.status = "Ресурсы 1.12.2 загружены."
                    #else
                    try await Task.detached(priority:.utility) { try Self.cacheVerified(archive) }.value
                    self.status = "Архив проверен и сохранён. Запуск 1.12.2 пока недоступен."
                    #endif
                } catch {
                    self.status = error.localizedDescription
                }
            }
        }).start(url)
    }

    #if HPE_NATIVE_LEGACY
    nonisolated static var nativeCache: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("horizon-pe-resource-fixtures/1.12.2/resources-1.12.2.zip")
    }

    nonisolated static func loadNativeCache() throws -> LabResourcePack? {
        let archive = nativeCache
        guard FileManager.default.fileExists(atPath:archive.path) else { return nil }
        try checkNativeInput(archive)
        return try LabResourcePack.load(archive)
    }

    private nonisolated static func checkNativeInput(_ file: URL) throws {
        let info = try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard file.isFileURL, file.pathExtension.lowercased() == "zip",
              info.isRegularFile == true, info.isSymbolicLink != true,
              let count = info.fileSize, count > 0, count <= 768 * 1024 * 1024 else {
            throw Resources.Problem(detail:"Выберите обычный ZIP с ресурсами 1.12.2.")
        }
    }

    nonisolated static func installNative(_ file: URL, fromRelease: Bool) throws -> LabResourcePack {
        try checkNativeInput(file)
        let fm = FileManager.default
        let destination = nativeCache
        let root = destination.deletingLastPathComponent()
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let staged = root.appendingPathComponent("." + UUID().uuidString + ".zip")
        defer { try? fm.removeItem(at:staged) }
        try fm.copyItem(at:file,to:staged)
        if fromRelease, try hash(staged) != digest {
            throw Resources.Problem(detail:"Контрольная сумма ресурсов 1.12.2 не совпала.")
        }
        let pack = try LabResourcePack.load(staged)
        let result=staged.path.withCString { src in
            destination.path.withCString { dst in Darwin.rename(src,dst) }
        }
        guard result == 0 else {
            throw Resources.Problem(detail:"Не удалось сохранить ресурсы 1.12.2.")
        }
        return pack
    }
    #endif

    private nonisolated static func cacheVerified(_ file: URL) throws {
        let fm = FileManager.default
        defer { try? fm.removeItem(at:file) }
        guard try hash(file) == digest else {
            throw Resources.Problem(detail:"Контрольная сумма ресурсов 1.12.2 не совпала.")
        }
        let support = try fm.url(for:.applicationSupportDirectory,in:.userDomainMask,
                                 appropriateFor:nil,create:true)
        let root = support.appendingPathComponent("horizon-pe-resource-fixtures",isDirectory:true)
                          .appendingPathComponent("1.12.2",isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let destination = root.appendingPathComponent("resources-1.12.2.zip",isDirectory:false)
        if fm.fileExists(atPath:destination.path), (try? hash(destination)) == digest { return }
        // Never unpack the legacy ZIP here: __MACOSX and all other entries
        // remain inert; the native adapter must validate their kind and paths.
        let staged = root.appendingPathComponent("." + UUID().uuidString + ".partial")
        defer { try? fm.removeItem(at:staged) }
        try fm.copyItem(at:file,to:staged)
        if fm.fileExists(atPath:destination.path) {
            _ = try fm.replaceItemAt(destination,withItemAt:staged)
        } else {
            try fm.moveItem(at:staged,to:destination)
        }
    }

    private nonisolated static func hash(_ url: URL) throws -> String {
        let properties = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard properties.isRegularFile == true, properties.isSymbolicLink != true,
              let expected=properties.fileSize, expected>0, Int64(expected)<=PersonalResources.maxDownload else {
            throw Resources.Problem(detail:"Некорректный архив ресурсов 1.12.2.")
        }
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        var state = SHA256()
        var bytes = 0
        while let chunk = try file.read(upToCount:256*1024), !chunk.isEmpty {
            bytes += chunk.count
            guard bytes <= expected else { throw Resources.Problem(detail:"Размер архива изменился.") }
            state.update(data:chunk)
        }
        guard bytes == expected else { throw Resources.Problem(detail:"Архив скачался не полностью.") }
        return state.finalize().map { String(format:"%02x",$0) }.joined()
    }
}
#endif

#if HPE_NATIVE_LEGACY
/// The saved version choice is independent of package availability.
@MainActor final class LegacySelection: ObservableObject {
    static let shared = LegacySelection()
    #if HPE_LEGACY_NATIVE_COPY
    nonisolated static var textureOverlayBaseArchive: URL { LegacyResourceFixture.nativeCache }
    #endif
    private static let key = "hpe.resourceVersion.legacy112"
    @Published private(set) var selected = UserDefaults.standard.bool(forKey:LegacySelection.key)
    @Published private(set) var pack: LabResourcePack?
    @Published private(set) var preparing = false
    @Published private(set) var issue: String?
    private var restored = false

    var canPlay: Bool {
        pack != nil && FileManager.default.fileExists(atPath:LegacyResourceFixture.nativeCache.path)
    }
    func resetIssue() { issue = nil }

    func chooseLegacy(_ value: Bool) {
        guard !PanelLook.isRelease else { return }
        selected = value
        UserDefaults.standard.set(value,forKey:Self.key)
    }

    func didInstall(_ installed: LabResourcePack) {
        restored = true
        issue = nil
        pack = installed
    }

    func restoreOnce() {
        guard !PanelLook.isRelease, !restored, !preparing, !LegacyResourceFixture.nativeDownload.busy else { return }
        restored = true
        preparing = true
        Task {
            defer { preparing = false }
            do {
                pack = try await Task.detached(priority:.utility) {
                    try LegacyResourceFixture.loadNativeCache()
                }.value
            } catch { issue = error.localizedDescription }
        }
    }

    func importZIP(_ source: Result<URL,Error>) {
        guard !PanelLook.isRelease, !preparing, !LegacyResourceFixture.nativeDownload.busy else { return }
        preparing = true
        issue = nil
        Task {
            defer { preparing = false }
            do {
                let url = try source.get()
                let result = try await Task.detached(priority:.userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try LegacyResourceFixture.installNative(url,fromRelease:false)
                }.value
                didInstall(result)
            } catch { issue = error.localizedDescription }
        }
    }
}

private struct LegacyPackageCard: View {
    let busy: Bool
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @ObservedObject private var download = LegacyResourceFixture.nativeDownload
    @ObservedObject private var selection = LegacySelection.shared
    @State private var picking = false

    var body: some View {
        VStack(spacing:12) {
            Card {
                PanelHeading(title:"Выбрать версию",icon:"square.stack")
                versionOption("26.3 Rust",isLegacy:false)
                versionOption("1.12.2 Rust",isLegacy:true)
            }
            Card {
                PanelHeading(title:selection.canPlay ? "Обновить пакет 1.12.2" : "Добавить пакет 1.12.2",
                             icon:"tray.and.arrow.down")
                Label(selection.canPlay ? "Ресурсы игры загружены" :
                    (selection.preparing ? "Проверяю ZIP…" : "Нужно загрузить"),
                    systemImage:selection.canPlay ? "checkmark.circle.fill" : "info.circle")
                    .accessibilityIdentifier("legacy.packageStatus")
                Text("Миры Horizon 1.12.2 с подгрузкой чанков и отдельными сохранениями.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
                Button {
                    selection.resetIssue()
                    download.download()
                } label: {
                    PanelOption(title:"Загрузить",subtitle:"Скачать пакет из релиза Horizon PE.",
                                icon:"arrow.down.circle.fill",selected:false,compact:true)
                }.buttonStyle(ChoicePress()).accessibilityIdentifier("legacy.download")
                    .disabled(picking || selection.preparing || download.busy)
                Button { picking = true } label: {
                    PanelOption(title:"Импорт ZIP",subtitle:"Выбрать совместимый архив в «Файлах».",
                                icon:"folder",selected:false,compact:true)
                }.buttonStyle(ChoicePress()).accessibilityIdentifier("legacy.local")
                    .disabled(picking || selection.preparing || download.busy)
                if let issue = selection.issue {
                    Text(issue).font(.footnote).foregroundStyle(.orange)
                } else if !download.busy && !download.status.isEmpty {
                    Text(download.status).font(.footnote)
                }
            }
            if download.busy || selection.preparing {
                Card {
                    let title = download.busy ? download.status : "Проверяю ZIP…"
                    PanelHeading(title:title,icon:"arrow.down.circle")
                    if let fraction = download.fraction {
                        ProgressView(value:fraction).accessibilityLabel(title)
                        Text("\(Int(fraction*100))%").font(.subheadline.monospacedDigit())
                    } else {
                        ProgressView().accessibilityLabel(title)
                    }
                    if download.downloading {
                        Text(download.downloadSize).font(.footnote.monospacedDigit())
                            .foregroundStyle(PanelLook.dim)
                    }
                }
            }
        }
        .disabled(busy)
        .fileImporter(isPresented:$picking,allowedContentTypes:[.zip]) { result in
            selection.importZIP(result)
        }
    }

    private func versionOption(_ title:String,isLegacy:Bool) -> some View {
        Button { selection.chooseLegacy(isLegacy) } label: {
            PanelOption(title:title,subtitle:selection.selected == isLegacy ? "Выбрано" : "Выбрать",
                        icon:"cube",selected:selection.selected == isLegacy,compact:true)
        }.buttonStyle(ChoicePress())
            .accessibilityIdentifier(isLegacy ? "legacy.select" : "game26.select")
    }
}

#endif

struct GameResourcesView:View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false
    @State private var selectedZIP: URL?
    @State private var confirmingRemoval = false
    @ObservedObject private var feedback = Feedback.shared
    @StateObject private var operation = ResourceTransferModel()
    #if HORIZON_LEGACY_RESOURCE_FIXTURE && !HPE_NATIVE_LEGACY
    @StateObject private var legacyFixture = LegacyResourceFixture()
    #endif
    private let bundledReleases = [
        "https://github.com/MEDA898/horizon-pe-resources-check/releases/download/resources/resources.zip",
        "https://github.com/MEDA898/voxel-resources-check/releases/download/resources/resources.zip"
    ]
    #if HPE_NATIVE_LEGACY
    private let catalogSection = "КАТАЛОГ  /  ВЕРСИИ"
    #else
    private let catalogSection = "КАТАЛОГ  /  JAVA 26.3"
    #endif
    private let accent = Color.mint
    let didInstall:()->Void
    var assistantRequest: LauncherAssistantControlRequest? = nil
    var assistantDidReveal: (LauncherAssistantControlRequest,Bool) -> Void = { _,_ in }

    private func download() {
        let urls = bundledReleases.compactMap { PersonalResources.releaseLink($0) }
        guard !urls.isEmpty else {
            operation.pickingFailed(Resources.Problem(detail:"В сборке указана неверная ссылка. Используй импорт ZIP."))
            return
        }
        operation.download(urls,finished:didInstall)
    }

    var body:some View {
        HorizonPanel(title:"Ресурсы игры",subtitle:"Текстуры, звуки и данные мира",
                     icon:"shippingbox",section:catalogSection,closeEnabled:!operation.busy,
                     chapters:Launcher.Page.resources.chapters,switchesChapters:true,
                     assistantRequest:assistantRequest,assistantDidReveal:assistantDidReveal,close:{dismiss()}) {
            PanoramaChapterContent(chapter:.package) {
                packageCard
                if PanelLook.isRelease {
                    releaseVersionCard
                } else {
                #if HPE_NATIVE_LEGACY
                LegacyPackageCard(busy: operation.busy || feedback.starting)
                #elseif HORIZON_LEGACY_RESOURCE_FIXTURE
                Card {
                    Text("1.12.2 · тестовый архив").font(.headline)
                    Text("Отдельный пакет данных. Не меняет игру 26.3 и не включает запуск 1.12.2.")
                        .font(.caption).foregroundStyle(PanelLook.dim)
                    Button("Загрузить") { legacyFixture.download() }
                        .launcherAction(look).disabled(legacyFixture.busy || operation.busy || feedback.starting)
                        .accessibilityIdentifier("legacy-resource-download-fixture")
                    if !legacyFixture.status.isEmpty { Text(legacyFixture.status).font(.footnote) }
                }
                #endif
                }
            }
            // Keep active progress and errors visible even if the player switches sections.
            if operation.busy { transferCard }
            if let issue = operation.issue { failureCard(issue) }
            if let notice = operation.notice {
                Card {
                    Label(notice,systemImage:operation.installed ? "checkmark.circle" : "info.circle")
                        .font(.subheadline)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            if !operation.busy {
                PanoramaChapterContent(chapter:.source) {
                    sourceCard
                    if PanelLook.isRelease { unavailableLegacyPackage }
                }
            }
        }
        .interactiveDismissDisabled(operation.busy)
        .assistantKeepOpen(operation.busy || choosing || confirmingRemoval)
        .alert("Удалить ресурсы игры?",isPresented:$confirmingRemoval) {
            Button("Отмена",role:.cancel) {}
            Button("Удалить пакет",role:.destructive) {
                guard !choosing, !feedback.starting else { return }
                operation.removePackage(finished:didInstall)
            }
        } message: {
            Text("Удалятся только файлы, которые принадлежат пакету. Если в папке есть другие файлы или пакет из старой версии, неподтверждённые файлы останутся. Миры, настройки и моды не затрагиваются. Чтобы играть снова, установи ресурсы.")
        }
        .sheet(isPresented:$choosing,onDismiss:importSelectedZIP) {
            ResourceZIPPicker { file in
                selectedZIP = file
                choosing = false
            }
        }
    }

    private func importSelectedZIP() {
        guard let file = selectedZIP else { return }
        selectedZIP = nil
        operation.importZIP(file,finished:didInstall)
    }

    private var packageCard:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.top,spacing:13) {
                Image(systemName:"cube.transparent.fill")
                    .font(.system(size:23,weight:.semibold))
                    .foregroundStyle(accent)
                    .frame(width:52,height:52)
                    .background(accent.opacity(0.13),in:RoundedRectangle(cornerRadius:12))
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:5) {
                    Text("Java Edition 26.3").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("Пакет ресурсов Horizon PE").font(.subheadline).foregroundStyle(PanelLook.dim)
                }
            }
            ViewThatFits(in:.horizontal) {
                HStack(spacing:12) { contentLabels }
                VStack(alignment:.leading,spacing:8) { contentLabels }
            }
            Divider()
            Label(operation.installed ? "Ресурсы игры загружены" : "Сначала установите ресурсы игры",
                  systemImage:operation.installed ? "checkmark.circle.fill" : "info.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(operation.installed ? accent : PanelLook.dim)
            if operation.removable, !operation.busy {
                Button {
                    confirmingRemoval = true
                } label: {
                    Label("Удалить пакет",systemImage:"trash")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(PanelLook.dim)
                        .padding(.horizontal,12)
                        .frame(minHeight:44)
                        .background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
                }
                .buttonStyle(ChoicePress())
                .disabled(choosing || feedback.starting)
                .accessibilityLabel("Удалить ресурсы игры")
            }
        }
        .padding(16).frame(maxWidth:.infinity,alignment:.leading)
        .background {
            if look == .classic {
                PixelFrame()
                    .fill(LinearGradient(colors:[accent.opacity(0.14),PanelLook.canvas],startPoint:.topLeading,endPoint:.bottomTrailing))
            }
        }
        .pixelFrame(edge: accent.opacity(0.4))
    }

    @ViewBuilder private var contentLabels:some View {
        Label("Текстуры",systemImage:"square.3.layers.3d")
        Label("Звуки",systemImage:"waveform")
        Label("Генерация",systemImage:"mountain.2")
    }

    private var releaseVersionCard: some View {
        Card {
            PanelHeading(title:"Выбрать версию",icon:"square.stack")
            PanelOption(title:"26.3 Rust",subtitle:operation.installed ? "Выбрано" : "Нужно загрузить ресурсы",
                        icon:"cube",selected:operation.installed,compact:true)
            PanelOption(title:"1.12.2 Rust",subtitle:"В разработке, не поддерживается",
                        icon:"lock",selected:false,compact:true)
                .accessibilityIdentifier("legacy.releaseUnavailable")
        }
    }

    private var unavailableLegacyPackage: some View {
        Card {
            PanelHeading(title:"Пакет 1.12.2",icon:"lock")
            Text("В разработке, не поддерживается").font(.footnote).foregroundStyle(PanelLook.dim)
        }
    }

    private var sourceCard:some View {
        Card {
            let suffix = PanelLook.isRelease ? " 26.3" : ""
            PanelHeading(title:(operation.installed ? "Обновить пакет" : "Добавить пакет") + suffix,icon:"tray.and.arrow.down")
            Button(action:download) {
                PanelOption(title:"Загрузить",subtitle:"Скачать пакет из релиза Horizon PE.",icon:"arrow.down.circle.fill",
                            selected:false,compact:true)
            }.buttonStyle(ChoicePress())
            .assistantEndpoint(.control(.download)) { action in
                guard action == .downloadResources, !operation.busy, !choosing, !feedback.starting else {
                    return "Загрузка сейчас недоступна."
                }
                download()
                return operation.busy ? nil : "Не удалось начать загрузку."
            }
            Button { choosing = true } label:{
                PanelOption(title:"Импорт ZIP",subtitle:"Выбрать совместимый архив в приложении «Файлы».",
                            icon:"folder",selected:false,compact:true)
            }.buttonStyle(ChoicePress())
            .disabled(choosing)
            Text("При отмене или ошибке прежний пакет останется на месте. Сохранения миров не меняются.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
    }

    private var transferCard:some View {
        Card {
            PanelHeading(title:operation.progressTitle,icon:"arrow.down.circle")
            if let fraction = operation.fraction {
                ProgressView(value:fraction)
                    .accessibilityLabel(operation.progressTitle)
                Text("\(Int(fraction*100))%").font(.subheadline.monospacedDigit())
            } else {
                ProgressView().accessibilityLabel(operation.progressTitle)
            }
            if !operation.detail.isEmpty {
                Text(operation.detail).font(.footnote).monospacedDigit().foregroundStyle(PanelLook.dim)
            }
            if operation.canCancel {
                Button("Отменить",action:operation.cancel)
                    .launcherAction(look)
            }
        }.tint(accent)
    }

    private func failureCard(_ issue: String) -> some View {
        Card {
            PanelHeading(title:operation.source == .removal ? "Не удалось удалить пакет" : "Пакет не установлен",icon:"exclamationmark.triangle")
            Text(issue).font(.subheadline).foregroundStyle(PanelLook.dim).textSelection(.enabled)
            if operation.source == .download {
                Button("Повторить загрузку",action:download).launcherAction(look)
            } else if operation.source != .removal {
                Button("Выбрать другой ZIP") { choosing = true }.launcherAction(look)
            }
        }.tint(accent)
    }
}


/// The provider materializes one read-only copy; the user's original is never removed.
private struct ResourceZIPPicker: UIViewControllerRepresentable {
    let finish: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish:finish) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Some providers label ZIPs as generic data. The importer validates .zip and the archive itself.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes:[.zip,.archive,.data],asCopy:true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {
        context.coordinator.finish = finish
    }

    nonisolated static func removeImportedCopy(_ url: URL) {
        guard url.isFileURL else { return }
        let temp = FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let inbox = Resources.docs.appendingPathComponent("Inbox",isDirectory:true)
            .standardizedFileURL.resolvingSymlinksInPath()
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        guard [temp,inbox].contains(where:{ resolved.path.hasPrefix($0.path + "/") }),
              (try? resolved.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else { return }
        try? FileManager.default.removeItem(at:resolved)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var finish: (URL?) -> Void
        private var finished = false
        init(finish: @escaping (URL?) -> Void) { self.finish = finish }
        func documentPicker(_ controller: UIDocumentPickerViewController,didPickDocumentsAt urls: [URL]) {
            complete(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { complete(nil) }
        private func complete(_ file: URL?) {
            guard !finished else { return }
            finished = true
            finish(file)
        }
    }
}
