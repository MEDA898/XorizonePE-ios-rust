import Foundation

enum LauncherLook: String, CaseIterable {
    case panorama, classic
    static let key = "launcher.look"
    var title: String { self == .panorama ? "Панорама" : "Классический" }
}

enum Scenery: String, CaseIterable {
    case orchard, twilight, blossom, valley, personal
    static let key = "launcher.scenery"
    static let defaultScene: Scenery = .twilight
    var title: String {
        switch self {
        case .orchard: "Цветущая долина"
        case .twilight: "Сумерки"
        case .blossom: "Рассвет"
        case .valley: "Долина"
        case .personal: "Мой фон"
        }
    }
}

struct LocalWallpaper {
    let directory: URL
    var file: URL { directory.appendingPathComponent("background.jpg") }

    static let maxBytes = 64 * 1024 * 1024
    static let maxSide = 2048
    static func accepts(bytes: Int, width: Int, height: Int) -> Bool {
        (1...maxBytes).contains(bytes) && (1...32768).contains(width)
            && (1...32768).contains(height) && width <= 100_000_000 / height
    }

    // Only the confirmed, resampled JPEG is kept. No source bookmark or original metadata.
    func commit(_ jpeg: Data) throws {
        guard !jpeg.isEmpty, jpeg.count <= Self.maxBytes else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        var folder = directory
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        #endif
        try jpeg.write(to: file, options: .atomic)
    }
}
