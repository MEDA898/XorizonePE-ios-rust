import SwiftUI
import UniformTypeIdentifiers

@_silgen_name("voxel_transform")
func transform(_ p: UnsafePointer<CChar>, _ op:Int32, _ a:Int32, _ b:Int32, _ c:Int32) -> UnsafeMutablePointer<CChar>?
@_silgen_name("voxel_free")
func releaseText(_ p:UnsafeMutablePointer<CChar>)

func rust(_ s:String,_ op:Int32 = 0,_ a:Int = 0,_ b:Int = 0,_ c:Int = 0) -> String? {
    guard !s.utf8.contains(0), let p = s.withCString({transform($0, op, Int32(a), Int32(b), Int32(c))}) else {return nil}
    defer {releaseText(p)}
    return String(validatingUTF8:p)
}
let green = Color(red:0.604,green:0.525,blue:1.0)
let panel = Color(red:0.094,green:0.102,blue:0.133)
struct Card<Content:View>:View {
    @ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:15){content}
            .frame(maxWidth:.infinity,alignment:.leading).padding(17)
            .pixelFrame(panel)
    }
}
struct Launcher:View {
    private static let canvas = Color(red:0.051,green:0.055,blue:0.075)
    @ObservedObject var feedback = Feedback.shared
    @Environment(\.accessibilityReduceMotion) var reduce
    @AppStorage("releaseNotice.cachedJSON") private var cachedReleaseJSON = ""
    // A view can be recreated while the app process stays alive.
    @MainActor private static var didPresentReleaseThisProcess = false
    @State private var announcedRelease: ReleaseAnnouncement?
    @State private var releaseSheet: ReleaseAnnouncement?
    @AppStorage("ambientStyle") var ambientStyle: AmbientStyle = .fireflies
    @AppStorage("panoramaMotion") var panoramaEnabled = true
    @StateObject private var panorama = PanoramaMotion()
    @State private var appIsActive = false
    private var canAnimate: Bool { appIsActive && !reduce && !feedback.starting }
    private var canTilt: Bool { canAnimate && panoramaEnabled }
    @AppStorage("nick") var nick = "Player67023"
    @AppStorage("hz") var fast = false
    @AppStorage("gameRenderScale") private var renderScale: GameRenderScale = .standard
    @AppStorage("gameMemoryProfile") private var memoryProfile: GameMemoryProfile = .automatic
    @AppStorage("gameAtlasBudgetMiB") private var atlasBudget: GameAtlasBudget = .gameDefault
    @State var tap = true
    @AppStorage("opacity") var opacity = 80.0
    @AppStorage("button") var button = 100.0
    @AppStorage("stick") var stick = 100.0
    @AppStorage("peTouchProfile") private var touchProfile: TouchProfile = .horizon
    @AppStorage("peSwipeSpeed") private var swipeSpeed = 100.0
    @State private var editingLayout = false
    @State private var layoutError = ""
    @AppStorage("touchDirty") var touchDirty = false
    @AppStorage("inventoryMode") var inventoryMode = 0
    @AppStorage("touchHUD") var showTouchHUD = true
    @AppStorage("gyroEnabled") var gyroscope = false
    @State var page: Page?
    @State var available = false
    @State var message = ""
    @State var report = ""
    @AppStorage("landscapeGame") var landscape = true
    @AppStorage("hold") var hold = true
    @AppStorage("delay") var delay = 420.0
    enum Page: String, Identifiable {
        case controls = "Управление", catalog = "Дополнения", profile = "Профиль"
        case settings = "Настройки", resources = "Ресурсы игры"
        var id: String { rawValue }
        var detail: (section:String,subtitle:String,icon:String) {
            switch self {
            case .controls: return ("УПРАВЛЕНИЕ","Настрой инвентарь, кнопки и движение камеры.","gamecontroller")
            case .catalog: return ("КАТАЛОГ","Найди дополнения для своей версии игры.","square.grid.2x2")
            case .profile: return ("ИГРОК","Офлайн-профиль и вид персонажа.","person.crop.circle")
            case .settings: return ("ЛАУНЧЕР","Экран и запуск игры.","gearshape")
            case .resources: return ("ПАКЕТ РЕСУРСОВ","Подключи звуки и текстуры Java Edition.","shippingbox")
            }
        }
    }

    enum InventoryMode: Int, CaseIterable {
        case classic = 0, twoTaps, cursor, pad
        var title: String {
            switch self {case .classic:"Классика"; case .twoTaps:"2 тапа"; case .cursor:"Курсор"; case .pad:"Виртуальный пад"}
        }
        var description: String {
            switch self {
            case .classic: "Тап сразу нажимает на предмет."
            case .twoTaps: "Первый тап показывает подсказку. Второй по тому же слоту берёт предмет."
            case .cursor: "Перемещай курсор свайпом. Короткий тап нажимает там, где он стоит."
            case .pad: "Стрелки двигают курсор. A берёт или кладёт предмет; B работает как правая кнопка."
            }
        }
        var icon: String {
            switch self {case .classic:"hand.tap"; case .twoTaps:"hand.point.up.braille"; case .cursor:"cursorarrow"; case .pad:"gamecontroller"}
        }
    }
    func refresh() {
        if let text = try? String(contentsOf:Resources.docs.appendingPathComponent("options.txt"), encoding:.utf8),
           let setting = text.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("toggleCrouch:") }) {
            tap = setting == "toggleCrouch:true"
        }
        available = PersonalResources.isInstalled
        report = available ? "Java 26.3  •  Ресурсы игры загружены" : "Сначала загрузите ресурсы игры."
    }
    func save(_ op:Int) throws {
        let file=Resources.docs.appendingPathComponent(op==3 ? "options.txt":"touch-controls.txt")
        let fm=FileManager.default
        let exists=fm.fileExists(atPath:file.path)
        let old=exists ? try String(contentsOf:file,encoding:.utf8) : ""
        let new=op==3 ? rust(old,3,tap ? 1:0) : rust(old,2,Int(button),Int(opacity),Int(stick))
        guard let new else {throw Resources.Problem(detail:"Проверь параметры управления и графики")}
        guard new != old else{return}
        if exists {
            let backup=file.appendingPathExtension("bak")
            if !fm.fileExists(atPath:backup.path) {try fm.copyItem(at:file,to:backup)}
        }
        try new.write(to:file,atomically:true,encoding:.utf8)
    }
    // Keep individual in-game edits unless the classic sliders changed.
    private func flushHorizonSliders() throws {
        guard touchProfile == .horizon else { return }
        if touchDirty || !FileManager.default.fileExists(atPath: touchProfile.file(in: Resources.docs).path) {
            try save(2)
            touchDirty = false
        }
    }

    func launch() { launchGame(benchmark: false) }

    private func launchGame(benchmark: Bool) {
        refresh()
        guard available else {message=report;return}
        guard rust(nick) != nil else {message="Проверь ник в разделе «Профиль»";return}
        do {
            if !benchmark {
                try flushHorizonSliders()
                try touchProfile.prepare(in: Resources.docs, sensitivity: swipeSpeed)
            }
            let marker=Resources.docs.appendingPathComponent("voxel-frame.txt")
            if !benchmark && FileManager.default.fileExists(atPath:marker.path){try FileManager.default.removeItem(at:marker)}
            feedback.start(nick,delay:hold ? Int32(delay):0,landscape:landscape,highRefresh:fast,
                           inventoryMode:Int32(inventoryMode),showHUD:showTouchHUD,gyroscope:gyroscope,
                           renderScale:renderScale,memoryProfile:memoryProfile,atlasBudget:atlasBudget,benchmark:benchmark)
        } catch {message=error.localizedDescription}
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            VStack(spacing: 10) {
                header
                    .frame(maxWidth: 850)
                    .padding(.horizontal, wide ? 25 : 18)
                    .padding(.top, 7)
                home(wide)
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background {
                ZStack {
                    Self.canvas
                    AmbientParticles(style:ambientStyle,animate:canAnimate && page == nil,soft:true)
                }.ignoresSafeArea()
            }
            .overlay {
                if feedback.splash { splash(wide).transition(reduce ? .identity : .opacity) }
            }
            .animation(reduce ? nil : .easeOut(duration: 0.16), value: feedback.splash)
        }
        .font(.system(.body,design:.rounded,weight:.semibold)).tint(green)
        .onAppear {
            appIsActive = UIApplication.shared.applicationState == .active
            refresh()
        }
        .onChange(of:canTilt) { _, enabled in panorama.setActive(enabled) }
        .onDisappear { panorama.setActive(false) }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)){_ in
            appIsActive = true
            if !feedback.starting { refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)){_ in
            appIsActive = false
        }
        .onReceive(feedback.$problem){error in if !error.isEmpty {message=error}}
        .onChange(of:button){ _,_ in touchDirty = true }
        .onChange(of:stick){ _,_ in touchDirty = true }
        .onChange(of:opacity){ _,_ in touchDirty = true }
        .disabled(feedback.starting)
        .sheet(item:$page) { item in
            if item == .resources {
                GameResourcesView(didInstall:refresh)
            } else {
                HorizonPanel(title:item.rawValue,subtitle:item.detail.subtitle,icon:item.detail.icon,
                             section:item.detail.section,showsBanner:item != .catalog,close:{page=nil}) {
                    switch item {
                    case .controls: controls
                    case .profile: profile
                    case .catalog: Catalog()
                    case .settings: settings
                    case .resources: EmptyView()
                    }
                }
            }
        }
        .environmentObject(panorama)
        .environment(\.launcherEffectsActive,canAnimate)
        .task { await checkReleaseAnnouncement() }
        .sheet(item: $releaseSheet) { ReleaseAnnouncementSheet(release: $0) }
        .sheet(item: $feedback.benchmarkResult) { result in
            benchmarkResults(result)
        }
        .alert("Horizon PE",isPresented:Binding(get:{!message.isEmpty},set:{if !$0 {message="";feedback.problem=""}})){
            Button("OK"){message="";feedback.problem=""}
        } message:{Text(message)}
    }

    @MainActor private func checkReleaseAnnouncement() async {
#if HORIZON_CATALOG_TEST
        return
#else
        let channel = (Bundle.main.object(forInfoDictionaryKey: "HorizonReleaseChannel") as? String)?.lowercased()
        guard channel != "test", channel != "demo" else { return }
        let version = PanelLook.version
        announcedRelease = ReleaseAnnouncement.decode(Data(cachedReleaseJSON.utf8), currentVersion: version)
        let result = await ReleaseAnnouncement.fetch(currentVersion: version)
        guard !Task.isCancelled else { return }
        switch result {
        case let .available(release, json):
            cachedReleaseJSON = json
            announcedRelease = release
            guard page == nil, !feedback.starting, feedback.benchmarkResult == nil,
                  message.isEmpty, !Self.didPresentReleaseThisProcess else { return }
            Self.didPresentReleaseThisProcess = true
            releaseSheet = release
        case .absent:
            cachedReleaseJSON = ""
            announcedRelease = nil
        case .unavailable:
            break
        }
#endif
    }

    // A compact iPhone adaptation of Horizon's dark, violet-accented launcher.
    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(panel)
                if let icon = Artwork.image("Icon") {
                    Image(uiImage: icon).resizable().scaledToFill()
                }
            }.frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 10))
            Text("Horizon PE").font(.system(size: 19, weight: .semibold))
            Spacer()
            Link(destination: URL(string:"https://t.me/HorizonePE")!) {
                Image(systemName:"paperplane.fill")
                    .font(.system(size:17,weight:.semibold))
                    .foregroundStyle(Color(red:0.68,green:0.86,blue:1))
                    .frame(width:44,height:44)
                    .background(Color(red:0.13,green:0.60,blue:0.91).opacity(0.20),
                                in:RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10)
                        .strokeBorder(Color(red:0.44,green:0.72,blue:1).opacity(0.53)))
            }
            .buttonStyle(PixelPress())
            .accessibilityLabel("Telegram Horizon PE")
            .accessibilityHint("Открыть канал")
            .accessibilityIdentifier("telegram-channel")
            Button { page = .settings } label: {
                Image(systemName: "gearshape").frame(width: 44, height: 44)
                    .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(PixelPress())
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(PanelLook.stroke))
            .accessibilityLabel("Настройки")
        }.foregroundStyle(.white)
    }

    @Environment(\.dynamicTypeSize) private var launcherTypeSize
    @ScaledMetric(relativeTo: .title) private var launcherHeroScale: CGFloat = 1

    private func home(_ wide: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if wide && !launcherTypeSize.isAccessibilitySize {
                    hero(true)
                    HStack(alignment: .top, spacing: 14) {
                        playPanel
                        libraryPanel
                    }
                } else {
                    playPanel
                    libraryPanel
                    hero(false)
                }
                ReleaseNotesCard(announcement: announcedRelease)
                HStack {
                    Text("HORIZON PE")
                    Spacer()
                    Text(PanelLook.version)
                }
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.44))
                .padding(.horizontal, 2)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: 850)
            .padding(.horizontal, wide ? 25 : 18)
            .padding(.top, 4)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func hero(_ wide: Bool) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color(red: 0.22, green: 0.17, blue: 0.36), Self.canvas],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                if let art = Artwork.image("Valley") {
                    MovingPanorama(artwork: art)
                }
                AmbientParticles(style:ambientStyle,animate:canAnimate && page == nil)
                LinearGradient(stops: [.init(color: .clear, location: 0.10),
                    .init(color: .black.opacity(0.18), location: 0.36),
                    .init(color: Self.canvas.opacity(0.96), location: 1)],
                    startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 8) {
                    Text("JAVA EDITION   /   26.3")
                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                        .tracking(1.3)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(.black.opacity(0.56), in: RoundedRectangle(cornerRadius: 5))
                    Text("Horizon")
                        .font(.system(size: (wide ? 36 : 42) * min(launcherHeroScale, 1.45), weight: .heavy, design: .monospaced))
                        .tracking(-2)
                        .accessibilityAddTraits(.isHeader)
                    Text("Миры Java Edition на iPhone")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                }.padding(wide ? 20 : 23)
            }
        }
        .frame(height: (wide ? 134 : 156) * min(launcherHeroScale, 2))
        .pixelFrame(edge: green.opacity(0.34))
    }

    private var playPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "square.3.layers.3d")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(green)
                    .frame(width: 42, height: 42)
                    .background(green.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Java 26.3").font(.headline)
                    Text(available ? "Ресурсы игры загружены" : "Сначала загрузите ресурсы игры")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if available {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                        .accessibilityLabel("Ресурсы готовы")
                }
            }
            if !available {
                Button { page = .resources } label: {
                    launcherAction("Установить ресурсы", icon: "square.and.arrow.down", primary: true)
                }
                .buttonStyle(PixelPress())
                .accessibilityIdentifier("resources")
                .accessibilityHint("Загрузить пакет или выбрать ZIP")
            }
            Button(action: launch) {
                launcherAction(feedback.starting ? "Запуск…" : "Играть", icon: "play.fill", primary: available)
            }
            .buttonStyle(PixelPress())
            .disabled(!available)
            .accessibilityIdentifier("play")
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .pixelFrame(panel, edge: green.opacity(0.28))
    }

    private func launcherAction(_ title: String, icon: String, primary: Bool) -> some View {
        HStack(spacing: 10) {
            Label(title, systemImage: icon)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if primary {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .font(.headline.weight(.bold))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: primary ? 54 : 44, alignment: .leading)
        .pixelFrame(primary ? green : Color.gray.opacity(0.25), edge: .white.opacity(0.20))
        .foregroundStyle(primary ? Self.canvas : Color.white.opacity(0.62))
        .contentShape(Rectangle())
    }

    private var libraryPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("БИБЛИОТЕКА")
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .tracking(1.45).foregroundStyle(PanelLook.dim)
                .accessibilityAddTraits(.isHeader)
            if available {
                Button { page = .resources } label: {
                    utilityRow("Ресурсы игры", "Пакет установлен", "shippingbox")
                }.buttonStyle(PixelPress()).accessibilityIdentifier("resources")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    utilityTile(.catalog, "square.grid.2x2")
                    utilityTile(.controls, "gamecontroller")
                    utilityTile(.profile, "person.crop.circle")
                }
                VStack(spacing: 6) {
                    utilityLink(.catalog, "square.grid.2x2")
                    utilityLink(.controls, "gamecontroller")
                    utilityLink(.profile, "person.crop.circle")
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func utilityRow(_ title: String, _ detail: String, _ icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(green)
                .frame(width: 38, height: 38)
                .background(green.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(PanelLook.dim) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(PanelLook.dim)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 52)
        .pixelFrame(panel).contentShape(Rectangle())
    }

    private func utilityLink(_ item: Page, _ icon: String) -> some View {
        Button { page = item } label: { utilityRow(item.rawValue, "", icon) }
            .buttonStyle(PixelPress())
    }

    private func utilityTile(_ item: Page, _ icon: String) -> some View {
        Button { page = item } label: {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.body).foregroundStyle(green)
                    .accessibilityHidden(true)
                Text(item.rawValue).font(.caption.weight(.semibold))
                    .fixedSize(horizontal: true, vertical: true)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 65)
            .pixelFrame(panel).contentShape(Rectangle())
        }.buttonStyle(PixelPress())
    }

    private func splash(_ wide:Bool) -> some View {
        ZStack(alignment:.bottomLeading) {
            Color(red:0.014,green:0.034,blue:0.113).ignoresSafeArea()
            if let backdrop = Artwork.image(wide ? "SplashLandscape" : "SplashPortrait") {
                Image(uiImage: backdrop)
                    .resizable().interpolation(.none).scaledToFit()
                    .frame(maxWidth:.infinity,maxHeight:.infinity).ignoresSafeArea()
            } else {
                VStack(spacing: 8) {
                    Text("HORIZON PE").font(.system(.largeTitle, design: .monospaced).weight(.heavy))
                    Text("Запуск игры…").font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            VStack(alignment:.leading,spacing:3) {
                PixelTrack(loading: true).padding(.bottom, 4)
                ForEach(Array(feedback.lines.suffix(wide ? 3 : 5).enumerated()),id:\.offset) { _,line in
                    Text(verbatim:line).lineLimit(1).truncationMode(.middle)
                }
            }.font(.system(size:wide ? 12 : 13,design:.monospaced))
                .foregroundStyle(.white).padding(10).frame(maxWidth:.infinity,alignment:.leading)
                .background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:10))
                .padding(.horizontal,16).padding(.bottom,5)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    func slider(_ label:String,_ value:Binding<Double>,_ range:ClosedRange<Double>)->some View {
        VStack{HStack{Text(label);Spacer();Text("\(Int(value.wrappedValue)) %").foregroundStyle(green)}
            Slider(value:value,in:range,step:5)}
    }
    @ViewBuilder var controls:some View {
        Card {
            PanelHeading(title:"Камера и раскладка",icon:"move.3d")
            Text("\(touchProfile.rawValue) · Сенса \(swipeSpeed.formatted()) %")
                .font(.subheadline).foregroundStyle(PanelLook.dim)
            Button {
                do {
                    try flushHorizonSliders()
                    layoutError = ""
                    editingLayout = true
                } catch { layoutError = error.localizedDescription }
            } label: {
                Label("Редактор HUD",systemImage:"slider.horizontal.3")
            }.buttonStyle(.borderedProminent)
            .fullScreenCover(isPresented:$editingLayout) {
                TouchEditor(finish: { _ in editingLayout = false })
            }
            if !layoutError.isEmpty { Text(layoutError).foregroundStyle(.red) }
        }
        Card {
            PanelHeading(title:"Управление в инвентаре",icon:"square.grid.3x3")
            Text((InventoryMode(rawValue:inventoryMode) ?? .classic).description)
                .font(.subheadline).foregroundStyle(PanelLook.dim)
            LazyVGrid(columns:[GridItem(.flexible(),spacing:8),GridItem(.flexible(),spacing:8)],spacing:8) {
                ForEach([InventoryMode.twoTaps,.classic,.cursor,.pad],id:\.rawValue) { mode in
                    Button { inventoryMode=mode.rawValue } label:{
                        PanelOption(title:mode.title,subtitle:"",icon:mode.icon,
                                    selected:inventoryMode==mode.rawValue,compact:true)
                    }.buttonStyle(.plain)
                }
            }
            Text("Выбор сохранится и применится при следующем запуске игры.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"Экран и камера",icon:"viewfinder")
            Toggle("Наэкранные кнопки HUD",isOn:$showTouchHUD)
            Text("Скрывает джойстик и кнопки действий. Хотбар и Esc остаются доступны.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            Divider()
            Toggle("Гироскоп",isOn:$gyroscope).disabled(!MotionInput.shared.available)
            Text(MotionInput.shared.available ? "Камера реагирует на повороты телефона только в мире."
                 : "На этом устройстве гироскоп недоступен.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"Сенсорные кнопки",icon:"hand.tap.fill")
            if touchProfile == .horizon {
                DisclosureGroup("Быстрая настройка Horizon") {
                    Text("Меняет прыжок, приседание, инвентарь и джойстик.")
                        .font(.footnote).foregroundStyle(PanelLook.dim)
                    slider("Размер кнопок",$button,50...250)
                    slider("Джойстик",$stick,50...250)
                    slider("Непрозрачность",$opacity,20...100)
                }
            }
            Toggle("Ломание удержанием",isOn:$hold)
            if hold {
                Text("Задержка • \(Int(delay)) мс")
                Slider(value:$delay,in:150...1200,step:10)
            }
        }
        Card {
            PanelHeading(title:"Режим приседания",icon:"figure.walk")
            Picker("Sneak",selection:Binding(get:{ tap },set:{ value in
                let old = tap
                tap = value
                do { try save(3) } catch { tap = old; message = error.localizedDescription }
            })) { Text("Удержание").tag(false); Text("Нажатие").tag(true) }.pickerStyle(.segmented)
            Text("Другие параметры графики меняются в меню игры.").font(.footnote).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder var settings:some View {
        settingsCaption("ИГРА", icon: "gamecontroller")
        Card {
            PanelHeading(title:"Ориентация игры",icon:"iphone.gen3.landscape")
            Picker("Ориентация игры",selection:$landscape) {
                Text("Горизонтальная").tag(true)
                Text("Как на iPhone").tag(false)
            }.pickerStyle(.menu)
            Text("Определяет, повернётся ли экран сразу после «Играть».")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"Масштаб рендера",icon:"viewfinder")
            Picker("Масштаб рендера",selection:$renderScale) {
                ForEach(GameRenderScale.allCases,id:\.self) { preset in
                    Text(preset.title).tag(preset)
                }
            }.pickerStyle(.menu)
            Text("75% — по умолчанию. 100% — полное разрешение. Меняется только разрешение окна игры, не лаунчера. Применяется при следующем запуске игры.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"Память игры",icon:"memorychip")
            Picker("Память атласа текстур",selection:$atlasBudget) {
                ForEach(GameAtlasBudget.allCases,id:\.self) { preset in
                    Text(preset.title).tag(preset)
                }
            }.pickerStyle(.menu)
            Text(atlasBudget.detail)
                .font(.footnote).foregroundStyle(PanelLook.dim)
            Text("Меньший бюджет может снизить чёткость крупных текстур. Это не лимит всей памяти игры. Применяется при следующем запуске.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"Кэш звуков",icon:"speaker.wave.2")
            Picker("Лимит кэша звуков",selection:$memoryProfile) {
                ForEach(GameMemoryProfile.allCases,id:\.self) { preset in
                    Text(preset.title).tag(preset)
                }
            }.pickerStyle(.menu)
            let budget = memoryProfile.audioCacheMiB(physicalBytes:ProcessInfo.processInfo.physicalMemory)
            Text("Декодированные звуки: до \(budget) МБ. При меньшем лимите звуки чаще загружаются заново. Применяется при следующем запуске игры.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"Плавность",icon:"speedometer")
            Toggle("ProMotion 120 Hz",isOn:$fast)
            Text("Лимит \(fast ? 120:60) FPS. Фактическая частота зависит от устройства и мира.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        settingsCaption("ДИАГНОСТИКА", icon: "gauge.with.dots.needle.67percent")
        Card {
            PanelHeading(title:"Бенчмарк",icon:"gauge.with.dots.needle.67percent")
            Text("Одинаковый полёт от точки появления: 12 секунд после прогрева. Временный мир без модов; твои сохранения не затрагиваются.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            Button { launchGame(benchmark: true) } label: {
                Label("Запустить бенчмарк", systemImage: "play.fill").frame(minHeight: 44)
            }.buttonStyle(.borderedProminent).disabled(!available).accessibilityIdentifier("benchmark.start")
            if !available {
                Text("Для бенчмарка сначала установи ресурсы игры.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            }
        }
        settingsCaption("ЛАУНЧЕР", icon: "sparkles")
        Card {
            PanelHeading(title:"Оформление",icon:"paintpalette")
            AmbientStylePicker(selection:$ambientStyle)
            Toggle("Движение панорам",isOn:$panoramaEnabled)
            Text(reduce ? "Анимация приостановлена: включено «Уменьшение движения»." :
                 "Частицы и наклон панорам действуют только в лаунчере.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"О приложении",icon:"info.circle")
            Link("Horizon PE  •  \(PanelLook.version)",
                 destination:URL(string:"https://github.com/MEDA898/XorizonePE-ios-rust")!)
            Text("Альфа-релиз").font(.caption).foregroundStyle(PanelLook.dim)
        }
    }
    private func settingsCaption(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(.caption, design: .monospaced).weight(.semibold))
            .tracking(0.9)
            .foregroundStyle(green)
            .padding(.top, 5)
            .accessibilityAddTraits(.isHeader)
    }

    private func benchmarkResults(_ result: GameBenchmarkResult) -> some View {
        NavigationStack {
            List {
                Section("Тестовый полёт") {
                    LabeledContent("Кадров", value: String(result.frame.frames))
                    LabeledContent("Время замера", value: String(format:"%.1f с", result.frame.seconds))
                    LabeledContent("Средний FPS", value: String(format:"%.1f", result.frame.avg_fps))
                    LabeledContent("FPS у 1% самых медленных кадров", value: String(format:"%.1f", result.frame.low_1pct_fps))
                    LabeledContent("Время кадра · P99", value: String(format:"%.1f мс", result.frame.p99_ms))
                    LabeledContent("Самый долгий кадр", value: String(format:"%.1f мс", result.frame.max_ms))
                }
                Section("Условия замера") {
                    LabeledContent("Дальность отрисовки", value: "\(result.renderDistance) чанков")
                    LabeledContent("Дальность симуляции", value: "\(result.simulationDistance) чанков")
                    LabeledContent("Настройка масштаба рендера", value: "\(result.renderScale)%")
                }
                Section("Тепловое состояние iOS") {
                    LabeledContent("До старта", value: result.thermalStart)
                    LabeledContent("После полёта", value: result.thermalEnd)
                    Text("Это оценка iOS, а не температура в градусах.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Результаты")
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button("Готово") { feedback.benchmarkResult = nil }
            }}
            .accessibilityIdentifier("benchmark.results")
        }
    }

    @ViewBuilder var profile:some View {
        Card {
            PanelHeading(title:"Офлайн-профиль",icon:"person.text.rectangle")
            Text("Имя игрока").font(.subheadline.weight(.semibold))
            TextField("Player67023",text:$nick)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .textFieldStyle(.roundedBorder).foregroundStyle(green)
                .frame(minHeight: 44)
                .accessibilityLabel("Имя игрока")
            Text(rust(nick) ?? "3–24 символа • A–Z, a–z, 0–9 и _").font(.caption.monospaced()).textSelection(.enabled)
            Text("Ник передаётся в Horizon при запуске. Офлайн-UUID зависит от имени.").font(.footnote).foregroundStyle(.secondary)
        }
        PlayerSkinPanel()
    }
}
