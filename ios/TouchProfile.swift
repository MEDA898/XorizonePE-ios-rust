import Foundation

enum TouchProfile: String, CaseIterable {
    case horizon = "Horizon"
    case blocks = "Blocks"

    func file(in folder: URL) -> URL {
        folder.appendingPathComponent(self == .blocks ? "touch-blocks.txt" : "touch-controls.txt")
    }

    // Coordinates are fractions of the engine's safe area. Keep the hotbar
    // and inventory anchored by the engine, even when GUI scale changes.
    var initial: String {
        self == .horizon ? "" : """
        jump=0.93,0.70,1.15,0.85,0
        sneak=0.82,0.70,1,0.80,0
        attack=0.93,0.50,1,0.85,0
        use=0.82,0.50,1,0.85,0
        drop=0.71,0.50,1,0.8,1
        debug=0.21,0.07,1,0.8,1
        chat=0.41,0.07,1,0.85,0
        pause=0.50,0.07,1,0.85,0
        perspective=0.59,0.07,1,0.85,0
        edit=0.93,0.08,1,0.7,0
        stick=0.14,0.72,1.05,0.75,0

        """
    }

    func read(in folder: URL) throws -> String {
        let path = file(in: folder)
        guard FileManager.default.fileExists(atPath: path.path) else { return initial }
        return try String(contentsOf: path, encoding: .utf8)
    }

    func prepare(in folder: URL, sensitivity: Double) throws {
        if self == .blocks && !FileManager.default.fileExists(atPath: file(in: folder).path) {
            try initial.write(to: file(in: folder), atomically: true, encoding: .utf8)
        }
        let speed = sensitivity.isFinite ? min(300, max(10, sensitivity)) : 100
        try "\(rawValue) \(Int(speed))".write(to: folder.appendingPathComponent("pe-touch.txt"),
                                               atomically: true, encoding: .utf8)
    }
}

struct TouchPlacement {
    var x = 0.5
    var y = 0.5
    var custom = false
    var size = 1.0
    var opacity = 1.0
    var hidden = false

    private static func fields(_ line: Substring, _ name: String) -> [String]? {
        let pair = line.split(separator: "=", maxSplits: 1)
        guard pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces) == name else { return nil }
        return pair[1].split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    init(_ name: String, in text: String) {
        for line in text.split(whereSeparator: \.isNewline) {
            guard let p = Self.fields(line, name), p.count == 5,
                  let s = Double(p[2]), s.isFinite, let o = Double(p[3]), o.isFinite else { continue }
            size = min(2.5, max(0.5, s))
            opacity = min(1, max(0.2, o))
            hidden = name != "edit" && name != "hotbar" && p[4] == "1"
            custom = false
            if let a = Double(p[0]), a.isFinite, let b = Double(p[1]), b.isFinite {
                x = min(1, max(0, a))
                y = min(1, max(0, b))
                custom = true
            }
        }
    }

    func save(_ name: String, profile: TouchProfile, in folder: URL) throws {
        let file = profile.file(in: folder)
        let old = try profile.read(in: folder)
        var lines = old.split(whereSeparator: \.isNewline).filter { Self.fields($0, name) == nil }.map(String.init)
        let centre = custom ? "\(x),\(y)" : "-,-"
        let hide = hidden && name != "edit" && name != "hotbar"
        lines.append("\(name)=\(centre),\(size),\(opacity),\(hide ? 1 : 0)")
        let backup = file.appendingPathExtension("bak")
        let fm = FileManager.default
        if fm.fileExists(atPath: file.path) && !fm.fileExists(atPath: backup.path) {
            try fm.copyItem(at: file, to: backup)
        }
        try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
}
