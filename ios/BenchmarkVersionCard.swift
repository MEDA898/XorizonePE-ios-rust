import SwiftUI

/// Supply a route only after the native 1.12.2 runner verifies resources,
/// renderer and disposable-world support. The route owns its cleanup and
/// error/result presentation; it must never start 26.3 or edit a user's world.
/// Use timings for frames that the legacy renderer actually presents: elapsed
/// seconds, frame count, average/1%-low FPS, P99/max ms, render/simulation
/// distances, render scale, and iOS thermal state before/after. Do not publish
/// a result when cancelled, backgrounded or when renderer timing is missing.
struct LegacyBenchmarkRoute {
    let startDisposableMeasurement: () -> Void
}

struct BenchmarkVersionCard: View {
    private enum Version: Equatable {
        case modern, legacy
    }

    let look: LauncherLook
    let modernAvailable: Bool
    let startModern: () -> Void
    let legacy: LegacyBenchmarkRoute?
    @State private var selection: Version = .modern

    private var canStart: Bool {
        switch selection {
        case .modern: return modernAvailable
        case .legacy: return legacy != nil
        }
    }

    var body: some View {
        Card {
            PanelHeading(title:"Бенчмарк",icon:"gauge.with.dots.needle.67percent")
            Text("Версия для замера").font(.subheadline)
            HStack(spacing:8) {
                versionButton("26.3 Rust", version:.modern, enabled:true,
                              identifier:"benchmark.version.modern")
                versionButton("1.12.2 Rust", version:.legacy, enabled:legacy != nil,
                              identifier:"benchmark.version.legacy")
            }
            if legacy == nil {
                Text("1.12.2 Rust · Недоступно: измерение кадров этого движка пока не подключено.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
                    .accessibilityIdentifier("benchmark.legacy-unavailable")
            }
            if selection == .modern {
                Text("Одинаковый полёт от точки появления: 12 секунд после прогрева. Временный мир без модов; твои сохранения не затрагиваются.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            } else {
                Text("Замер 1.12.2 идёт отдельно во временном мире. Твои сохранения не затрагиваются.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            }
            Button(action:startSelected) {
                Label("Запустить бенчмарк",systemImage:"play.fill")
            }.launcherAction(look,primary:true).disabled(!canStart)
                .accessibilityIdentifier("benchmark.start")
                .assistantTarget(.control(.benchmark))
        }
    }

    private func versionButton(_ title: String, version: Version, enabled: Bool,
                               identifier: String) -> some View {
        Button {
            guard enabled else { return }
            selection = version
        } label: {
            Label(title, systemImage:selection == version ? "checkmark.circle.fill" : "circle")
                .lineLimit(1).minimumScaleFactor(0.8)
        }.launcherAction(look,primary:selection == version).disabled(!enabled)
            .accessibilityAddTraits(selection == version ? .isSelected : [])
            .accessibilityIdentifier(identifier)
    }

    private func startSelected() {
        switch selection {
        case .modern:
            guard modernAvailable else { return }
            startModern()
        case .legacy:
            legacy?.startDisposableMeasurement()
        }
    }
}
