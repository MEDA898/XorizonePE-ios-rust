import Foundation

/// Sizes are already inset by the host for safe areas and the keyboard.
/// Store fractions of *available travel*, so a rotation cannot strand the grabber.
struct LauncherChatLayout {
    let size: CGSize
    let panel: CGSize
    private let margin: CGFloat

    init(size: CGSize, top: CGFloat, bottom: CGFloat, full: Bool, width requestedWidth: CGFloat? = nil) {
        self.size = size
        margin = full ? 0 : min(6, max(0, min(size.width, size.height) / 8))
        let width = max(0, size.width - 2 * margin)
        let height = max(0, size.height - 2 * margin)
        let free = max(0, min(size.height - margin, bottom) - max(margin, top))
        let initialWidth = min(458, max(286, size.width * 0.90))
        let compactWidth = max(min(266,width),requestedWidth ?? initialWidth)
        panel = full ? size : CGSize(width: min(compactWidth, width),
                                     height: min(height, min(340, max(182, free))))
    }

    private var travel: CGSize {
        CGSize(width: max(0, size.width - panel.width - 2 * margin),
               height: max(0, size.height - panel.height - 2 * margin))
    }

    func center(x: Double, y: Double, drag: CGSize = .zero) -> CGPoint {
        func point(_ fraction: Double, _ delta: CGFloat, _ length: CGFloat,
                   _ distance: CGFloat, _ fallback: CGFloat) -> CGFloat {
            let start = margin + length / 2
            let value = (0...1).contains(fraction) ? start + CGFloat(fraction) * distance : fallback
            return min(start + distance, max(start, value + delta))
        }
        return CGPoint(x: point(x, drag.width, panel.width, travel.width, size.width / 2),
                       y: point(y, drag.height, panel.height, travel.height, size.height / 2))
    }

    /// A right-corner drag keeps the left edge fixed and stores the new
    /// normalized center using the resized panel's travel, not the old travel.
    func resizedWidth(x: Double, delta: CGFloat) -> (width: CGFloat, x: Double) {
        let left = center(x:x,y:-1).x - panel.width / 2
        let minWidth = min(266,max(0,size.width-2*margin))
        let maxWidth = max(minWidth,size.width-margin-left)
        let width = min(maxWidth,max(minWidth,panel.width+delta))
        let travel = max(0,size.width-width-2*margin)
        let fraction = travel > 0 ? min(1,max(0,Double((left-margin)/travel))) : x
        return (width,fraction)
    }

    func saved(x: Double, y: Double, drag: CGSize) -> (Double, Double) {
        let c = center(x: x, y: y, drag: drag)
        func fraction(_ value: CGFloat, _ length: CGFloat, _ available: CGFloat, _ old: Double) -> Double {
            guard available > 0 else { return old }
            return min(1, max(0, Double((value - length / 2 - margin) / available)))
        }
        return (fraction(c.x, panel.width, travel.width, x), fraction(c.y, panel.height, travel.height, y))
    }
}
