import SwiftUI

enum LauncherAssistantControl: String, Hashable {
    case gyroEnabled, deadzone, renderScale, benchmark, swipe, horizontal, vertical, alex, download, hud, fps, memory, audio
}

struct LauncherAssistantControlRequest: Equatable {
    let id = UUID()
    let control: LauncherAssistantControl
    let chapter: PanelChapter
}

enum AssistantTarget: Hashable {
    case catalogSearch, install(String), play, addon(AssistantAddon), close, chat, admin, chatSettings, nickname, nickField, composer, send, profileMenu
    case page(Launcher.Page), chapter(PanelChapter), control(LauncherAssistantControl)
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
                    if pointing, let step, let rect = next[step.target] {
                        move(step,rect,viewport.size)
                    }
                }
                .overlay {
                    if let step, let rect = frames[step.target], pointing {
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
                        try await Task.sleep(for: .milliseconds(150))
                        for _ in 0..<12 {
                            if let frame = frames[step.target], !frame.isEmpty { break }
                            try await Task.sleep(for: .milliseconds(50))
                        }
                        guard let frame = frames[step.target], !frame.isEmpty else {
                            reached(step.id, false)
                            return
                        }
                        move(step,frame,viewport.size)
                        if !AssistantVisibility.contains(frame, in: viewport.size) {
                            pointing = !reduced
                            withAnimation(reduced ? nil : .easeInOut(duration: 0.42)) {
                                reader.scrollTo(step.target, anchor: .center)
                            }
                            try await Task.sleep(for: .milliseconds(reduced ? 100 : 480))
                        }
                        guard visible(step, viewport.size) else { reached(step.id, false); return }
                        pointing = true
                        if let current = frames[step.target] { move(step,current,viewport.size) }
                        try await Task.sleep(for: .milliseconds(reduced ? 115 : 420))
                        guard visible(step, viewport.size) else { reached(step.id, false); return }
                        try await Task.sleep(for: .milliseconds(reduced ? 25 : 60))
                        try Task.checkCancellation()
                        reached(step.id, visible(step, viewport.size))
                    } catch { return }
                }
        }
    }

    private func visible(_ step: AssistantStep, _ size: CGSize) -> Bool {
        guard let frame = frames[step.target] else { return false }
        return AssistantVisibility.contains(frame, in: size)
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
    var isHome: Bool {
        switch self {
        case .page, .profileMenu, .chat, .play, .admin: true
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
    let close: () -> Void
    @StateObject private var speech = LauncherAssistantSpeech()
    @AppStorage("launcherAssistant.speakAnswers") private var speak = false

    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.footnote.weight(.semibold))
                .accessibilityAddTraits(.updatesFrequently)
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
            guard !working else { return }
            if speak { speech.speak(text) }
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
