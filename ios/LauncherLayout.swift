import Foundation

extension LauncherLook {
    static func saved(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .panorama
    }
    var prefersLandscape: Bool { self == .panorama }
}

// All measurements here are content points AFTER the system safe insets.
// A refused geometry request, a narrow window or accessibility text should
// still leave Play and every destination reachable.
struct LauncherLayout {
    let size: CGSize
    let accessible: Bool

    var inset: CGFloat { size.width >= 700 ? 20 : 12 }
    var compact: Bool { size.height < 355 }
    var split: Bool { size.width >= 560 && !accessible }
    var player: Bool { split && size.width >= 620 && size.height >= 300 }
    var playWidth: CGFloat { min(230, max(150, (size.width - 2 * inset) * 0.27)) }
    var dockWidth: CGFloat { min(392, size.width - 2 * inset - playWidth - 16) }
    var railWidth: CGFloat { min(235, max(176, size.width * 0.29)) }
    var buttonHeight: CGFloat { compact ? 56 : 62 }
}
