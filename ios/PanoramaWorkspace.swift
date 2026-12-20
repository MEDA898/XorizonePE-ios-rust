import SwiftUI

// Settings use selection; other workspaces keep their existing scroll anchors.
enum PanelChapter: String {
    case theme = "Вид и фон", display = "Запуск и экран", memory = "Память"
    case benchmark = "Бенчмарк", about = "О приложении"
    case layout = "Редактор HUD", inventory = "Инвентарь", camera = "Камера и HUD"
    case touch = "Кнопки", sneak = "Приседание"
    case hudControls = "HUD и камера", actions = "Действия"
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
        case .hudControls: "gamecontroller"
        case .actions: "hand.tap"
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
        case .controls: [.hudControls,.actions,.inventory]
        case .settings: [.theme,.layout,.display,.memory,.benchmark,.about]
        case .profile: [.player,.skin]
        case .resources: [.package,.source]
        case .news,.catalog,.assistant,.assistantDM: []
        }
    }
}

private struct SelectedPanoramaChapterKey: EnvironmentKey {
    static let defaultValue: PanelChapter? = nil
}

private extension EnvironmentValues {
    var selectedPanoramaChapter: PanelChapter? {
        get { self[SelectedPanoramaChapterKey.self] }
        set { self[SelectedPanoramaChapterKey.self] = newValue }
    }
}

struct PanoramaChapterContent<Content: View>: View {
    let chapter: PanelChapter
    @ViewBuilder var content: Content
    @Environment(\.selectedPanoramaChapter) private var selection

    var body: some View {
        if selection == nil || selection == chapter {
            content
        }
    }
}

struct PanoramaWorkspace<Rail: View, Content: View>: View {
    let title: String
    let subtitle: String
    var chapters: [PanelChapter] = []
    var switchesChapters = false
    var closeEnabled = true
    var assistantRequest: LauncherAssistantControlRequest? = nil
    var assistantDidReveal: (LauncherAssistantControlRequest, Bool) -> Void = { _,_ in }
    @Environment(\.assistantPointer) private var pointer
    @State private var guidedChapter: UUID?
    @State private var selectedChapter: PanelChapter? = nil
    let close: () -> Void
    @ViewBuilder var rail: Rail
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        GeometryReader { geo in
            let sizes = LauncherLayout(size:geo.size, accessible:type.isAccessibilitySize)
            let split = sizes.split
            let activeChapter: PanelChapter? = split && switchesChapters ? (selectedChapter ?? chapters.first) : nil
            let guiding = split && switchesChapters && assistantRequest?.id != guidedChapter && assistantRequest != nil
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
                            .buttonStyle(FloatPress()).assistantTarget(.close)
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
                                                let active = activeChapter == chapter
                                                Button {
                                                    if let request = assistantRequest {
                                                        assistantDidReveal(request,false)
                                                    } else if switchesChapters {
                                                        selectedChapter = chapter
                                                    } else {
                                                        withAnimation(reduced ? nil : .easeInOut(duration:0.22)) {
                                                            scroll.scrollTo(chapter,anchor:.top)
                                                        }
                                                    }
                                                } label: {
                                                    HStack(spacing:9) {
                                                        Image(systemName:chapter.symbol)
                                                            .foregroundStyle(Lagoon.ice).frame(width:22)
                                                        Text(chapter.rawValue).font(.subheadline.weight(.medium))
                                                            .multilineTextAlignment(.leading)
                                                        Spacer(minLength:0)
                                                        if active {
                                                            Image(systemName:"chevron.right")
                                                                .font(.caption.bold()).foregroundStyle(Lagoon.ice)
                                                        }
                                                    }
                                                    .padding(.horizontal,12)
                                                    .frame(maxWidth:.infinity,minHeight:46,alignment:.leading)
                                                    .background {
                                                        if active { Frost(radius:10,selected:true) }
                                                    }
                                                    .contentShape(Rectangle())
                                                }
                                                .buttonStyle(FloatPress())
                                                .accessibilityAddTraits(active ? .isSelected : [])
                                                .assistantTarget(.chapter(chapter))
                                                .accessibilityIdentifier("panorama.chapter.\(chapter.symbol)")
                                            }
                                        }.padding(.vertical,4).background(Frost())
                                    }
                                    if !subtitle.isEmpty {
                                        Text(subtitle).font(.footnote).foregroundStyle(.white.opacity(0.86))
                                            .fixedSize(horizontal:false,vertical:true)
                                            .shadow(color:.black,radius:4).padding(.horizontal,6)
                                    }
                                }
                            }
                            .modifier(AssistantGuide(step: guiding ? assistantRequest.map {
                                AssistantStep(id:$0.id,target:.chapter($0.chapter))
                            } : nil, reader:scroll) { id, visible in
                                guard let request = assistantRequest, request.id == id else { return }
                                guard visible else { assistantDidReveal(request,false); return }
                                pointer?.click()
                                selectedChapter = request.chapter
                                guidedChapter = id
                            })
                            .frame(maxWidth:.infinity)
                            .scrollBounceBehavior(.basedOnSize)
                        }
                    }.frame(width:split ? sizes.railWidth : nil,alignment:.leading)
                    ScrollView {
                        VStack(alignment:.leading,spacing:13) {
                            if !split {
                                if !subtitle.isEmpty { Text(subtitle).font(.subheadline) }
                                rail
                            }
                            content.environment(\.selectedPanoramaChapter, activeChapter)
                        }
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(.bottom,16)
                    }
                    .frame(maxWidth:.infinity)
                    .id(activeChapter)
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                    .modifier(LauncherAssistantRevealScroll(request:guiding ? nil : assistantRequest,reader:scroll,onRevealed:assistantDidReveal))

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
