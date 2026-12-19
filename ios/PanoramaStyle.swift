import SwiftUI

enum Lagoon {
    static let play = LinearGradient(colors:[Color(red:0.22,green:0.43,blue:0.99),
                                             Color(red:0.12,green:0.24,blue:0.71)],
                                     startPoint:.topLeading,endPoint:.bottomTrailing)
    static let inactive = LinearGradient(colors:[.gray.opacity(0.65),night.opacity(0.86)],
                                         startPoint:.top,endPoint:.bottom)
    static let blue = Color(red:0.21, green:0.48, blue:1)
    static let ice = Color(red:0.66, green:0.85, blue:1)
    static let night = Color(red:0.025, green:0.055, blue:0.115)
    static let edge = Color.white.opacity(0.18)
}

struct FloatPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.13 : 0)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct GlassBar: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content.background(Lagoon.night, in: Capsule())
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular.tint(Lagoon.night.opacity(0.34)), in: Capsule())
            } else {
                material(content)
            }
            #else
            material(content)
            #endif
        }
    }
    private func material(_ content: Content) -> some View {
        content.background(.black.opacity(0.22), in: Capsule())
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Lagoon.edge))
    }
}

struct Frost: View {
    var radius: CGFloat = 22
    var selected = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    var body: some View {
        let shape = RoundedRectangle(cornerRadius:radius, style:.continuous)
        shape.fill(.thinMaterial)
            .overlay(shape.fill(opaque ? Lagoon.night : Lagoon.night.opacity(0.44)))
            .overlay(shape.fill(selected ? Lagoon.blue.opacity(0.65) : Color.clear))
            .overlay(shape.strokeBorder(selected ? Lagoon.ice : Lagoon.edge))
            .allowsHitTesting(false)
    }
}

struct ThemeTile: ViewModifier {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @Environment(\.accessibilityReduceMotion) private var reduced
    let selected: Bool
    let fill: Color
    let edge: Color
    let radius: CGFloat
    func body(content: Content) -> some View {
        content.background {
            if look == .panorama {
                Frost(radius:16, selected:selected)
                    .animation(reduced ? nil : .easeOut(duration:0.16), value:selected)
            } else {
                RoundedRectangle(cornerRadius:radius).fill(fill)
                    .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(edge))
            }
        }
    }
}

extension View {
    func floatingBar() -> some View { modifier(GlassBar()) }

    @ViewBuilder func launcherPicker(_ look: LauncherLook) -> some View {
        if look == .panorama {
            pickerStyle(.menu).padding(.horizontal,8).frame(maxWidth:.infinity, minHeight:44, alignment:.leading)
                .background(Frost(radius:14))
        } else { pickerStyle(.segmented) }
    }

    @ViewBuilder func launcherAction(_ look: LauncherLook, primary: Bool = false) -> some View {
        if look == .classic {
            if primary { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        } else if primary {
            buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .tint(Color(red:0.15,green:0.39,blue:0.92)).foregroundStyle(.white)
        } else {
            buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Lagoon.ice)
        }
    }
}

struct PanoramaSection: View {
    let title: String
    var body: some View {
        Text(title).font(.title3.bold()).foregroundStyle(.white)
            .padding(.top, 6).accessibilityAddTraits(.isHeader)
    }
}

struct ScenicPanel: View {
    var body: some View {
        ScenicImage()
            .overlay {
                LinearGradient(colors:[Lagoon.night.opacity(0.56),Lagoon.night.opacity(0.78)],
                               startPoint:.topLeading,endPoint:.bottomTrailing)
            }
            .ignoresSafeArea().allowsHitTesting(false)
    }
}

struct ChoicePress: ButtonStyle {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(look == .panorama && !reduced && configuration.isPressed ? 0.97 : 1)
            .animation(reduced || look == .classic ? nil : .easeOut(duration:0.14),value:configuration.isPressed)
    }
}
