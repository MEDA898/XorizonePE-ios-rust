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
        let classic = try TouchProfile.horizon.read(in: folder)
        precondition(classic == old)
        let restored = TouchPlacement("drop", in: try TouchProfile.blocks.read(in: folder))
        precondition(!restored.hidden && restored.x == 0.72 && restored.size == 0.9)
        try TouchPlacement("jump", in: classic).save("jump", profile: .horizon, in: folder)
        let edited = try TouchProfile.horizon.read(in: folder)
        precondition(edited.contains("orbital_wheel=0.4,0.2,1,1,0"))
    }
}
