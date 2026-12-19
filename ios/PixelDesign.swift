import SwiftUI

/// Two steps at each corner, shared by the panorama and the cards below it.
struct PixelFrame: Shape {
    func path(in r: CGRect) -> Path {
        let d = min(4, min(r.width, r.height) / 4)
        var path = Path()
        path.move(to: CGPoint(x: r.minX + 2*d, y: r.minY))
        for (x,y,sx,sy) in [(r.maxX,r.minY,CGFloat(-1),CGFloat(1)),
                            (r.maxX,r.maxY,-1,-1), (r.minX,r.maxY,1,-1), (r.minX,r.minY,1,1)] {
            let points = [CGPoint(x:x+2*d*sx,y:y), CGPoint(x:x+2*d*sx,y:y+d*sy),
                          CGPoint(x:x+d*sx,y:y+d*sy), CGPoint(x:x+d*sx,y:y+2*d*sy),
                          CGPoint(x:x,y:y+2*d*sy)]
            for point in (sx == sy ? Array(points.reversed()) : points) { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

extension View {
    func pixelFrame(_ fill: Color = .clear, edge: Color = PanelLook.stroke) -> some View {
        modifier(LauncherFrame(fill:fill,edge:edge))
    }
}

private struct LauncherFrame: ViewModifier {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    let fill: Color
    let edge: Color
    @ViewBuilder func body(content: Content) -> some View {
        if look == .panorama {
            content.background(Frost()).clipShape(RoundedRectangle(cornerRadius:22,style:.continuous))
        } else {
            content.background(fill).clipShape(PixelFrame())
            .overlay(PixelFrame().stroke(edge, lineWidth: 1).allowsHitTesting(false))
        }
    }
}

struct PixelPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.1 : 0)
            .offset(y: configuration.isPressed && !reduced ? 2 : 0)
            .animation(reduced ? nil : .easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

struct PixelTrack: View {
    var loading = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        TimelineView(.periodic(from: .now, by: loading && !reduced ? 0.14 : 3600)) { tick in
            let head = loading && !reduced ? Int(tick.date.timeIntervalSinceReferenceDate / 0.14) % 6 : 0
            HStack(spacing: 3) {
                ForEach(0..<6, id: \.self) { i in
                    Rectangle().fill(green.opacity(1 - Double((i + 6 - head) % 6) * 0.16))
                        .frame(width: 6, height: 6)
                }
            }
        }.accessibilityHidden(true)
    }
}
