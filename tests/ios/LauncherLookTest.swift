import Foundation
#if canImport(ImageIO)
import ImageIO
#endif

@main
struct LauncherLookTest {
    static func main() throws {
        let id = UUID().uuidString
        let defaults = UserDefaults(suiteName:id)!
        defer { defaults.removePersistentDomain(forName:id) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        defer { try? FileManager.default.removeItem(at:folder) }
        let disk = LocalWallpaper(directory:folder)
        defaults.set("TestNick",forKey:"nick")
        defaults.set(false,forKey:"landscapeGame")
        defaults.set(1200.5,forKey:"peSwipeSpeed")
        defaults.set("Blocks",forKey:"peTouchProfile")
        for look in [LauncherLook.classic,.panorama,.classic,.panorama] {
            defaults.set(look.rawValue,forKey:LauncherLook.key)
            let second = UserDefaults(suiteName:id)!
            precondition(second.string(forKey:LauncherLook.key) == look.rawValue)
            precondition(second.string(forKey:"nick") == "TestNick")
            precondition(second.object(forKey:"landscapeGame") as? Bool == false)
            precondition(second.double(forKey:"peSwipeSpeed") == 1200.5)
            precondition(second.string(forKey:"peTouchProfile") == "Blocks")
        }
        precondition(LocalWallpaper.accepts(bytes:1_000_000,width:8000,height:6000))
        precondition(!LocalWallpaper.accepts(bytes:0,width:1,height:1))
        precondition(!LocalWallpaper.accepts(bytes:1,width:1,height:0))
        precondition(!LocalWallpaper.accepts(bytes:Int.max,width:1,height:1))
        precondition(!LocalWallpaper.accepts(bytes:1,width:Int.max,height:Int.max))
        precondition(!LocalWallpaper.accepts(bytes:1,width:15000,height:10000))
        let sample = Data("first storage fixture".utf8)
        try disk.commit(sample)
        defaults.set(Scenery.personal.rawValue,forKey:Scenery.key)
        do {
            try disk.commit(Data())
            preconditionFailure("Accepted empty data")
        } catch {}
        let previous = try Data(contentsOf:LocalWallpaper(directory:folder).file)
        precondition(previous == sample)
        #if canImport(ImageIO)
        let src = URL(fileURLWithPath:"Artwork/Blossom.png")
        let preview = try WallpaperDecoder.prepare(src)
        let beforeConfirmation = try Data(contentsOf:disk.file)
        precondition(beforeConfirmation == previous)
        let fake = folder.appendingPathComponent("corrupt.jpg")
        try Data(preview.prefix(32)).write(to:fake)
        precondition((try? WallpaperDecoder.prepare(fake)) == nil)
        try disk.commit(preview)
        let image = CGImageSourceCreateWithURL(disk.file as CFURL,nil)!
        let decoded = CGImageSourceCreateImageAtIndex(image,0,nil)!
        precondition(max(decoded.width,decoded.height) <= LocalWallpaper.maxSide)
        #else
        print("SKIP ImageIO decode/preview (requires Apple SDK)")
        #endif
        defaults.set(Scenery.blossom.rawValue,forKey:Scenery.key)
        precondition(FileManager.default.fileExists(atPath:disk.file.path))
        print("PASS appearance keys, independent preferences, file limits and atomic storage")
    }
}
