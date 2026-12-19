import Foundation

// Standalone, no UIKit or simulator. Run with
// swiftc ios/{LauncherLook,LauncherLayout}.swift tests/ios/LauncherLayoutTest.swift -o /tmp/look && /tmp/look
@main struct LauncherLayoutTest {
    static func main() {
        let domain = "horizon-launcher-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName:domain)!
        defer { defaults.removePersistentDomain(forName:domain) }
        precondition(LauncherLook.saved(in:defaults) == .panorama)
        defaults.set("unknown",forKey:LauncherLook.key)
        precondition(LauncherLook.saved(in:defaults) == .panorama)
        for game in [true,false] {
            defaults.set(game,forKey:"landscapeGame")
            for scene in Scenery.allCases {
                defaults.set(scene.rawValue,forKey:Scenery.key)
                for choice in [LauncherLook.classic,.panorama,.classic,.panorama] {
                    defaults.set(choice.rawValue,forKey:LauncherLook.key)
                    let again = UserDefaults(suiteName:domain)!
                    precondition(LauncherLook.saved(in:again).prefersLandscape == (choice == .panorama))
                    precondition(again.object(forKey:"landscapeGame") as? Bool == game)
                    precondition(again.string(forKey:Scenery.key) == scene.rawValue)
                }
            }
        }
        for raw in ["blossom","valley","personal"] { precondition(Scenery(rawValue:raw) != nil) }

        // Simulated safe content sizes, in points. This checks layout arithmetic,
        // not the system's actual reported insets or Dynamic Type metrics.
        for (w,h,side,home) in [(568,320,0,0),(667,375,0,0),(736,414,0,0),
                                (812,375,50,21),(844,390,47,21),(852,393,59,21),
                                (932,430,59,21),(956,440,62,21)] {
            let size = CGSize(width:w - 2*side,height:h - home)
            let layout = LauncherLayout(size:size,accessible:false)
            precondition(layout.split)
            precondition(layout.dockWidth + layout.playWidth + 2*layout.inset + 16 <= size.width + 0.01)
            precondition(layout.buttonHeight >= 44 && layout.playWidth >= 150)
            precondition((layout.dockWidth - 22) / 3 >= 96)
            precondition(size.width - layout.railWidth - 2*layout.inset - 16 >= 320)
            precondition(!LauncherLayout(size:size,accessible:true).split)
            precondition(!LauncherLayout(size:CGSize(width:h,height:w),accessible:false).split)
        }
        print("PASS independent theme, game orientation and scenery, 8 safe sizes, compact fallbacks")
    }
}
