import Foundation
import SwiftUI

struct ReleaseAnnouncement: Identifiable, Sendable {
    let version: String
    let changes: [String]
    let postURL: URL
    var id: String { version }

    private static let maxBytes = 8192
    private static let endpoint = URL(string: "https://raw.githubusercontent.com/MEDA898/XorizonePE-ios-rust/main/.well-known/horizon-pe-release.json")!
    private static let telegramPrefix = "https://t.me/HorizonePE/"

    private struct Manifest: Decodable {
        let schema: Int
        let version: String
        let changes: [String]
        let postURL: String
    }

    private static func versionParts(_ value: String) -> [UInt16]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var result: [UInt16] = []
        for part in parts {
            guard !part.isEmpty, part.utf8.count <= 5, part.utf8.allSatisfy({ (48...57).contains($0) }),
                  part.count == 1 || part.first != "0", let number = UInt16(part) else { return nil }
            result.append(number)
        }
        return result
    }

    private static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard let next = versionParts(candidate), let current = versionParts(installed) else { return false }
        return current.lexicographicallyPrecedes(next)
    }

    func isNewer(than version: String) -> Bool {
        version.isEmpty || Self.isNewer(self.version, than: version)
    }

    static func decode(_ data: Data, currentVersion: String? = nil) -> ReleaseAnnouncement? {
        guard (1...maxBytes).contains(data.count),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data), manifest.schema == 1,
              (currentVersion.map { isNewer(manifest.version, than: $0) } ?? (versionParts(manifest.version) != nil)),
              (1...5).contains(manifest.changes.count),
              manifest.postURL.hasPrefix(telegramPrefix), let url = URL(string: manifest.postURL) else { return nil }
        let postID = manifest.postURL.dropFirst(telegramPrefix.count)
        guard (1...18).contains(postID.utf8.count), postID.first != "0",
              postID.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        let changes = manifest.changes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard changes.allSatisfy({ (1...160).contains($0.count) && $0.rangeOfCharacter(from: .controlCharacters) == nil }) else { return nil }
        return ReleaseAnnouncement(version: manifest.version, changes: changes, postURL: url)
    }

    enum Check: Sendable { case available(ReleaseAnnouncement, String), absent, unavailable }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func fetch(currentVersion: String) async -> Check {
        guard versionParts(currentVersion) != nil else { return .unavailable }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, result) = try await session.bytes(from: endpoint)
            guard let http = result as? HTTPURLResponse, http.url == endpoint else { return .unavailable }
            if http.statusCode == 404 || http.statusCode == 410 { return .absent }
            guard http.statusCode == 200, http.expectedContentLength <= Int64(maxBytes) else { return .unavailable }
            var data = Data()
            for try await byte in bytes {
                guard data.count < maxBytes else { return .unavailable }
                data.append(byte)
            }
            guard let release = decode(data), let json = String(data: data, encoding: .utf8) else { return .unavailable }
            guard release.isNewer(than: currentVersion) else { return .absent }
            return .available(release, json)
        } catch { return .unavailable }
    }
}

struct ReleaseAnnouncementSheet: View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    let release: ReleaseAnnouncement
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @Environment(\.dynamicTypeSize) private var type

    @ViewBuilder private var headline: some View {
        Label("Доступно обновление", systemImage: "arrow.down.circle.fill")
            .font(.title2.bold()).accessibilityAddTraits(.isHeader)
        Text(release.version).font(.headline).foregroundStyle(look == .panorama ? Lagoon.ice : green)
    }

    @ViewBuilder private var changes: some View {
        ForEach(release.changes.indices, id: \.self) { index in
            Label(release.changes[index], systemImage: "checkmark")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var actions: some View {
        Button {
            openURL(release.postURL)
            dismiss()
        } label: {
            Label("Открыть пост", systemImage: "paperplane.fill").frame(maxWidth: .infinity, minHeight: 34)
        }
        .launcherAction(look,primary:true)
        Button("Позже") { dismiss() }
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    var body: some View {
        ScrollView {
            if look == .panorama {
                VStack(alignment:.leading,spacing:14) {
                    headline
                    Divider()
                    changes
                    let row = type >= .xxLarge ? AnyLayout(VStackLayout(spacing:8))
                                               : AnyLayout(HStackLayout(spacing:8))
                    row { actions }
                }
                .padding(20).frame(maxWidth:590,alignment:.leading).background(Frost(radius:26))
                .padding(14).frame(maxWidth:.infinity)
            } else {
                VStack(alignment:.leading,spacing:16) {
                    headline
                    changes
                    actions
                }.padding(24)
            }
        }
        .foregroundStyle(.white)
        .tint(look == .panorama ? Lagoon.ice : green)
        .presentationDetents([.medium, .large])
        .presentationBackground {
            if look == .panorama { ScenicPanel() } else { panel }
        }
        .preferredColorScheme(.dark)
    }
}
