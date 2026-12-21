import SwiftUI

enum LauncherAssistantControl: String, Hashable {
    case skinPNG, inventory, actions, hudSection, gyroEnabled, deadzone, renderScale, benchmark, swipe, horizontal, vertical, alex, download, hud, fps, memory, audio
}

/// Only these launcher switches are authorized typed assistant controls.
enum AssistantLauncherSwitch: Hashable, CaseIterable {
    case fps, gyro, hud

    init?(_ control: LauncherAssistantControl) {
        switch control {
        case .fps: self = .fps
        case .gyroEnabled: self = .gyro
        case .hud: self = .hud
        default: return nil
        }
    }

    var control: LauncherAssistantControl {
        switch self {
        case .fps: .fps
        case .gyro: .gyroEnabled
        case .hud: .hud
        }
    }

    var storageKey: String {
        switch self {
        case .fps: "hz"
        case .gyro: "gyroEnabled"
        case .hud: "touchHUD"
        }
    }

    var defaultValue: Bool { self == .hud }
}

struct LauncherAssistantControlRequest: Equatable {
    let id = UUID()
    let control: LauncherAssistantControl
    let chapter: PanelChapter

    var target: AssistantTarget {
        AssistantLauncherSwitch(control).map { .switchThumb($0) } ?? .control(control)
    }
}

enum AssistantTarget: Hashable {
    case preset(LauncherAssistantControl,Int), switchThumb(AssistantLauncherSwitch), routeNotice
    case appearance(AssistantStyle), quickNick, quickSave, catalogSearch, install(String), play, addon(AssistantAddon), close, chat, admin, chatSettings, nickname, nickField, composer, send, profileMenu
    case page(Launcher.Page), chapter(PanelChapter), control(LauncherAssistantControl), chatGrabber, chatPlayerCard, telegram
}

struct AssistantStep: Equatable {
    let id: UUID
    let target: AssistantTarget
}

/// A nonce binds a visible row to one authorized action. A stale selection never
/// advances a later command, even when both commands ask for the same percentage.
struct AssistantPresetChoice: Equatable {
    let request: LauncherAssistantControlRequest
    let value: Int
    var target: AssistantTarget { .preset(request.control,value) }
    init?(_ request: LauncherAssistantControlRequest, action: LauncherAssistantAction) {
        switch (request.control,action) {
        case (.renderScale,.renderScale(let n)) where GameRenderScale(rawValue:n) != nil: value = n
        case (.memory,.atlas(let n)) where n > 0 && GameAtlasBudget(rawValue:n) != nil: value = n
        case (.audio,.audioCache(let n)) where n > 0 && GameMemoryProfile(rawValue:n) != nil: value = n
        default: return nil
        }
        self.request = request
    }
    init?(browsing control:LauncherAssistantControl, selected:Int) {
        guard [.renderScale,.memory,.audio].contains(control) else { return nil }
        request = .init(control:control,chapter:control == .renderScale ? .display : .memory)
        value = selected
    }
    var title: String {
        switch request.control {
        case .renderScale: "Масштаб рендера"
        case .audio: "Кэш звуков"
        default: "Память атласа"
        }
    }
    var options: [(value:Int,label:String)] {
        switch request.control {
        case .renderScale: GameRenderScale.allCases.map { ($0.rawValue,$0.title) }
        case .audio: GameMemoryProfile.allCases.map { ($0.rawValue,$0.title) }
        default: GameAtlasBudget.allCases.map { ($0.rawValue,$0.title) }
        }
    }
}

private struct AssistantFrames: PreferenceKey {
    static var defaultValue: [AssistantTarget:CGRect] { [:] }
    static func reduce(value: inout [AssistantTarget:CGRect], nextValue: () -> [AssistantTarget:CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct AssistantGuidingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var assistantGuiding: Bool {
        get { self[AssistantGuidingKey.self] }
        set { self[AssistantGuidingKey.self] = newValue }
    }
}

private enum AssistantSpace: Hashable { case guide, inactive }

extension View {
    func assistantTarget(_ target: AssistantTarget) -> some View {
        background {
            if target.usesAnchor { AssistantHomeAnchor(target:target).allowsHitTesting(false) }
            GeometryReader { area in
                Color.clear.preference(key: AssistantFrames.self,
                    value: [target: area.frame(in: .named(AssistantSpace.guide))])
            }.allowsHitTesting(false)
        }.id(target)
    }

    func launcherAssistantControl(_ control: LauncherAssistantControl,
                                  highlighted: LauncherAssistantControl?) -> some View {
        overlay {
            if highlighted == control {
                RoundedRectangle(cornerRadius: 9).strokeBorder(Lagoon.ice, lineWidth: 2)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }.anchorPreference(key: AssistantPresetAnchors.self, value: .bounds) { [control:$0] }
        .assistantTarget(.control(control))
    }
}

/// The visible thumb anchors the guide. The enclosing row and the padded
/// hit region are deliberately *not* targets. VoiceOver uses a system Toggle
/// representation, and manual touch updates the same binding as the guide.
struct AssistantSwitchStyle: ToggleStyle {
    let kind: AssistantLauncherSwitch
    let onColor: Color
    let highlighted: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.layoutDirection) private var direction
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment:.leading,spacing:2))
            : AnyLayout(HStackLayout(spacing:12))
        return layout {
            configuration.label
                .fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading)
            Button { configuration.isOn.toggle() } label: {
                ZStack {
                    Capsule()
                        .fill(configuration.isOn ? onColor : Color.white.opacity(0.16))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.28)))
                    Circle()
                        .fill(.white)
                        .overlay(Circle().strokeBorder(highlighted ? Lagoon.ice : .black.opacity(0.16),
                                                       lineWidth:highlighted ? 2 : 1))
                        .shadow(color:.black.opacity(0.26),radius:2,y:1)
                        .frame(width:25,height:25)
                        .assistantTarget(.switchThumb(kind))
                        .padding(.horizontal,3)
                        .frame(maxWidth:.infinity,alignment:configuration.isOn ? .trailing : .leading)
                }
                .frame(width:51,height:31)
                .animation(reduced ? nil : .easeInOut(duration:0.22),value:configuration.isOn)
                .frame(minWidth:44,minHeight:44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(DragGesture(minimumDistance:16).onEnded { value in
                guard enabled, let next = AssistantSwitchHit.swipeValue(value.translation,
                    rightToLeft:direction == .rightToLeft), configuration.isOn != next else { return }
                configuration.isOn = next
            })
            .frame(maxWidth:type.isAccessibilitySize ? .infinity : nil,alignment:.trailing)
        }
        .opacity(enabled ? 1 : 0.55)
        .accessibilityRepresentation {
            Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

// One guide for home, chapter rail and scrollable controls. Geometry is used
// exclusively for painting and checking visibility. Navigation uses typed IDs.
struct AssistantGuide: ViewModifier {
    let step: AssistantStep?
    let reader: ScrollViewProxy
    let reached: (UUID, Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("launcherAssistant.linger") private var linger = false
    @State private var frames: [AssistantTarget:CGRect] = [:]
    @State private var pointing = false
    @Environment(\.assistantPointer) private var cursor
    @StateObject private var reference = AssistantReference()

    func body(content: Content) -> some View {
        GeometryReader { viewport in
            content
                .background(AssistantReferenceView(reference:reference).allowsHitTesting(false))

                .coordinateSpace(name: step == nil ? AssistantSpace.inactive : AssistantSpace.guide)
                .onPreferenceChange(AssistantFrames.self) { next in
                    frames = next
                    if pointing, let step, let rect = step.target.usesAnchor ? currentFrame(step) : next[step.target] {
                        move(step,rect,reference.view?.bounds.size ?? viewport.size)
                    }
                }
                .overlay {
                    if let step, pointing, let rect = currentFrame(step) {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Lagoon.blue.opacity(0.14))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Lagoon.ice, lineWidth: 2))
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX,y: rect.midY)
                            .frame(width:viewport.size.width,height:viewport.size.height).clipped()
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .task(id: step) {
                    pointing = false
                    guard let step else { return }
                    do {
                        try await Task.sleep(for:.milliseconds(140))
                        var last: CGRect?
                        var scrollAttempts = 0
                        // The viewport can resize again after the keyboard or
                        // sheet disappears. Re-read both frames on every pass.
                        for _ in 0..<42 {
                            try Task.checkCancellation()
                            let size = reference.view?.bounds.size ?? viewport.size
                            if let frame = currentFrame(step), !frame.isEmpty {
                                if isVisible(step,frame,in:size) {
                                    if last == frame {
                                        pointing = true
                                        move(step,frame,size)
                                        try await Task.sleep(for:.milliseconds(reduced ? 140 : (linger ? 950 : 550)))
                                        try Task.checkCancellation()
                                        let finalSize = reference.view?.bounds.size ?? size
                                        if let final = currentFrame(step),
                                           abs(final.midX - frame.midX) < 1, abs(final.midY - frame.midY) < 1,
                                           isVisible(step,final,in:finalSize),
                                           atTarget(step,final,in:finalSize) {
                                            reached(step.id,true)
                                            return
                                        }
                                    }
                                    last = frame
                                } else if scrollAttempts < 3 {
                                    last = nil
                                    scrollAttempts += 1
                                    pointing = !reduced && !step.target.isSwitchThumb
                                    if pointing { move(step,frame,size) }
                                    withAnimation(reduced ? nil : .easeInOut(duration:0.42)) {
                                        reader.scrollTo(step.target,anchor:.center)
                                    }
                                    try await Task.sleep(for:.milliseconds(reduced ? 100 : 480))
                                }
                            }
                            try await Task.sleep(for:.milliseconds(50))
                        }
                        try Task.checkCancellation()
                        reached(step.id,false)
                    } catch { return }
                }
        }
    }

    private func currentFrame(_ step: AssistantStep) -> CGRect? {
        if step.target.usesAnchor { return cursor?.bounds(of:step.target,in:reference.view) }
        return frames[step.target]
    }

    private func switchHit(_ rect:CGRect, in size:CGSize) -> CGPoint? {
        AssistantSwitchHit.point(in:rect, viewport:size,
            coveredBy:cursor?.bounds(of:.routeNotice,in:reference.view))
    }

    private func isVisible(_ step:AssistantStep,_ rect:CGRect,in size:CGSize) -> Bool {
        if step.target.isSwitchThumb { return switchHit(rect,in:size) != nil }
        return AssistantVisibility.contains(rect,in:size)
    }

    private func atTarget(_ step:AssistantStep,_ rect:CGRect,in size:CGSize) -> Bool {
        guard step.target.isSwitchThumb && !reduced else { return true }
        guard let point = switchHit(rect,in:size) else { return false }
        return cursor?.aimed(step,from:reference.view,at:point) == true
    }

    private func move(_ step:AssistantStep, _ rect:CGRect, _ size:CGSize) {
        guard !reduced else { cursor?.remove(); return }
        if step.target.isSwitchThumb {
            // The layer position is the tip. Use the measured thumb center
            // exactly; do not clamp it into the row or guess a trailing inset.
            guard let point = switchHit(rect,in:size) else { return }
            cursor?.move(step,from:reference.view,to:point)
        } else {
            let y = min(max(14, rect.midY), max(14, size.height - 14))
            cursor?.move(step,from:reference.view,to:CGPoint(x:rect.midX,y:y))
        }
    }
}

struct AssistantPresetAnchors: PreferenceKey {
    static var defaultValue: [LauncherAssistantControl:Anchor<CGRect>] { [:] }
    static func reduce(value: inout [LauncherAssistantControl:Anchor<CGRect>], nextValue: () -> [LauncherAssistantControl:Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// A material choice palette, anchored to the real picker, for the guided
/// and touch paths. Both select the same row through the same setting write.
/// No synthetic taps and no private native-menu introspection.
struct AssistantPresetPalette: View {
    let choice: AssistantPresetChoice
    let current: Int
    let source: CGRect
    let bounds: CGSize
    let manual: Bool
    let dismiss: () -> Void
    let reached: (AssistantPresetChoice,Int,Bool) -> Void
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let w = min(300,max(1,bounds.width - 16))
        let top: CGFloat = min(65,max(8,bounds.height * 0.21))
        let height = min(CGFloat(choice.options.count * 46 + 60), max(1,bounds.height - top - 8))
        let x = min(max(source.midX,w/2 + 8),max(w/2 + 8,bounds.width - w/2 - 8))
        let below = source.maxY + 6
        let preferred = below + height <= bounds.height - 8 ? below : source.minY - height - 6
        let y = min(max(top,preferred),max(top,bounds.height - height - 8)) + height/2
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(choice.title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if manual {
                    Button(action:dismiss) { Image(systemName:"xmark").frame(width:44,height:44) }
                        .accessibilityLabel("Закрыть список")
                }
            }.padding(.horizontal,12)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing:2) {
                        ForEach(choice.options.map { $0.value },id:\.self) { value in
                            Button { if manual { reached(choice,value,true) } } label: {
                                HStack {
                                    Text(choice.options.first { $0.value == value }?.label ?? "")
                                    Spacer()
                                    if current == value { Image(systemName:"checkmark") }
                                }
                                .frame(maxWidth:.infinity,minHeight:44).padding(.horizontal,12)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .allowsHitTesting(manual)
                            .accessibilityAddTraits(current == value ? .isSelected : [])
                            .assistantTarget(.preset(choice.request.control,value))
                        }
                    }
                }
                .modifier(AssistantGuide(step:manual ? nil : .init(id:choice.request.id,target:choice.target),reader:reader) { id,visible in
                    guard id == choice.request.id else { return }
                    reached(choice,choice.value,visible)
                })
            }
        }
        .padding(.vertical,8).frame(width:w,height:height)
        .background {
            if opaque { RoundedRectangle(cornerRadius:18).fill(Lagoon.night) }
            else {
                #if compiler(>=6.2)
                if #available(iOS 26.0, *) {
                    Color.clear.glassEffect(.regular,in:RoundedRectangle(cornerRadius:18))
                } else { RoundedRectangle(cornerRadius:18).fill(.regularMaterial) }
                #else
                RoundedRectangle(cornerRadius:18).fill(.regularMaterial)
                #endif
            }
        }
        .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(.secondary.opacity(0.35)).allowsHitTesting(false))
        .shadow(color:.black.opacity(0.28),radius:12,y:4)
        .position(x:x,y:y)
    }
}

struct LauncherAssistantRevealScroll: ViewModifier {
    let request: LauncherAssistantControlRequest?
    let reader: ScrollViewProxy
    let onRevealed: (LauncherAssistantControlRequest, Bool) -> Void

    func body(content: Content) -> some View {
        content.modifier(AssistantGuide(step: request.map {
            AssistantStep(id: $0.id, target: $0.target)
        }, reader: reader) { id, visible in
            guard let request, request.id == id else { return }
            onRevealed(request, visible)
        })
    }
}

extension AssistantTarget {
    var isSwitchThumb: Bool { if case .switchThumb = self { return true }; return false }
    var usesAnchor: Bool { isHome || isSwitchThumb || self == .routeNotice || self == .quickNick || self == .quickSave }

    var isHome: Bool {
        switch self {
        case .page, .profileMenu, .chat, .play, .admin, .telegram: true
        default: false
        }
    }
}

private struct AssistantAccountKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

extension EnvironmentValues {
    var assistantAccount: UUID? {
        get { self[AssistantAccountKey.self] }
        set { self[AssistantAccountKey.self] = newValue }
    }
    var assistantInLauncher: Bool { assistantPointer != nil }
}

struct AssistantRouteNotice: View {
    let text: String
    let working: Bool
    var retry: (() -> Void)? = nil
    let close: () -> Void
    @StateObject private var speech = LauncherAssistantSpeech()
    @AppStorage("launcherAssistant.speakAnswers") private var speak = false

    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.footnote.weight(.semibold))
                .accessibilityAddTraits(.updatesFrequently)
            if let retry {
                Button(action:retry) {
                    Image(systemName:"arrow.clockwise").frame(width:44,height:44)
                }.accessibilityLabel("Повторить переход")
            }
            Button(working ? "Приостановить" : "Закрыть",action:close)
                .font(.footnote.bold()).foregroundStyle(Lagoon.ice)
                .frame(minHeight:44)
                .accessibilityHint(working ? "Остановить переход и вернуть управление" : "Закрыть и остановить озвучку")
                .accessibilityIdentifier("assistant.cancelRoute")
        }
        .padding(.horizontal,14)
        .background(Lagoon.night,in:RoundedRectangle(cornerRadius:18))
        .background(AssistantHomeAnchor(target:.routeNotice).allowsHitTesting(false))
        .foregroundStyle(.white)
        .frame(maxWidth:380,alignment:.trailing)
        .onChange(of:speak) { _, value in if !value { speech.stopSpeaking() } }
        .task(id:text) {
            speech.stopSpeaking()
            if speak { speech.speak(text) }
            guard !working else { return }
            guard retry == nil else { return }
            do { try await Task.sleep(for:.seconds(6)) } catch { return }
            close()
        }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)) { _ in
            speech.stopSpeaking()
        }
        .onDisappear { speech.stopSpeaking() }
    }
}

extension View {
    func assistantRouteLock(_ guiding:Bool) -> some View {
        accessibilityHidden(guiding)
            .overlay {
                if guiding {
                    Color.black.opacity(0.06).ignoresSafeArea().contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:0).onChanged { _ in })
                        .accessibilityHidden(true)
                        .interactiveDismissDisabled()
                }
            }
    }
}

private struct AssistantInstallKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    var assistantInstall: ((String) -> Void)? {
        get { self[AssistantInstallKey.self] }
        set { self[AssistantInstallKey.self] = newValue }
    }
}
