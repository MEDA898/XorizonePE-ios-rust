import Foundation

/// Sizes are already inset by the host for safe areas and the keyboard.
/// Store fractions of *available travel*, so a rotation cannot strand the grabber.
struct LauncherChatLayout {
    let size: CGSize
    let panel: CGSize
    private let margin: CGFloat
    private let side: CGFloat

    init(size: CGSize, top: CGFloat, bottom: CGFloat, full: Bool, width requestedWidth: CGFloat? = nil,
         height requestedHeight: CGFloat? = nil) {
        self.size = size
        margin = full ? 0 : min(6, max(0, min(size.width, size.height) / 8))
        // Leave room for the external grip even at the rightmost stop.
        side = full ? 0 : min(26, max(margin, (size.width - 266) / 2))
        let width = max(0, size.width - 2 * side)
        let height = max(0, size.height - 2 * margin)
        let free = max(0, min(size.height - margin, bottom) - max(margin, top))
        let initialWidth = min(458, max(286, size.width * 0.90))
        let compactWidth = max(min(266,width),requestedWidth ?? initialWidth)
        panel = full ? size : CGSize(width: min(compactWidth, width),
                                     height: min(height, max(182, requestedHeight ?? min(340, free))))
    }

    // Persist fractions of the same travel as manual dragging. An edge
    // without actual movement must not create a follow-up instruction.
    func shiftedX(x:Double,y:Double,points:Int) -> Double? {
        guard [-72,-48,-24,24,48,72].contains(points) else { return nil }
        let next = saved(x:x,y:y,drag:CGSize(width:CGFloat(points),height:0)).0
        let delta = center(x:next,y:y).x - center(x:x,y:y).x
        return abs(delta) >= 0.5 && (delta > 0) == (points > 0) ? next : nil
    }

    private var travel: CGSize {
        CGSize(width: max(0, size.width - panel.width - 2 * side),
               height: max(0, size.height - panel.height - 2 * margin))
    }

    func center(x: Double, y: Double, drag: CGSize = .zero) -> CGPoint {
        func point(_ fraction: Double, _ delta: CGFloat, _ length: CGFloat,
                   _ distance: CGFloat, _ margin: CGFloat, _ fallback: CGFloat) -> CGFloat {
            let start = margin + length / 2
            let value = (0...1).contains(fraction) ? start + CGFloat(fraction) * distance : fallback
            return min(start + distance, max(start, value + delta))
        }
        return CGPoint(x: point(x, drag.width, panel.width, travel.width, side, size.width / 2),
                       y: point(y, drag.height, panel.height, travel.height, margin, size.height / 2))
    }

    /// Keep the top left fixed and recompute each fraction against its new travel.
    func resized(x: Double, y: Double, delta: CGSize) -> (panel: CGSize, x: Double, y: Double) {
        let c = center(x:x,y:y)
        func axis(_ length: CGFloat, _ shift: CGFloat, _ start: CGFloat, _ inset: CGFloat,
                  _ extent: CGFloat, _ minimum: CGFloat, _ old: Double) -> (CGFloat,Double) {
            guard shift != 0 else { return (length,old) }
            let next = min(extent-inset-start, max(minimum,length+shift))
            let distance = extent-2*inset-next
            return (max(0,next),distance > 0 ? min(1,max(0,Double((start-inset)/distance))) : old)
        }
        let w = axis(panel.width,delta.width,c.x-panel.width/2,side,size.width,266,x)
        let h = axis(panel.height,delta.height,c.y-panel.height/2,margin,size.height,182,y)
        return (CGSize(width:w.0,height:h.0),w.1,h.1)
    }

    func saved(x: Double, y: Double, drag: CGSize) -> (Double, Double) {
        let c = center(x: x, y: y, drag: drag)
        func fraction(_ value: CGFloat, _ length: CGFloat, _ available: CGFloat, _ margin: CGFloat, _ old: Double) -> Double {
            guard available > 0 else { return old }
            return min(1, max(0, Double((value - length / 2 - margin) / available)))
        }
        return (fraction(c.x, panel.width, travel.width, side, x), fraction(c.y, panel.height, travel.height, margin, y))
    }
}

/// The host requests an open or close. Only the matching animation completion
/// can unmount the panel, including when a new tap reverses an in-flight close.
struct LauncherChatMotion {
    private(set) var mounted = false
    private(set) var requested = false
    private(set) var revision: UInt64 = 0
    static let duration = 0.34

    mutating func request(_ open: Bool) {
        revision &+= 1
        requested = open
        mounted = open || mounted
    }

    mutating func finish(_ ticket: UInt64) -> Bool {
        guard ticket == revision, mounted, !requested else { return false }
        mounted = false
        return true
    }

    static func position(_ progress: CGFloat, from origin: CGPoint, to target: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + (target.x-origin.x)*progress, y: origin.y + (target.y-origin.y)*progress)
    }

    /// Keep a full-size canvas anchored to the panel's fixed top-left corner.
    /// Resizing only changes its clip. No particle period depends on panel size.
    static func particleField(host: CGSize, horizontal: CGFloat, vertical: CGFloat) -> CGSize {
        CGSize(width:max(1,host.width+horizontal),height:max(1,host.height+vertical))
    }
}
