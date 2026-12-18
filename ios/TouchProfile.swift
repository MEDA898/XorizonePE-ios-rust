import Foundation

enum TouchProfile: String, CaseIterable {
    case horizon = "Horizon"
    case blocks = "Blocks"
    case bedrock = "Bedrock"

    func keysFile(in folder: URL) -> URL {
        folder.appendingPathComponent("pe-keys-\(rawValue).txt")
    }

    func file(in folder: URL) -> URL {
        switch self {
        case .horizon: folder.appendingPathComponent("touch-controls.txt")
        case .blocks: folder.appendingPathComponent("touch-blocks.txt")
        case .bedrock: folder.appendingPathComponent("touch-bedrock.txt")
        }
    }

    // Coordinates are fractions of the engine's safe area. Keep the hotbar
    // and inventory anchored by the engine, even when GUI scale changes.
    var initial: String {
        if self == .bedrock {
            return """
            jump=0.945,0.32,1.16,0.78,0
            sneak=0.945,0.555,1.16,0.78,0
            use=0.945,0.79,1.16,0.78,0
            attack=0.835,0.69,1.16,0.78,0
            orbital_wheel=0.72,0.31,1.55,0.78,0
            drop=0.72,0.43,1,0.8,1
            debug=0.20,0.07,1,0.8,1
            chat=0.50,0.07,0.84,0.68,0
            pause=0.565,0.07,0.84,0.68,0
            perspective=0.435,0.07,0.84,0.68,0
            edit=0.93,0.075,0.9,0.6,0
            inventory=-,-,1,0.78,0
            stick=0.15,0.61,1.25,0.7,0

            """
        }
        return self == .horizon ? "" : """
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

    static func validSpeed(_ value: Double) -> Bool {
        value.isFinite && value > 0 && value / 100 > 0 && Float(value / 100).isFinite
    }

    func prepare(in folder: URL, sensitivity: Double) throws {
        if self != .horizon && !FileManager.default.fileExists(atPath: file(in: folder).path) {
            try initial.write(to: file(in: folder), atomically: true, encoding: .utf8)
        }
        let speed = Self.validSpeed(sensitivity) ? sensitivity : 100
        try "\(rawValue) \(speed)".write(to: folder.appendingPathComponent("pe-touch.txt"),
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

    func replacing(_ name: String, in old: String) -> String {
        var lines = old.split(whereSeparator: \.isNewline).filter { Self.fields($0, name) == nil }.map(String.init)
        let centre = custom ? "\(x),\(y)" : "-,-"
        let hide = hidden && name != "edit" && name != "hotbar"
        lines.append("\(name)=\(centre),\(size),\(opacity),\(hide ? 1 : 0)")
        return lines.joined(separator: "\n") + "\n"
    }

    func save(_ name: String, profile: TouchProfile, in folder: URL) throws {
        let file = profile.file(in: folder)
        let old = try profile.read(in: folder)
        let backup = file.appendingPathExtension("bak")
        let fm = FileManager.default
        if fm.fileExists(atPath: file.path) && !fm.fileExists(atPath: backup.path) {
            try fm.copyItem(at: file, to: backup)
        }
        try replacing(name, in: old).write(to: file, atomically: true, encoding: .utf8)
    }
}

struct HUDKey: Identifiable {
    static let rows: [[String]] = [
        Array("1234567890").map(String.init), Array("QWERTYUIOP").map(String.init),
        Array("ASDFGHJKL").map(String.init), Array("ZXCVBNM").map(String.init),
        ["←","↑","↓","→","Ctrl"], (1...6).map { "F\($0)" }, (7...12).map { "F\($0)" }
    ]
    static let aliases = ["Ctrl":"left.control","←":"left","↑":"up","↓":"down","→":"right"]
    var id = UUID().uuidString
    var key = "R"
    var label = ""
    var placement = TouchPlacement("new", in: "new=0.5,0.5,1,0.78,0")
    var display: String { label.isEmpty ? key : label }

    init() {}
    init?(_ line: Substring) {
        let p = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 8, UUID(uuidString: p[0]) != nil else { return nil }
        id = p[0]
        key = Self.aliases.first(where: { $0.value == p[1] })?.key ?? p[1].uppercased()
        guard Self.rows.joined().contains(key) else { return nil }
        label = p[2]
        placement = TouchPlacement("new", in: "new=" + p[3...].joined(separator: ","))
    }

    var line: String {
        let token = Self.aliases[key] ?? key.lowercased()
        let title = String(label.filter { !$0.isNewline && !$0.isWhitespace }.prefix(5))
        let p = placement
        return "\(id)\t\(token)\t\(title)\t\(p.x)\t\(p.y)\t\(p.size)\t\(p.opacity)\t\(p.hidden ? 1 : 0)"
    }
}

struct HUDDraft {
    var text: String
    var keys: [HUDKey]
    var layoutChanged = false
    var keysChanged = false

    init(_ profile: TouchProfile, in folder: URL) throws {
        text = try profile.read(in: folder)
        let file = profile.keysFile(in: folder)
        let exists = FileManager.default.fileExists(atPath: file.path)
        let data = exists ? try String(contentsOf: file, encoding: .utf8) : ""
        keys = data.split(whereSeparator: \.isNewline).compactMap(HUDKey.init)
        // Empty file = intentionally deleted. Seed only a brand-new preset.
        if !exists && profile == .bedrock {
            var sprint = HUDKey()
            sprint.key = "Ctrl"
            sprint.label = "»"
            sprint.placement = TouchPlacement("run", in:"run=0.835,0.435,1.16,0.78,0")
            keys = [sprint]
        }
    }

    subscript(_ id: String) -> TouchPlacement {
        get { keys.first(where: { $0.id == id })?.placement ?? TouchPlacement(id, in: text) }
        set {
            if let i = keys.firstIndex(where: { $0.id == id }) {
                keys[i].placement = newValue
                keysChanged = true
            } else {
                text = newValue.replacing(id, in: text)
                layoutChanged = true
            }
        }
    }

    mutating func put(_ key: HUDKey) {
        if let i = keys.firstIndex(where: { $0.id == key.id }) { keys[i] = key }
        else { keys.append(key) }
        keysChanged = true
    }

    static func apply(_ drafts: [TouchProfile: HUDDraft], selected: TouchProfile,
                      speed: Double, in folder: URL) throws {
        var writes: [(URL, String)] = []
        for (profile, draft) in drafts {
            if draft.layoutChanged { writes.append((profile.file(in: folder), draft.text)) }
            if draft.keysChanged || (profile == .bedrock && selected == profile &&
                !FileManager.default.fileExists(atPath: profile.keysFile(in: folder).path)) {
                writes.append((profile.keysFile(in: folder), draft.keys.map(\.line).joined(separator: "\n")))
            }
        }
        let fm = FileManager.default
        var previous: [(URL, Data?)] = []
        do {
            for (file, text) in writes {
                let data = fm.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
                previous.append((file, data))
                let backup = file.appendingPathExtension("bak")
                if let data, !fm.fileExists(atPath: backup.path) { try data.write(to: backup, options: .atomic) }
                try text.write(to: file, atomically: true, encoding: .utf8)
            }
            try selected.prepare(in: folder, sensitivity: speed)
        } catch {
            for (file, data) in previous.reversed() {
                if let data { try? data.write(to: file, options: .atomic) }
                else { try? fm.removeItem(at: file) }
            }
            throw error
        }
    }
}
