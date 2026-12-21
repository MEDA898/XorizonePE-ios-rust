import SwiftUI

enum LauncherAssistantControl: String, Hashable {
    case skinPNG, inventory, actions, hudSection, gyroEnabled, deadzone, renderScale, benchmark, swipe, horizontal, vertical, alex, download, hud, fps, memory, audio
}

struct LauncherAssistantControlRequest: Equatable {
    let id = UUID()
    let control: LauncherAssistantControl
    let chapter: PanelChapter
}

enum AssistantTarget: Hashable {
    case appearance(AssistantStyle), quickNick, quickSave, catalogSearch, install(String), play, addon(AssistantAddon), close, chat, admin, chatSettings, nickname, nickField, composer, send, profileMenu
    case page(Launcher.Page), chapter(PanelChapter), control(LauncherAssistantControl), chatGrabber, chatPlayerCard, telegram
}

struct AssistantStep: Equatable {
    let id: UUID
    let target: AssistantTarget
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
        }.assistantTarget(.control(control))
    }
}

// One guide for home, chapter rail and scrollable controls. Geometry is used
// exclusively for painting and checking visibility. Navigation uses typed IDs.
struct AssistantGuide: ViewModifier {
    let step: AssistantStep?
    let reader: ScrollViewProxy
    let reached: (UUID, Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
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
                        move(step,rect,viewport.size)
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
                                if AssistantVisibility.contains(frame, in:size) {
                                    if last == frame {
                                        pointing = true
                                        move(step,frame,size)
                                        try await Task.sleep(for:.milliseconds(reduced ? 140 : 480))
                                        try Task.checkCancellation()
                                        if let final = currentFrame(step),
                                           abs(final.midX - frame.midX) < 1, abs(final.midY - frame.midY) < 1,
                                           AssistantVisibility.contains(final,in:reference.view?.bounds.size ?? size) {
                                            reached(step.id,true)
                                            return
                                        }
                                    }
                                    last = frame
                                } else if scrollAttempts < 3 {
                                    last = nil
                                    scrollAttempts += 1
                                    pointing = !reduced
                                    move(step,frame,size)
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

    private func move(_ step:AssistantStep, _ rect:CGRect, _ size:CGSize) {
        guard !reduced else { cursor?.remove(); return }
        let x = step.target == .control(.gyroEnabled) ? rect.maxX - min(25, rect.width/2) : rect.midX
        let y = min(max(14, rect.midY), max(14, size.height - 14))
        cursor?.move(step,from:reference.view,to:CGPoint(x:x,y:y))
    }
}

struct LauncherAssistantRevealScroll: ViewModifier {
    let request: LauncherAssistantControlRequest?
    let reader: ScrollViewProxy
    let onRevealed: (LauncherAssistantControlRequest, Bool) -> Void

    func body(content: Content) -> some View {
        content.modifier(AssistantGuide(step: request.map {
            AssistantStep(id: $0.id, target: .control($0.control))
        }, reader: reader) { id, visible in
            guard let request, request.id == id else { return }
            onRevealed(request, visible)
        })
    }
}

extension AssistantTarget {
    var usesAnchor: Bool { isHome || self == .quickNick || self == .quickSave }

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
