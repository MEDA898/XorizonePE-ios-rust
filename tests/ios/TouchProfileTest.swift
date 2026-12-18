import Foundation

@main
struct TouchProfileTest {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let old = "jump=0.1,0.2,0.8,0.9,1\norbital_wheel=0.4,0.2,1,1,0\n"
        try old.write(to: TouchProfile.horizon.file(in: folder), atomically: true, encoding: .utf8)
        try TouchProfile.blocks.prepare(in: folder, sensitivity: 150)
        var button = TouchPlacement("drop", in: try TouchProfile.blocks.read(in: folder))
        precondition(button.hidden)
        button.hidden = false
        button.custom = true
        button.x = 0.72
        button.y = 0.5
        button.size = 0.9
        try button.save("drop", profile: .blocks, in: folder)
        try TouchProfile.horizon.prepare(in: folder, sensitivity: 100)
        try TouchProfile.blocks.prepare(in: folder, sensitivity: 150)
        let original = try TouchProfile.blocks.read(in: folder)
        var draft = try HUDDraft(.bedrock, in: folder)
        var key = HUDKey()
        key.label = "Лазер"
        draft.put(key)
        var arrow = HUDKey()
        arrow.key = "↑"
        draft.put(arrow)
        var f = HUDKey()
        f.key = "F12"
        draft.put(f)
        draft[f.id].hidden = true
        let cancelled = try HUDDraft(.bedrock, in: folder)
        precondition(cancelled.keys.map(\.key) == ["Ctrl"])
        try HUDDraft.apply([.bedrock:draft], selected:.bedrock, speed:1250.5, in:folder)
        let loaded = try HUDDraft(.bedrock, in:folder)
        precondition(loaded.keys.map(\.key) == ["Ctrl","R","↑","F12"])
        precondition(loaded.keys[1].display == "Лазер" && loaded.keys[3].placement.hidden)
        var deleted = loaded
        deleted.keys.removeAll()
        deleted.keysChanged = true
        try HUDDraft.apply([.bedrock:deleted], selected:.bedrock, speed:1250.5, in:folder)
        let empty = try HUDDraft(.bedrock, in:folder)
        precondition(empty.keys.isEmpty)
        try HUDDraft.apply([.bedrock:draft], selected:.bedrock, speed:1250.5, in:folder)
        let preferences = try String(contentsOf:folder.appendingPathComponent("pe-touch.txt"), encoding:.utf8)
        precondition(preferences == "Bedrock 1250.5")
        let separate = try HUDDraft(.blocks, in:folder)
        precondition(separate.keys.isEmpty && separate.text == original)
        precondition(TouchProfile.validSpeed(0.25) && TouchProfile.validSpeed(100000))
        precondition(!TouchProfile.validSpeed(-1) && !TouchProfile.validSpeed(.infinity))
        precondition(!TouchProfile.validSpeed(.nan) && !TouchProfile.validSpeed(0))
        try TouchProfile.blocks.prepare(in: folder, sensitivity:150)
        let classic = try TouchProfile.horizon.read(in: folder)
        precondition(classic == old)
        let restored = TouchPlacement("drop", in: try TouchProfile.blocks.read(in: folder))
        precondition(!restored.hidden && restored.x == 0.72 && restored.size == 0.9)
        try TouchPlacement("jump", in: classic).save("jump", profile: .horizon, in: folder)
        let edited = try TouchProfile.horizon.read(in: folder)
        precondition(edited.contains("orbital_wheel=0.4,0.2,1,1,0"))
    }
}
