import SwiftUI

enum LauncherAssistantControl: String, Hashable {
    case gyroEnabled, deadzone, renderScale
}

struct LauncherAssistantControlRequest: Equatable {
    let id = UUID()
    let control: LauncherAssistantControl
    let chapter: PanelChapter
}

private enum LauncherAssistantViewport: Hashable { case scroll }

private struct LauncherAssistantControlFrames: PreferenceKey {
    static var defaultValue: [LauncherAssistantControl:CGRect] { [:] }

    static func reduce(value: inout [LauncherAssistantControl:CGRect],
                       nextValue: () -> [LauncherAssistantControl:CGRect]) {
        value.merge(nextValue(),uniquingKeysWith:{ _, latest in latest })
    }
}

extension View {
    func launcherAssistantControl(_ control: LauncherAssistantControl,
                                  highlighted: LauncherAssistantControl?) -> some View {
        self
            .overlay {
                if highlighted == control {
                    RoundedRectangle(cornerRadius:9)
                        .strokeBorder(Lagoon.ice,lineWidth:2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background {
                GeometryReader { area in
                    Color.clear.preference(key:LauncherAssistantControlFrames.self,
                        value:[control:area.frame(in:.named(LauncherAssistantViewport.scroll))])
                }.allowsHitTesting(false)
            }
            .id(control)
    }
}

struct LauncherAssistantRevealScroll: ViewModifier {
    let request: LauncherAssistantControlRequest?
    let reader: ScrollViewProxy
    let onRevealed: (LauncherAssistantControlRequest, Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frames: [LauncherAssistantControl:CGRect] = [:]

    func body(content: Content) -> some View {
        GeometryReader { viewport in
            content
                .coordinateSpace(name:LauncherAssistantViewport.scroll)
                .onPreferenceChange(LauncherAssistantControlFrames.self) { frames = $0 }
                .task(id:request?.id) {
                    guard let request else { return }
                    for _ in 0..<4 {
                        do { try await Task.sleep(nanoseconds:90_000_000) } catch { return }
                        guard frames[request.control] != nil else { continue }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration:0.27)) {
                            reader.scrollTo(request.control,anchor:.center)
                        }
                        do { try await Task.sleep(nanoseconds:reduceMotion ? 50_000_000 : 330_000_000) }
                        catch { return }
                        guard !Task.isCancelled else { return }
                        if let frame=frames[request.control],
                           frame.height > 0, frame.midY >= 0, frame.midY <= viewport.size.height {
                            onRevealed(request,true)
                            return
                        }
                    }
                    guard !Task.isCancelled else { return }
                    onRevealed(request,false)
                }
        }
    }
}
