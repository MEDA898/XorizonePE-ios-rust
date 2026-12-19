import SwiftUI

// Destinations are anchors in a single scroll view, so using the rail never
// recreates a form, restarts its tasks or drops the current editor draft.
enum PanelChapter: String {
    case theme = "Вид и фон", display = "Запуск и экран", memory = "Память"
    case benchmark = "Бенчмарк", about = "О приложении"
    case layout = "Редактор HUD", inventory = "Инвентарь", camera = "Камера и HUD"
    case touch = "Кнопки", sneak = "Приседание"
    case player = "Имя", skin = "Скин"
    case package = "Пакет", source = "Загрузка и импорт"

    var symbol: String {
        switch self {
        case .theme: "photo.on.rectangle"
        case .display: "rectangle.on.rectangle"
        case .memory: "memorychip"
        case .benchmark: "gauge.with.dots.needle.67percent"
        case .about: "info.circle"
        case .layout: "gamecontroller"
        case .inventory: "square.grid.3x3"
        case .camera: "viewfinder"
        case .touch: "hand.tap"
        case .sneak: "figure.walk"
        case .player: "person"
        case .skin: "tshirt"
        case .package: "shippingbox"
        case .source: "arrow.down.circle"
        }
    }
}

extension Launcher.Page {
    var chapters: [PanelChapter] {
        switch self {
        case .controls: [.layout,.inventory,.camera,.touch,.sneak]
        case .settings: [.theme,.layout,.display,.memory,.benchmark,.about]
        case .profile: [.player,.skin]
        case .resources: [.package,.source]
        case .news,.catalog: []
        }
    }
}

struct PanoramaWorkspace<Rail: View, Content: View>: View {
    let title: String
    let subtitle: String
    var chapters: [PanelChapter] = []
    var closeEnabled = true
    let close: () -> Void
    @ViewBuilder var rail: Rail
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        GeometryReader { geo in
            let sizes = LauncherLayout(size:geo.size, accessible:type.isAccessibilitySize)
            let split = sizes.split
            let layout = split ? AnyLayout(HStackLayout(alignment:.top,spacing:16))
                               : AnyLayout(VStackLayout(alignment:.leading,spacing:8))
            ScrollViewReader { scroll in
                layout {
                    VStack(alignment:.leading,spacing:10) {
                        HStack(spacing:12) {
                            Button(action:close) {
                                Image(systemName:"chevron.left").font(.headline.bold())
                                    .frame(width:44,height:44).floatingBar()
                            }
                            .accessibilityLabel("На главную").disabled(!closeEnabled)
                            .buttonStyle(FloatPress())
                            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                                .minimumScaleFactor(0.82)
                        }
                        if split {
                            ScrollView {
                                VStack(alignment:.leading,spacing:10) {
                                    rail
                                    if !chapters.isEmpty {
                                        VStack(spacing:0) {
                                            ForEach(chapters,id:\.self) { chapter in
                                                Button {
                                                    withAnimation(reduced ? nil : .easeInOut(duration:0.22)) {
                                                        scroll.scrollTo(chapter,anchor:.top)
                                                    }
                                                } label: {
                                                    HStack(spacing:9) {
                                                        Image(systemName:chapter.symbol)
                                                            .foregroundStyle(Lagoon.ice).frame(width:22)
                                                        Text(chapter.rawValue).font(.subheadline.weight(.medium))
                                                            .multilineTextAlignment(.leading)
                                                        Spacer(minLength:0)
                                                    }
                                                    .padding(.horizontal,12).frame(minHeight:46)
                                                    .contentShape(Rectangle())
                                                }.buttonStyle(FloatPress())
                                            }
                                        }.padding(.vertical,4).background(Frost())
                                    }
                                    if !subtitle.isEmpty {
                                        Text(subtitle).font(.footnote).foregroundStyle(.white.opacity(0.86))
                                            .fixedSize(horizontal:false,vertical:true)
                                            .shadow(color:.black,radius:4).padding(.horizontal,6)
                                    }
                                }
                            }.scrollBounceBehavior(.basedOnSize)
                        }
                    }.frame(width:split ? sizes.railWidth : nil,alignment:.leading)
                    ScrollView {
                        VStack(alignment:.leading,spacing:13) {
                            if !split {
                                if !subtitle.isEmpty { Text(subtitle).font(.subheadline) }
                                rail
                            }
                            content
                        }
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(.bottom,16)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                }
                .padding(.horizontal,sizes.inset)
                .padding(.top,12).padding(.bottom,6)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }
        }
        .foregroundStyle(.white).tint(Lagoon.ice)
        .background { ScenicPanel() }
        .presentationDragIndicator(.hidden)
        .presentationCompactAdaptation(.fullScreenCover)
    }
}

struct LauncherLookCards: View {
    @Binding var selection: LauncherLook
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let layout = type.isAccessibilitySize || type >= .xxLarge
            ? AnyLayout(VStackLayout(spacing:8)) : AnyLayout(HStackLayout(spacing:8))
        return layout {
            ForEach(LauncherLook.allCases,id:\.self) { option in
                let active = option == selection
                Button { selection = option } label: {
                    VStack(alignment:.leading,spacing:6) {
                        HStack {
                            Image(systemName:option.prefersLandscape ? "iphone.gen3.landscape" : "iphone.gen3")
                                .font(.title2)
                            Spacer()
                            Image(systemName:active ? "checkmark.circle.fill" : "circle")
                        }
                        Text(option.title).font(.subheadline.bold())
                        Text(option.prefersLandscape ? "Горизонтально" : "Вертикально")
                            .font(.caption).foregroundStyle(.white.opacity(0.86))
                    }
                    .padding(12).frame(maxWidth:.infinity,alignment:.leading)
                    .modifier(ThemeTile(selected:active,fill:.clear,edge:.clear,radius:16))
                }
                .buttonStyle(FloatPress()).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.accessibilityIdentifier("launcher-look")
    }
}
