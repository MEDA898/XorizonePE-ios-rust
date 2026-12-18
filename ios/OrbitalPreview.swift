import SwiftUI
import CryptoKit
import Foundation

enum OrbitalPreview {
    enum Failure: LocalizedError {
        case unavailable, invalid, occupied, notInstalled
        var errorDescription: String? {
            switch self {
            case .unavailable: return "Пакет Orbital Laser не включён в эту сборку."
            case .invalid: return "Не удалось подтвердить целостность Orbital Laser."
            case .occupied: return "Уже существует другой orbital.hmod. Он не был изменён."
            case .notInstalled: return "Сначала установи Orbital Laser."
            }
        }
    }
    struct Package: Decodable {
        let version: String
        let runtime_sha256: String
        let content_sha256: String
    }
    enum State: Sendable { case missing, installed, enabled }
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

    private static func configuration() throws -> (URL, Package) {
        guard let directory = bundled else { throw Failure.unavailable }
        let p = try JSONDecoder().decode(Package.self, from: Data(contentsOf: directory.appendingPathComponent("package.json")))
        let valid: (String) -> Bool = { $0.count == 64 && $0.unicodeScalars.allSatisfy { "0123456789abcdef".unicodeScalars.contains($0) } }
        guard p.version == "0.5.20", valid(p.runtime_sha256), valid(p.content_sha256) else { throw Failure.invalid }
        return (directory, p)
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
    static func apply(_ action: Action) throws -> State {
        let (bundle, p) = try configuration()
        let packages = [(bundle.appendingPathComponent("runtime/orbital.hmod"), runtime, p.runtime_sha256),
                        (bundle.appendingPathComponent("content/orbital.hmod"), content, p.content_sha256)]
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
            defer { for (file, _) in staged { try? fm.removeItem(at: file) } }
            do {
                for (source, target, hash) in packages where !fm.fileExists(atPath: target.path) {
                    let temp = target.deletingLastPathComponent().appendingPathComponent(".orbital-\(UUID().uuidString).tmp")
                    staged.append((temp, target))
                    try fm.copyItem(at: source, to: temp)
                    guard try matches(temp, hash: hash) else { throw Failure.invalid }
                }
                for (file, target) in staged { try fm.moveItem(at: file, to: target); moved.append(target) }
                try writeEnabled(false)
                try Data("0.5.20\n".utf8).write(to: ready, options: .atomic)
            } catch {
                for target in moved { try? fm.removeItem(at: target) }
                throw error
            }
            return .installed
        }
    }
}

struct OrbitalPreviewCard: View {
    var didChange: () -> Void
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
                        Button("Установить") { update(.install) }.accessibilityIdentifier("orbital-install")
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
                if let action { return try OrbitalPreview.apply(action) }
                return try OrbitalPreview.state()
            }.value
            issue = nil
            if action != nil { didChange() }
        } catch { issue = error.localizedDescription }
    }
}
