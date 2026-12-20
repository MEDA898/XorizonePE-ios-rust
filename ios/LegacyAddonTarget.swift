import SwiftUI

enum AddonTarget: String, CaseIterable, Identifiable {
    case modern = "26.3 Rust"
    case legacy = "1.12.2 Rust"
    var id: String { rawValue }
}

/// Never mount the 26.3 catalog, storage or install actions on this target.
struct LegacyAddonUnavailable: View {
    @Binding var busy:Bool
    private enum Section: String, CaseIterable, Identifiable {
        case textures = "Текстуры"
        case shaders = "Шейдеры"
        case mods = "Моды"
        case installed = "Установлено"
        var id: String { rawValue }

        var reason: String {
            switch self {
            case .textures:
                "Движок читает основной пакет ресурсов 1.12.2, но пока не умеет применять отдельные текстурпаки поверх него."
            case .shaders:
                "В рендерере 1.12.2 пока нет загрузчика внешних шейдерпаков."
            case .mods:
                "В режиме 1.12.2 нет загрузчика модов. Java-моды и пакеты Horizon для 26.3 не совместимы."
            case .installed:
                "Для режима 1.12.2 нет подключённого менеджера пакетов. Дополнения 26.3 здесь не отображаются."
            }
        }
    }

    @State private var section: Section = .textures

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Picker("Тип дополнения",selection:$section) {
                ForEach(Section.allCases) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }.pickerStyle(.segmented).accessibilityIdentifier("catalog.legacy.section").disabled(busy)
            #if HPE_LEGACY_NATIVE_COPY && HPE_NATIVE_LEGACY
            if section == .textures || section == .installed {
                LegacyTextureAddonControls(busy:$busy)
            } else {
                unsupported
            }
            #else
            unsupported
            #endif
        }
    }

    private var unsupported:some View {
        Card {
            Label("Недоступно в 1.12.2",systemImage:"info.circle")
                .font(.subheadline.weight(.semibold))
            Text(section.reason).font(.footnote).foregroundStyle(PanelLook.dim)
        }.accessibilityIdentifier("catalog.legacy.unavailable")
    }
}
