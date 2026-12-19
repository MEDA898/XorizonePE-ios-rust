import SwiftUI
import CoreMotion
import UIKit

private struct LauncherEffectsActiveKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var launcherEffectsActive: Bool {
        get { self[LauncherEffectsActiveKey.self] }
        set { self[LauncherEffectsActiveKey.self] = newValue }
    }
}

enum AmbientStyle: String, CaseIterable {
    case fireflies, snow, stardust, off
    var title: String {
        switch self {
        case .fireflies: "Светлячки"
        case .snow: "Снег"
        case .stardust: "Звёздная пыль"
        case .off: "Выкл."
        }
    }
}

@MainActor final class PanoramaMotion: ObservableObject {
    @Published private(set) var displacement: CGSize = .zero
    private let manager = CMMotionManager()
    private var reference: CGSize?
    private var orientation: UIInterfaceOrientation?

    func setActive(_ enabled: Bool) {
        if enabled && manager.isDeviceMotionAvailable {
            guard !manager.isDeviceMotionActive else { return }
            reference = nil
            manager.deviceMotionUpdateInterval = 1.0 / 30.0
            manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let self, self.manager.isDeviceMotionActive, let gravity = motion?.gravity else { return }
                let facing = UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }
                    .first(where: { $0.activationState == .foregroundActive })?.interfaceOrientation ?? .portrait
                var axes = CGSize(width: CGFloat(gravity.x), height: CGFloat(-gravity.y))
                switch facing {
                case .landscapeLeft: axes = CGSize(width: -axes.height, height: axes.width)
                case .landscapeRight: axes = CGSize(width: axes.height, height: -axes.width)
                case .portraitUpsideDown: axes = CGSize(width: -axes.width, height: -axes.height)
                default: break
                }
                if self.reference == nil || self.orientation != facing {
                    self.reference = axes
                    self.orientation = facing
                }
                guard let reference = self.reference else { return }
                func filtered(_ current: CGFloat, _ value: CGFloat, _ limit: CGFloat) -> CGFloat {
                    let target = min(limit, max(-limit, value * 40))
                    return current + (target - current) * 0.18
                }
                let x = filtered(self.displacement.width, axes.width - reference.width, 10)
                let y = filtered(self.displacement.height, axes.height - reference.height, 7)
                if abs(x - self.displacement.width) + abs(y - self.displacement.height) > 0.035 {
                    self.displacement = CGSize(width: x, height: y)
                }
            }
        } else {
            if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
            reference = nil
            orientation = nil
            if displacement != .zero { displacement = .zero }
        }
    }

    deinit { manager.stopDeviceMotionUpdates() }
}

struct MovingPanorama: View {
    let artwork: UIImage
    var strength: CGFloat = 1
    @EnvironmentObject private var motion: PanoramaMotion
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { geo in
            let overscan: CGFloat = reduced ? 0 : 24 * strength
            Image(uiImage: artwork)
                .resizable().interpolation(.none).scaledToFill()
                .frame(width: geo.size.width + overscan, height: geo.size.height + overscan)
                .clipped()
                .offset(x: reduced ? 0 : motion.displacement.width * strength,
                        y: reduced ? 0 : motion.displacement.height * strength)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct AmbientParticles: View {
    let style: AmbientStyle
    let animate: Bool
    var soft = false

    @ViewBuilder var body: some View {
        if style != .off {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !animate)) { frame in
                let t = animate ? frame.date.timeIntervalSinceReferenceDate : 0
                Canvas { context, size in
                    guard size.width > 0, size.height > 0 else { return }
                    for i in 0..<(soft ? 16 : 30) {
                        let seed = Double(i)
                        let x0 = unit(seed * 0.6180339887 + 0.043)
                        let y0 = unit(seed * 0.4142135624 + 0.21)
                        let variant = unit(seed * 0.7548776662 + 0.37)
                        let phase = unit(t / 18 + variant) * 2 * Double.pi
                        var x = x0 * Double(size.width)
                        var y = y0 * Double(size.height)
                        var radius: Double
                        var opacity: Double
                        var color: Color
                        switch style {
                        case .fireflies:
                            x += sin(phase + seed) * (4 + 9 * variant)
                            y += cos(phase + seed * 1.7) * (4 + 8 * variant)
                            radius = 0.65 + 1.25 * variant
                            opacity = (0.25 + 0.32 * variant) * (0.69 + 0.31 * sin(phase * 2 + seed))
                            color = variant > 0.64 ? Color(red:1,green:0.72,blue:0.36)
                                                   : Color(red:1,green:0.88,blue:0.59)
                        case .snow:
                            x += sin(phase + seed) * (4 + 5 * variant)
                            y = unit(y0 + t * (0.018 + 0.015 * variant)) * Double(size.height)
                            radius = 0.75 + 1.3 * variant
                            opacity = 0.25 + 0.31 * variant
                            color = Color(red:0.83,green:0.92,blue:1)
                        case .stardust:
                            x = unit(x0 + t * (0.007 + 0.009 * variant)) * Double(size.width)
                            y += sin(phase + seed) * 5
                            radius = 0.55 + 1.2 * variant
                            opacity = (0.22 + 0.35 * variant) * (0.74 + 0.26 * cos(phase + seed))
                            color = variant > 0.6 ? Color(red:0.57,green:0.73,blue:1)
                                                  : Color(red:0.79,green:0.64,blue:1)
                        case .off: continue
                        }
                        if soft { opacity *= 0.68 }
                        let point = CGPoint(x: CGFloat(x), y: CGFloat(y))
                        context.fill(dot(point, radius: CGFloat(radius * 2.4)), with: .color(color.opacity(opacity * 0.12)))
                        context.fill(dot(point, radius: CGFloat(radius)), with: .color(color.opacity(opacity)))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func unit(_ value: Double) -> Double { value - floor(value) }
    private func dot(_ p: CGPoint, radius r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
    }
}

struct AmbientStylePicker: View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @Binding var selection: AmbientStyle
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.launcherEffectsActive) private var effectsActive

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text("Частицы фона").font(.subheadline.weight(.semibold))
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),
                                     count:dynamicType.isAccessibilitySize ? 1 : 2),spacing:8) {
                ForEach(AmbientStyle.allCases,id:\.self) { style in
                    Button { selection = style } label: { tile(style) }
                        .buttonStyle(ChoicePress())
                        .accessibilityLabel(style.title)
                        .accessibilityAddTraits(selection == style ? .isSelected : [])
                }
            }
        }
        .accessibilityElement(children:.contain)
    }

    private func tile(_ style: AmbientStyle) -> some View {
        let active = selection == style
        return VStack(alignment:.leading,spacing:7) {
            ZStack(alignment:.topTrailing) {
                LinearGradient(colors:swatch(style),startPoint:.topTrailing,endPoint:.bottomLeading)
                if style == .off {
                    Image(systemName:"circle.slash").font(.caption.weight(.medium))
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                        .foregroundStyle(PanelLook.dim)
                } else {
                    AmbientParticles(style:style,animate:active && effectsActive && !reduced)
                }
                if active {
                    Image(systemName:"checkmark.circle.fill")
                        .foregroundStyle(look == .panorama ? Lagoon.ice : green)
                        .padding(6)
                }
            }.frame(height:34).clipShape(RoundedRectangle(cornerRadius:7)).accessibilityHidden(true)
            Text(style.title)
                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                .fixedSize(horizontal:false,vertical:true)
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(7)
        .modifier(ThemeTile(selected:active,fill:active ? green.opacity(0.13) : PanelLook.canvas,
                            edge:active ? green.opacity(0.75) : PanelLook.stroke,radius:9))
        .contentShape(RoundedRectangle(cornerRadius:9))
    }

    private func swatch(_ style: AmbientStyle) -> [Color] {
        switch style {
        case .fireflies: [Color(red:0.23,green:0.12,blue:0.16), PanelLook.canvas]
        case .snow: [Color(red:0.10,green:0.18,blue:0.31), PanelLook.canvas]
        case .stardust: [Color(red:0.22,green:0.12,blue:0.35), PanelLook.canvas]
        case .off: [PanelLook.canvas, PanelLook.canvas]
        }
    }
}
