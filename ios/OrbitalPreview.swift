import SwiftUI
import CryptoKit
import Foundation

enum OrbitalPreview {
    enum Failure: LocalizedError {
        case unavailable, invalid, occupied, notInstalled, download
        var errorDescription: String? {
            switch self {
            case .unavailable: return "Пакет Orbital Laser не включён в эту сборку."
            case .invalid: return "Не удалось подтвердить целостность Orbital Laser."
            case .occupied: return "Уже существует другой orbital.hmod. Он не был изменён."
            case .notInstalled: return "Сначала установи Orbital Laser."
            case .download: return "Не удалось скачать Orbital Laser. Проверь интернет и повтори установку."
            }
        }
    }
    struct Package: Decodable {
        let version: String
        let runtime_sha256: String
        let content_sha256: String
        let content_url: URL?
        let content_bytes: Int?
    }
    enum State: Sendable, Equatable { case missing, installed, enabled }
    enum Action: Sendable { case install, enable, disable, remove }

    private static let fm = FileManager.default
    private static let docs = URL.documentsDirectory
    private static let privateDir = docs.appendingPathComponent(".orbital-pe", isDirectory: true)
    private static let modsDir = docs.appendingPathComponent("horizon-mods", isDirectory: true)
    private static let runtime = privateDir.appendingPathComponent("orbital.hmod")
    private static let content = modsDir.appendingPathComponent("orbital.hmod")
    private static let ready = privateDir.appendingPathComponent("ready-0.5.20")
    private static let prefs = docs.appendingPathComponent("horizon-mods.txt")
    private static var bundled: URL? { Bundle.main.resourceURL?.appendingPathComponent("OrbitalPreview", isDirectory: true) }
    static var available: Bool {
        guard let bundled else { return false }
        return fm.fileExists(atPath: bundled.appendingPathComponent("package.json").path)
    }
    static var hasReceipt: Bool { available && fm.fileExists(atPath: ready.path) }

    private static let contentReleaseURLs = Set([
        "https://github.com/MEDA898/voxel-ios-rust/releases/download/orbital-pe-content-0.5.20.1/orbital-pe-content-0.5.20.1.hmod",
        "https://github.com/MEDA898/XorizonePE-ios-rust/releases/download/orbital-pe-content-0.5.20.1/orbital-pe-content-0.5.20.1.hmod"
    ])

    static func allowsContentRedirect(to url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              url.fragment == nil else { return false }
        if url.host == "github.com" { return contentReleaseURLs.contains(url.absoluteString) }
        return ["release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host ?? "")
    }

    private static func configuration() throws -> (URL, Package) {
        guard let directory = bundled else { throw Failure.unavailable }
        let p = try JSONDecoder().decode(Package.self, from: Data(contentsOf: directory.appendingPathComponent("package.json")))
        let valid: (String) -> Bool = { $0.count == 64 && $0.unicodeScalars.allSatisfy { "0123456789abcdef".unicodeScalars.contains($0) } }
        guard p.version == "0.5.20", valid(p.runtime_sha256), valid(p.content_sha256) else { throw Failure.invalid }
        if let url = p.content_url {
            guard contentReleaseURLs.contains(url.absoluteString),
                  let count = p.content_bytes, (1...110_000_000).contains(count) else { throw Failure.invalid }
        } else if p.content_bytes != nil { throw Failure.invalid }
        return (directory, p)
    }
    private final class ContentDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        let limit: Int
        private var redirects = 0 // This request's URLSession delegate queue is serial.
        init(limit: Int) { self.limit = limit }
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            guard redirects < 5, let url = request.url,
                  OrbitalPreview.allowsContentRedirect(to: url) else {
                completionHandler(nil)
                return
            }
            redirects += 1
            completionHandler(request)
        }
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            if totalBytesWritten > Int64(limit) || totalBytesExpectedToWrite > Int64(limit) {
                downloadTask.cancel()
            }
        }
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {}
    }
    private static func downloadContent(_ url: URL, count: Int) async throws -> URL {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        let session = URLSession(configuration: config, delegate: ContentDownload(limit: count), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let downloaded: (URL, URLResponse)
        do {
            downloaded = try await session.download(from: url)
        } catch { throw Failure.download }
        let (file, reply) = downloaded
        guard let http = reply as? HTTPURLResponse, http.statusCode == 200, let finalURL = reply.url,
              allowsContentRedirect(to: finalURL) else {
            try? fm.removeItem(at: file)
            throw Failure.download
        }
        defer { try? fm.removeItem(at: file) }
        guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == count else { throw Failure.invalid }
        let staged = fm.temporaryDirectory.appendingPathComponent("orbital-content-\(UUID().uuidString).hmod")
        try fm.moveItem(at: file, to: staged)
        return staged
    }
    private static func matches(_ file: URL, hash: String) throws -> Bool {
        let v = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true, let size = v.fileSize,
              size > 0, size <= 225 * 1024 * 1024 else { return false }
        let f = try FileHandle(forReadingFrom: file)
        defer { try? f.close() }
        var digest = SHA256()
        while let block = try f.read(upToCount: 128 * 1024), !block.isEmpty { digest.update(data: block) }
        return digest.finalize().map { String(format: "%02x", $0) }.joined() == hash
    }
    private static func verified(_ p: Package) throws -> Bool {
        guard hasReceipt, fm.fileExists(atPath: runtime.path), fm.fileExists(atPath: content.path) else { return false }
        for dir in [privateDir, modsDir] {
            let v = try dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard v.isDirectory == true, v.isSymbolicLink != true else { return false }
        }
        let marker = try ready.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard marker.isRegularFile == true, marker.isSymbolicLink != true, marker.fileSize == 7,
              try Data(contentsOf: ready) == Data("0.5.20\n".utf8) else { return false }
        return try matches(runtime, hash: p.runtime_sha256) && matches(content, hash: p.content_sha256)
    }
    private static func currentText() throws -> String {
        if !fm.fileExists(atPath: prefs.path) { return "" }
        let v = try prefs.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true, (v.fileSize ?? Int.max) < 1024 * 1024 else { throw Failure.invalid }
        return try String(contentsOf: prefs, encoding: .utf8)
    }
    private static func own(_ line: String) -> Bool {
        line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first?.trimmingCharacters(in: .whitespacesAndNewlines) == "mod.orbital"
    }
    private static func writeEnabled(_ enabled: Bool) throws {
        let raw = try currentText()
        var lines = raw.components(separatedBy: "\n").filter { !own($0) }
        if enabled {
            let i = lines.last == "" ? lines.count - 1 : lines.count
            lines.insert("mod.orbital:true", at: i)
        }
        let next = lines.joined(separator: "\n")
        if raw != next { try Data(next.utf8).write(to: prefs, options: .atomic) }
    }
    static func state() throws -> State {
        let (_, p) = try configuration()
        guard try verified(p) else { return .missing }
        let enabled = try currentText().components(separatedBy: "\n").contains {
            guard own($0), let v = $0.split(separator: ":", maxSplits: 1).last else { return false }
            return v.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
        }
        return enabled ? .enabled : .installed
    }
    static func apply(_ action: Action) async throws -> State {
        let (bundle, p) = try configuration()
        switch action {
        case .enable:
            guard try verified(p) else { throw Failure.notInstalled }
            try writeEnabled(true)
            return .enabled
        case .disable:
            guard try verified(p) else { throw Failure.notInstalled }
            try writeEnabled(false)
            return .installed
        case .remove:
            guard try verified(p) else { throw Failure.notInstalled }
            try writeEnabled(false)
            try fm.removeItem(at: ready)
            try fm.removeItem(at: runtime)
            try fm.removeItem(at: content)
            return .missing
        case .install:
            if try verified(p) { return try state() }
            // Fresh user-initiated installation enables the mod for next world entry.
            // Repairing a previous receipt must not override its enable/disable preference.
            let hadReceipt = hasReceipt
            var downloaded: URL?
            defer { if let downloaded { try? fm.removeItem(at: downloaded) } }
            // Existing verified content can be reused even if the package's host is offline.
            let packagedContent = bundle.appendingPathComponent("content/orbital.hmod")
            let contentSource: URL
            if fm.fileExists(atPath: content.path) {
                guard try matches(content, hash: p.content_sha256) else { throw Failure.occupied }
                contentSource = content
            } else if let url = p.content_url, let count = p.content_bytes {
                let file = try await downloadContent(url, count: count)
                downloaded = file
                contentSource = file
            } else {
                contentSource = packagedContent
            }
            let packages = [(bundle.appendingPathComponent("runtime/orbital.hmod"), runtime, p.runtime_sha256),
                            (contentSource, content, p.content_sha256)]
            for dir in [privateDir, modsDir] {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let v = try dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard v.isDirectory == true, v.isSymbolicLink != true else { throw Failure.invalid }
            }
            for (source, target, hash) in packages {
                guard try matches(source, hash: hash) else { throw Failure.invalid }
                if fm.fileExists(atPath: target.path) {
                    guard try matches(target, hash: hash) else { throw Failure.occupied }
                }
            }
            var staged: [(URL, URL)] = []
            var moved: [URL] = []
            var madeReceipt = false
            defer { for (file, _) in staged { try? fm.removeItem(at: file) } }
            do {
                for (source, target, hash) in packages where !fm.fileExists(atPath: target.path) {
                    let temp = target.deletingLastPathComponent().appendingPathComponent(".orbital-\(UUID().uuidString).tmp")
                    staged.append((temp, target))
                    try fm.copyItem(at: source, to: temp)
                    guard try matches(temp, hash: hash) else { throw Failure.invalid }
                }
                for (file, target) in staged { try fm.moveItem(at: file, to: target); moved.append(target) }
                if !hadReceipt {
                    try Data("0.5.20\n".utf8).write(to: ready, options: .atomic)
                    madeReceipt = true
                    try writeEnabled(true)
                }
            } catch {
                if madeReceipt { try? fm.removeItem(at: ready) }
                for target in moved { try? fm.removeItem(at: target) }
                throw error
            }
            if hadReceipt { return try state() }
            return .enabled
        }
    }
}

struct OrbitalPreviewCard: View {
    var didChange: (OrbitalPreview.State) -> Void
    @State private var state: OrbitalPreview.State = .missing
    @State private var busy = true
    @State private var issue: String?
    @State private var confirmRemoval = false
    var body: some View {
        Card {
            Label("Orbital Laser · 0.5.20", systemImage: "target").font(.headline)
            Text("Альфа для одиночной игры. Используй отдельный тестовый мир.")
                .font(.caption).foregroundStyle(PanelLook.dim)
            if let issue { Text(issue).font(.caption).foregroundStyle(.orange) }
            if busy { ProgressView() }
            else {
                HStack {
                    switch state {
                    case .missing:
                        Text("Пакет не найден. Установи мод заново из «Популярного».")
                            .font(.caption).foregroundStyle(PanelLook.dim)
                    case .installed:
                        Button("Включить") { update(.enable) }.accessibilityIdentifier("orbital-enable")
                        Button("Удалить", role: .destructive) { confirmRemoval = true }
                    case .enabled:
                        Label("Включён", systemImage: "checkmark.circle")
                        Button("Выключить") { update(.disable) }.accessibilityIdentifier("orbital-disable")
                        Button("Удалить", role: .destructive) { confirmRemoval = true }
                    }
                }.buttonStyle(.bordered)
                if case .enabled = state {
                    Text("Чтобы применить, заново запусти игру из лаунчера.")
                        .font(.caption).foregroundStyle(PanelLook.dim)
                }
            }
        }
        .task { await refresh(nil) }
        .confirmationDialog("Удалить Orbital Laser?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { update(.remove) }
        }
    }
    @MainActor private func update(_ action: OrbitalPreview.Action) {
        busy = true
        Task { await refresh(action) }
    }
    @MainActor private func refresh(_ action: OrbitalPreview.Action?) async {
        busy = true; defer { busy = false }
        do {
            state = try await Task.detached(priority: .userInitiated) {
                if let action { return try await OrbitalPreview.apply(action) }
                return try OrbitalPreview.state()
            }.value
            issue = nil
            if action != nil { didChange(state) }
        } catch { issue = error.localizedDescription }
    }
}
