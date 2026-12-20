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
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @Environment(\.dynamicTypeSize) private var type
    @ObservedObject var feedback = Feedback.shared
    @Environment(\.accessibilityReduceMotion) var reduce
    @AppStorage("releaseNotice.cachedJSON") private var cachedReleaseJSON = ""
    // A view can be recreated while the app process stays alive.
    @MainActor private static var didPresentReleaseThisProcess = false
    @State private var announcedRelease: ReleaseAnnouncement?
    @State private var releaseSheet: ReleaseAnnouncement?
    @AppStorage("ambientStyle") private var ambientStylePreference = ""
    private var ambientStyle: AmbientStyle {
        AmbientStyle(rawValue:ambientStylePreference) ?? (look == .panorama ? .sakura : .fireflies)
    }
    @AppStorage("panoramaMotion") var panoramaEnabled = true
    @StateObject private var panorama = PanoramaMotion()
    @StateObject private var chatModel = LauncherChatModel()
    @State private var appIsActive = false
    private var canAnimate: Bool { appIsActive && !reduce && !launchBusy }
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
    @AppStorage("gyroInvertHorizontal") private var gyroInvertHorizontal = false
    @AppStorage("gyroInvertVertical") private var gyroInvertVertical = false
    @AppStorage(GyroTuning.horizontalKey) private var gyroHorizontal = 100.0
    @AppStorage(GyroTuning.verticalKey) private var gyroVertical = 100.0
    @AppStorage(GyroTuning.deadzoneKey) private var gyroDeadzone = GyroTuning.defaultDeadzone
    @AppStorage(GyroTuning.smoothingKey) private var gyroSmoothing = 0.0
    @State var page: Page?
    @State private var nextLook: LauncherLook?
    @State private var classicChatOpen = false
    @State private var chatFull = false
    @State private var showingChatAdmin = false
    @State private var assistantOpenChat = false
    @State private var assistantOpenChatAfterClosing = false
    @State private var assistantChatRequest: UUID?
    @State private var assistantDMRequest: LauncherAssistantDMRequest?
    @State private var assistantControlRequest: LauncherAssistantControlRequest?
    @State private var assistantControlAction: LauncherAssistantAction?
    @State private var assistantControlHighlight: LauncherAssistantControl?
    @AppStorage("launcherAssistant.enabled") private var assistantEnabled = false
    @AppStorage("hpe.releaseTelemetry.consent") private var releaseTelemetryConsent = false
    private var releaseTelemetryAvailable: Bool {
        PanelLook.isRelease && (Bundle.main.object(forInfoDictionaryKey:"HorizonReleaseTelemetryEnabled") as? Bool == true)
    }

    // In compact height the settings sheet owns the screen. Hand orientation
    // back to the launcher before requesting geometry for the chosen theme.
    private var lookSelection: Binding<LauncherLook> {
        Binding(get: { nextLook ?? look }, set: { choice in
            guard choice != look else { return }
            nextLook = choice
            page = nil
        })
    }

    private func panelClosed() {
        assistantControlRequest = nil
        assistantControlAction = nil
        assistantControlHighlight = nil
        assistantDMRequest = nil
        if assistantOpenChatAfterClosing {
            assistantOpenChatAfterClosing = false
            if assistantEnabled { assistantOpenChat = true }
        }
        if let choice = nextLook {
            nextLook = nil
            look = choice
        }
        // UIKit may still be tearing down a full-screen presentation here.
        DispatchQueue.main.async { applyLauncherOrientation() }
    }

    @State var available = false
    @State var message = ""
    @State var report = ""
    @AppStorage("landscapeGame") var landscape = true
    @AppStorage("hold") var hold = true
    @AppStorage("delay") var delay = 420.0
    enum Page: String, Identifiable {
        case controls = "Управление", catalog = "Дополнения", profile = "Профиль"
        case settings = "Настройки", resources = "Ресурсы игры", news = "Что нового"
        case assistant = "Помощник", assistantDM = "Личные сообщения"
        var id: String { rawValue }
        var detail: (section:String,subtitle:String,icon:String) {
            switch self {
            case .controls: return ("УПРАВЛЕНИЕ","Настрой инвентарь, кнопки и движение камеры.","gamecontroller")
            case .catalog: return ("КАТАЛОГ","Найди дополнения для своей версии игры.","square.grid.2x2")
            case .profile: return ("ИГРОК","Офлайн-профиль и вид персонажа.","person.crop.circle")
            case .news: return ("HORIZON PE","Версия " + PanelLook.version,"info.circle")
            case .settings: return ("ЛАУНЧЕР","Экран и запуск игры.","gearshape")
            case .assistant: return ("ЛАУНЧЕР","Справка и команды для Horizon PE.","sparkles")
            case .assistantDM: return ("ЧАТ","Переписка с игроком.","bubble.left.and.bubble.right")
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

    #if HPE_NATIVE_LEGACY
    @ObservedObject private var legacy = LegacySelection.shared
    @State private var legacyRoute: LegacyPlayRoute?
    @State private var pendingLegacyLaunch: LegacyLaunchRequest?
    private struct LegacyLaunchRequest {
        let id = UUID()
        let pack: LabResourcePack
    }
    private var legacyPreparing: Bool { pendingLegacyLaunch != nil }
    private var legacySelected: Bool { !PanelLook.isRelease && legacy.selected }
    private var legacyReady: Bool { legacy.canPlay }
    #else
    private var legacySelected: Bool { false }
    private var legacyReady: Bool { false }
    private var legacyPreparing: Bool { false }
    #endif
    private var launchBusy: Bool { feedback.starting || legacyPreparing }
    private var launchOverlay: Bool { feedback.splash || legacyPreparing }
    private var readyForPlay: Bool { legacySelected ? legacyReady : available }

    func launch() {
        #if HPE_NATIVE_LEGACY
        if legacySelected {
            guard legacy.canPlay, let pack = legacy.pack else {
                message = "Нужно загрузить ресурсы 1.12.2."
                return
            }
            guard legacyRoute == nil, !launchBusy else { return }
            message = ""
            pendingLegacyLaunch = LegacyLaunchRequest(pack:pack)
            return
        }
        #endif
        launchGame(benchmark: false)
    }

    #if HPE_NATIVE_LEGACY
    @MainActor private func finishLegacyLaunch(_ request: LegacyLaunchRequest) async {
        let pack=request.pack
        // Use the existing launcher splash for at least the same first-frame
        // interval as the native client, including time spent decoding assets.
        let earliestMenu = ContinuousClock.now.advanced(by: .milliseconds(550))
        orientForHorizonSolo(landscape: landscape)
        let preparation = Task.detached(priority:.userInitiated) {
            try Task.checkCancellation()
            #if HPE_LEGACY_NATIVE_COPY
            let effectivePack: LabResourcePack
            if let overlay = try LegacyTextureAddons.activeTextureOverlayURL() {
                effectivePack = try LabResourcePack.load(LegacySelection.textureOverlayBaseArchive,textureOverlay:overlay)
            } else {
                effectivePack = pack
            }
            return try LegacyPlayRoute.play(root:.applicationSupportDirectory,pack:effectivePack)
            #else
            return try LegacyPlayRoute.play(root:.applicationSupportDirectory,pack:pack)
            #endif
        }
        defer {
            if pendingLegacyLaunch?.id == request.id {
                pendingLegacyLaunch=nil
                if legacyRoute == nil { applyLauncherOrientation() }
            }
        }
        do {
            let route = try await withTaskCancellationHandler {
                try await preparation.value
            } onCancel: { preparation.cancel() }
            try await Task.sleep(until: earliestMenu, clock: .continuous)
            try Task.checkCancellation()
            guard pendingLegacyLaunch?.id == request.id else { return }
            legacyRoute=route
        } catch is CancellationError {
            // The launcher went away; do not present a stale menu.
        } catch {
            guard pendingLegacyLaunch?.id == request.id else { return }
            message="Не удалось открыть главное меню 1.12.2. " + error.localizedDescription
        }
    }
    #endif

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
                           invertHorizontal:gyroInvertHorizontal,invertVertical:gyroInvertVertical,
                           renderScale:renderScale,memoryProfile:memoryProfile,atlasBudget:atlasBudget,benchmark:benchmark)
        } catch {message=error.localizedDescription}
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            Group {
                if look == .panorama {
                    PanoramaHome(nick:$nick,chatModel:chatModel,validateNick:{ rust($0) },currentPage:page,ready:readyForPlay,starting:launchBusy,
                                 loading:launchOverlay,particles:ambientStyle,animate:canAnimate && page == nil,
                                 chatForeground:appIsActive && !launchBusy,
                                 updatePostURL:announcedRelease?.postURL,openChatAdmin:chatModel.canModerate ? { showingChatAdmin=true } : nil,
                                 open:{ page = $0 },play:launch,legacySelected:legacySelected,
                                 assistantChatRequest:assistantChatRequest)
                } else {
                    classicLauncher(wide)
                }
            }
            .animation(reduce ? nil : .easeOut(duration:0.18),value:look)
            .overlay {
                if launchOverlay {
                    Group {
                        if look == .panorama { PanoramaLoading(legacy:legacyPreparing) }
                        else { splash(wide,legacy:legacyPreparing) }
                    }
                    .transition(reduce ? .identity : .opacity)
                    #if HPE_NATIVE_LEGACY
                    .task(id:pendingLegacyLaunch?.id) {
                        if let request=pendingLegacyLaunch { await finishLegacyLaunch(request) }
                    }
                    #endif
                }
            }
            .animation(reduce ? nil : .easeOut(duration: 0.16), value: launchOverlay)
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
            if !feedback.starting {
                refresh()
                applyLauncherOrientation()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)){_ in
            appIsActive = false
        }
        .onReceive(feedback.$problem){error in if !error.isEmpty {message=error}}
        .onChange(of:button){ _,_ in touchDirty = true }
        .onChange(of:stick){ _,_ in touchDirty = true }
        .onChange(of:opacity){ _,_ in touchDirty = true }
        .disabled(launchBusy)
        #if HPE_NATIVE_LEGACY
        .fullScreenCover(item: $legacyRoute, onDismiss: panelClosed) { route in
            LabMenu(route: route).interactiveDismissDisabled()
        }
        #endif
        .sheet(item:$page, onDismiss:panelClosed) { item in
            if item == .resources {
                GameResourcesView(didInstall:refresh)
            } else if look == .panorama && item == .catalog {
                Catalog(legacyMode:legacySelected)
            } else {
                if item == .settings && look == .panorama {
                    WallpaperImportHost { decoding, issue, importing in
                        launcherPanel(item,decoding:decoding,wallpaperIssue:issue,
                                      chooseWallpaper:{ importing.wrappedValue = true })
                    }
                } else {
                    launcherPanel(item)
                }
            }
        }
        .environmentObject(panorama)
        .environment(\.launcherEffectsActive,canAnimate)
        .task(id:appIsActive && page == nil && !launchBusy && chatModel.signedIn) {
            if appIsActive && page == nil && !launchBusy && chatModel.signedIn {
                await chatModel.keepHomeIdentityFresh()
            }
        }
        .overlay(alignment:.topTrailing) {
            if appIsActive && page == nil && !launchBusy && chatModel.signedIn
                && chatModel.profile != nil && !chatModel.chatBlocked {
                ChatSocialBanner(model:chatModel).padding(.top,52)
            }
        }
        .accessibilityHidden(showingChatAdmin && chatModel.canModerate)
        .allowsHitTesting(!showingChatAdmin || !chatModel.canModerate)
        .overlay {
            if showingChatAdmin && chatModel.canModerate {
                LauncherChatAdminWindow(model:chatModel,close:{ showingChatAdmin=false },active:appIsActive)
            }
        }
        .overlay {
            if page == nil && !launchBusy && !showingChatAdmin {
                LauncherAssistantOverlay(openSettings:{ page = .assistant },
                                         perform:performLauncherAssistantAction,
                                         externalOpenChat:$assistantOpenChat,
                                         notice:{ message=$0 },
                                         resolve:LauncherAssistantCloud.resolve)
            }
        }
        .onChange(of:chatModel.canModerate) { _,allowed in
            if !allowed { showingChatAdmin=false }
        }
        #if HPE_NATIVE_LEGACY
        .task { if !PanelLook.isRelease { legacy.restoreOnce() } }
        #endif
        .task(id:appIsActive && releaseTelemetryAvailable && releaseTelemetryConsent) {
            if appIsActive && releaseTelemetryAvailable && releaseTelemetryConsent {
                await ReleaseInstallReporter.shared.recordLaunchAndFlush()
            }
        }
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
            guard page == nil, !launchBusy, feedback.benchmarkResult == nil,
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

    @MainActor private func performLauncherAssistantAction(_ action: LauncherAssistantAction) async -> String {
        guard assistantEnabled, appIsActive, !launchBusy else { return "Сейчас лаунчер недоступен." }
        switch action {
        case .open(let section):
            switch section {
            case .settings, .graphics: page = .settings
            case .controls: page = .controls
            case .resources: page = .resources
            case .catalog: page = .catalog
            case .chat:
                guard chatModel.configured else { return "Чат не настроен в этой сборке." }
                if look == .panorama { assistantChatRequest = UUID() }
                else { classicChatOpen = true }
            case .admin:
                guard chatModel.canModerate else { return "Нет доступа к админ-панели." }
                showingChatAdmin = true
            case .adminBlocks:
                guard chatModel.canModerate, chatModel.allows(.blocked) else { return "Нет доступа к списку блокировок." }
                showingChatAdmin = true
            }
            return ""
        case .gyroEnabled:
            guard MotionInput.shared.available else { return "На этом устройстве гироскоп недоступен." }
            beginLauncherAssistantControl(.gyroEnabled, action:action, chapter:.hudControls, page:.controls)
        case .deadzone(let value):
            guard MotionInput.shared.available && gyroscope else { return "Сначала включи гироскоп." }
            guard value.isFinite && (0...0.08).contains(value) else { return "Значение вне диапазона мёртвой зоны." }
            beginLauncherAssistantControl(.deadzone, action:action, chapter:.hudControls, page:.controls)
        case .renderScale(let value):
            guard GameRenderScale(rawValue:value) != nil else { return "Этот масштаб рендера недоступен." }
            beginLauncherAssistantControl(.renderScale, action:action, chapter:.display, page:.settings)
        case .directMessage(let nickname,let body):
            guard chatModel.signedIn, !chatModel.chatBlocked else { return "Для личных сообщений нужен доступ к чату." }
            assistantDMRequest = LauncherAssistantDMRequest(nickname:nickname,draft:body)
            page = .assistantDM
        case .adminBlock, .adminUnblock:
            guard chatModel.canModerate else { return "Нет доступа к модерации." }
            return "Для блокировки или разблокировки открой админ-панель и выбери игрока вручную."
        }
        return ""
    }

    private func beginLauncherAssistantControl(_ control: LauncherAssistantControl,
                                               action: LauncherAssistantAction,
                                               chapter: PanelChapter, page target: Page) {
        assistantControlHighlight = nil
        assistantControlAction = action
        assistantControlRequest = LauncherAssistantControlRequest(control:control,chapter:chapter)
        page = target
    }

    @MainActor private func finishLauncherAssistantControl(_ request: LauncherAssistantControlRequest, _ revealed: Bool) {
        guard assistantControlRequest?.id == request.id, let action=assistantControlAction else { return }
        assistantControlAction = nil
        assistantControlRequest = nil
        guard revealed, assistantEnabled, appIsActive, !launchBusy else {
            if page != nil { message = "Не удалось показать нужную настройку. Ничего не изменилось." }
            return
        }
        assistantControlHighlight = request.control
        withAnimation(reduce ? nil : .easeInOut(duration:0.22)) {
            switch action {
            case .gyroEnabled(let enabled) where request.control == .gyroEnabled && MotionInput.shared.available:
                gyroscope = enabled
            case .deadzone(let value) where request.control == .deadzone && gyroscope && value.isFinite && (0...0.08).contains(value):
                gyroDeadzone = value
            case .renderScale(let percent) where request.control == .renderScale:
                if let scale = GameRenderScale(rawValue:percent) { renderScale = scale }
            default: break
            }
        }
    }

    private func classicLauncher(_ wide: Bool) -> some View {
        GeometryReader { geometry in
            VStack(spacing:10) {
                header
                    .frame(maxWidth:850)
                    .padding(.horizontal,wide ? 25 : 18)
                    .padding(.top,7)
                home(wide)
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .opacity(chatFull && classicChatOpen ? 0 : 1)
            .animation(reduce ? nil : .easeInOut(duration:LauncherChatMotion.duration),
                       value:chatFull && classicChatOpen)
            .allowsHitTesting(!chatFull)
            .accessibilityHidden(chatFull)
            .overlay {
                if page == nil && !launchOverlay {
                    LauncherChatWindow(look:.classic,presented:classicChatOpen,close:toggleClassicChat,model:chatModel,
                                       size:geometry.size,safeInsets:geometry.safeAreaInsets,top:60,bottom:geometry.size.height-20,full:$chatFull)
                }
            }
        }
        .background {
            ZStack {
                Self.canvas
                AmbientParticles(style:ambientStyle,animate:canAnimate && page == nil,soft:true,vivid:true)
            }.ignoresSafeArea()
        }
        .task(id:classicFeedKey) {
            if classicFeedKey != nil { await chatModel.readWhileOpen() }
        }
        .onChange(of:page) { _, next in if next != nil { classicChatOpen=false; chatFull=false } }
        .onChange(of:launchOverlay) { _, next in if next { classicChatOpen=false; chatFull=false } }
    }

    private var classicFeedKey: Bool? {
        guard classicChatOpen, appIsActive, page == nil, !launchOverlay,
              !launchBusy, chatModel.configured else { return nil }
        return chatModel.signedIn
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
            LauncherChatAdminButton(model:chatModel) { showingChatAdmin=true }
            if let release = announcedRelease {
                Link(destination:release.postURL) {
                    Image(systemName:"arrow.down.circle.fill")
                        .frame(width:44,height:44)
                        .background(.white.opacity(0.065),in:RoundedRectangle(cornerRadius:10))
                }
                .buttonStyle(PixelPress())
                .accessibilityLabel("Доступно обновление")
                .accessibilityHint("Открыть пост о релизе")
                .accessibilityIdentifier("launcher-release-update")
            }
            Button(action:toggleClassicChat) {
                Image(systemName:classicChatOpen ? "chevron.up" : "bubble.left.and.bubble.right")
                    .frame(width:44,height:44)
                    .background(.white.opacity(0.065),in:RoundedRectangle(cornerRadius:10))
            }.buttonStyle(PixelPress())
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(PanelLook.stroke))
            .accessibilityLabel(classicChatOpen ? "Свернуть чат" : "Открыть общий чат")
            .accessibilityIdentifier("launcher-chat-toggle")
            Button { page = .settings } label: {
                Image(systemName: "gearshape").frame(width: 44, height: 44)
                    .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(PixelPress())
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(PanelLook.stroke))
            .accessibilityLabel("Настройки")
        }.foregroundStyle(.white)
    }

    private func home(_ wide: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero(wide)
                if wide {
                    HStack(alignment: .top, spacing: 14) {
                        VStack(spacing: 10) {
                            playPanel
                            ReleaseNotesCard(announcement: announcedRelease)
                        }.frame(maxWidth:.infinity)
                        libraryPanel
                    }
                } else {
                    playPanel
                    libraryPanel
                    ReleaseNotesCard(announcement: announcedRelease)
                }
                Button { page = .assistant } label: {
                    Label("Помощник",systemImage:"sparkles")
                        .frame(maxWidth:.infinity,minHeight:44)
                }.launcherAction(look)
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

    private func toggleClassicChat() {
        classicChatOpen.toggle()
    }

    private func hero(_ wide: Bool) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color(red: 0.22, green: 0.17, blue: 0.36), Self.canvas],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                if let art = Artwork.image("Valley") {
                    MovingPanorama(artwork: art)
                }
                LinearGradient(stops: [.init(color: .clear, location: 0.10),
                    .init(color: .black.opacity(0.18), location: 0.36),
                    .init(color: Self.canvas.opacity(0.96), location: 1)],
                    startPoint: .top, endPoint: .bottom)
                AmbientParticles(style:ambientStyle,animate:canAnimate && page == nil,vivid:true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("JAVA EDITION   /   26.3")
                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                        .tracking(1.3)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(.black.opacity(0.56), in: RoundedRectangle(cornerRadius: 5))
                    Text("Horizon")
                        .font(.system(size: wide ? 38 : 48, weight: .heavy, design: .monospaced))
                        .tracking(-2)
                        .accessibilityAddTraits(.isHeader)
                    Text("Миры Java Edition на iPhone")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                }.padding(wide ? 20 : 23)
            }
        }
        .frame(height: wide ? 146 : 206)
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
                    Text(legacySelected ? "1.12.2 Rust" : "Java 26.3").font(.headline)
                    Text(legacySelected ? (legacyReady ? "Ресурсы игры загружены" : "Нужно загрузить") :
                         (readyForPlay ? "Ресурсы игры загружены" : "Сначала загрузите ресурсы игры"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if readyForPlay {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                        .accessibilityLabel("Ресурсы готовы")
                }
            }
            Button(action: launch) {
                HStack {
                    Label(launchBusy ? "Запуск…" : "Играть", systemImage: "play.fill")
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold))
                }
                .font(.system(.headline, weight: .bold))
                .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 56)
                .pixelFrame(readyForPlay ? green : Color.gray.opacity(0.35), edge: .white.opacity(0.28))
                .foregroundStyle(readyForPlay ? Self.canvas : Color.white.opacity(0.62))
            }.buttonStyle(PixelPress())
             .disabled(!readyForPlay)
             .accessibilityIdentifier("play")
            if !readyForPlay {
                Button { page = .resources } label: {
                    Label("Открыть ресурсы игры", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }.buttonStyle(PixelPress()).foregroundStyle(green)
            }
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .pixelFrame(panel, edge: green.opacity(0.28))
    }

    private var libraryPanel: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("БИБЛИОТЕКА")
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .tracking(1.45).foregroundStyle(.secondary)
                .padding(.horizontal, 4).padding(.bottom, 4)
            Button { page = .resources } label: {
                utilityRow("Ресурсы игры", "Импорт или загрузка ZIP", "shippingbox")
            }.buttonStyle(PixelPress()).accessibilityIdentifier("resources")
            HStack(spacing: 8) {
                utilityTile(.profile, "person.crop.circle")
                utilityTile(.controls, "gamecontroller")
                utilityTile(.catalog, "square.grid.2x2")
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func utilityRow(_ title: String, _ detail: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(green)
                .frame(width: 38, height: 38)
                .background(green.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).frame(minHeight: 62)
        .pixelFrame(panel).contentShape(Rectangle())
    }

    private func utilityTile(_ item: Page, _ icon: String) -> some View {
        Button { page = item } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20, weight: .regular)).foregroundStyle(green)
                Text(item.rawValue).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 67)
            .pixelFrame(panel).contentShape(Rectangle())
        }.buttonStyle(PixelPress())
    }

    private func splash(_ wide:Bool,legacy:Bool = false) -> some View {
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
                if legacy {
                    Text("Подготовка главного меню…")
                    Text("Horizon PE  ·  1.12.2 Rust")
                } else {
                    ForEach(Array(feedback.lines.suffix(wide ? 3 : 5).enumerated()),id:\.offset) { _,line in
                        Text(verbatim:line).lineLimit(1).truncationMode(.middle)
                    }
                }
            }.font(.system(size:wide ? 12 : 13,design:.monospaced))
                .foregroundStyle(.white).padding(10).frame(maxWidth:.infinity,alignment:.leading)
                .background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:10))
                .padding(.horizontal,16).padding(.bottom,5)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    func slider(_ label:String,_ value:Binding<Double>,_ range:ClosedRange<Double>,step:Double = 5)->some View {
        VStack{HStack{Text(label);Spacer();Text("\(Int(value.wrappedValue)) %").foregroundStyle(look == .panorama ? Lagoon.ice : green)}
            Slider(value:value,in:range,step:step)}
    }
    private var layoutCard: some View {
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
            }.launcherAction(look,primary:true)
            .fullScreenCover(isPresented:$editingLayout) {
                TouchEditor(finish: { _ in editingLayout = false })
            }
            if !layoutError.isEmpty { Text(layoutError).foregroundStyle(.red) }
        }.id(PanelChapter.layout)
    }

    @ViewBuilder var controls: some View {
        if look == .panorama {
            PanoramaChapterContent(chapter:.hudControls) {
                layoutCard
                cameraHUDCard
            }
            PanoramaChapterContent(chapter:.actions) {
                touchButtonsCard
                sneakControlsCard
            }
            PanoramaChapterContent(chapter:.inventory) { inventoryControlsCard }
        } else {
            layoutCard
            inventoryControlsCard
            cameraHUDCard
            touchButtonsCard
            sneakControlsCard
        }
    }

    private var inventoryControlsCard: some View {
        Card {
            PanelHeading(title:"Управление в инвентаре",icon:"square.grid.3x3")
            Text((InventoryMode(rawValue:inventoryMode) ?? .classic).description)
                .font(.subheadline).foregroundStyle(PanelLook.dim)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),
                                    count:look == .panorama && type.isAccessibilitySize ? 1 : 2),spacing:8) {
                ForEach([InventoryMode.twoTaps,.classic,.cursor,.pad],id:\.rawValue) { mode in
                    Button { inventoryMode=mode.rawValue } label:{
                        PanelOption(title:mode.title,subtitle:"",icon:mode.icon,
                                    selected:inventoryMode==mode.rawValue,compact:true)
                    }.buttonStyle(ChoicePress())
                }
            }
            Text("Выбор сохранится и применится при следующем запуске игры.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }.id(PanelChapter.inventory)
    }

    private var sneakControlsCard: some View {
        Card {
            PanelHeading(title:"Режим приседания",icon:"figure.walk")
            Picker("Sneak",selection:Binding(get:{ tap },set:{ value in
                let old = tap
                tap = value
                do { try save(3) } catch { tap = old; message = error.localizedDescription }
            })) { Text("Удержание").tag(false); Text("Нажатие").tag(true) }.launcherPicker(look)
            Text("Другие параметры графики меняются в меню игры.").font(.footnote).foregroundStyle(.secondary)
        }.id(PanelChapter.sneak)
    }

    private var cameraHUDCard: some View {
        Card {
            PanelHeading(title:"Экран и камера",icon:"viewfinder")
            Toggle("Наэкранные кнопки HUD",isOn:$showTouchHUD)
            Text("Скрывает джойстик и кнопки действий. Хотбар и Esc остаются доступны.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            Divider()
            VStack(alignment:.leading,spacing:6) {
                Toggle(isOn:$gyroscope) {
                    Label("Гироскоп",systemImage:"rotate.3d").font(.headline)
                }
                .accessibilityIdentifier("gyro-enabled")
                .launcherAssistantControl(.gyroEnabled, highlighted:assistantControlHighlight)
                Text(MotionInput.shared.available ? "Поворачивай устройство, чтобы осматриваться в мире."
                     : "На этом устройстве гироскоп недоступен.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
                if gyroscope && MotionInput.shared.available {
                    Divider()
                    Toggle(isOn:$gyroInvertHorizontal) {
                        Label("Инверсия по горизонтали",systemImage:"arrow.left.and.right")
                    }.accessibilityIdentifier("gyro-invert-horizontal")
                    Toggle(isOn:$gyroInvertVertical) {
                        Label("Инверсия по вертикали",systemImage:"arrow.up.and.down")
                    }.accessibilityIdentifier("gyro-invert-vertical")
                    slider("Чувствительность по горизонтали",$gyroHorizontal,GyroTuning.sensitivityRange,step:1)
                        .accessibilityIdentifier("gyro-sensitivity-horizontal")
                    slider("Чувствительность по вертикали",$gyroVertical,GyroTuning.sensitivityRange,step:1)
                        .accessibilityIdentifier("gyro-sensitivity-vertical")
                    VStack(alignment:.leading,spacing:3) {
                        Text("Мёртвая зона · \(gyroDeadzone, specifier:"%.3f")°")
                        Slider(value:$gyroDeadzone,in:0...0.08,step:0.001)
                            .accessibilityLabel("Мёртвая зона гироскопа")
                            .accessibilityIdentifier("gyro-deadzone")
                            .launcherAssistantControl(.deadzone, highlighted:assistantControlHighlight)
                    }
                    slider("Сглаживание",$gyroSmoothing,0...80).accessibilityIdentifier("gyro-smoothing")
                    Button("Сбросить настройки гироскопа") {
                        gyroHorizontal=100; gyroVertical=100
                        gyroDeadzone=GyroTuning.defaultDeadzone; gyroSmoothing=0
                        gyroInvertHorizontal=false; gyroInvertVertical=false
                    }.launcherAction(look)
                    Text("Настройки применяются при следующем запуске игры.")
                        .font(.footnote).foregroundStyle(PanelLook.dim)
                }
            }
            .font(.subheadline)
            .tint(Lagoon.ice)
            .padding(12)
            .background(Lagoon.ice.opacity(0.08),in:RoundedRectangle(cornerRadius:16,style:.continuous))
            .disabled(!MotionInput.shared.available)
        }.id(PanelChapter.camera)
    }

    private var touchButtonsCard: some View {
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
        }.id(PanelChapter.touch)
    }

    private var lookOptions: some View {
        ForEach(LauncherLook.allCases,id:\.self) { Text($0.title).tag($0) }
    }
    private func launcherPanel(_ item: Page, decoding: Bool = false,
                               wallpaperIssue: String? = nil, chooseWallpaper: @escaping () -> Void = {}) -> some View {
        HorizonPanel(title:item.rawValue,subtitle:item.detail.subtitle,icon:item.detail.icon,
                     section:item.detail.section,showsBanner:item != .catalog,chapters:item.chapters,
                     switchesChapters:item == .settings || item == .profile || item == .controls,
                     assistantRequest:assistantControlRequest,
                     assistantDidReveal:finishLauncherAssistantControl,
                     close:{page=nil}) {
            switch item {
            case .controls: controls
            case .profile: profile
            case .catalog: Catalog(legacyMode:legacySelected)
            case .settings: settings(decoding:decoding,wallpaperIssue:wallpaperIssue,chooseWallpaper:chooseWallpaper)
            case .news:
                ReleaseNotesCard(announcement:announcedRelease,initiallyExpanded:true)
                Link(destination:URL(string:"https://t.me/HorizonePE")!) {
                    Label("Канал Horizon PE",systemImage:"paperplane.fill")
                        .frame(maxWidth:.infinity,minHeight:48)
                }.background(Frost()).accessibilityIdentifier("telegram-channel")
            case .assistant:
                Card {
                    LauncherAssistantSettingsView(remoteAvailable:LauncherAssistantCloud.endpoint != nil)
                    Button("Открыть чат помощника") {
                        assistantOpenChatAfterClosing = true
                        page = nil
                    }.launcherAction(look).disabled(!assistantEnabled)
                }
            case .assistantDM:
                ChatSocialPane(model:chatModel,initial:nil,assistantRequest:assistantDMRequest) { id in
                    if assistantDMRequest?.id == id { assistantDMRequest = nil }
                }
            case .resources: EmptyView()
            }
        }
    }

    private var launcherViewCard: some View {
        Card {
            PanelHeading(title:"Вид лаунчера",icon:"rectangle.2.swap")
            if look == .panorama {
                LauncherLookCards(selection:lookSelection)
            } else if type.isAccessibilitySize {
                Picker("Вид лаунчера",selection:lookSelection) { lookOptions }
                    .pickerStyle(.inline).accessibilityIdentifier("launcher-look")
            } else {
                Picker("Вид лаунчера",selection:lookSelection) { lookOptions }
                    .pickerStyle(.segmented).accessibilityIdentifier("launcher-look")
            }
        }
    }

    @ViewBuilder private func settings(decoding: Bool, wallpaperIssue: String?,
                                       chooseWallpaper: @escaping () -> Void) -> some View {
        if look == .panorama {
            PanoramaChapterContent(chapter:.theme) {
                launcherViewCard
                appearance(decoding:decoding,wallpaperIssue:wallpaperIssue,chooseWallpaper:chooseWallpaper)
            }
            PanoramaChapterContent(chapter:.layout) {
                layoutCard
                cameraHUDCard
                touchButtonsCard
            }
            PanoramaChapterContent(chapter:.display) {
                PanoramaSection(title:"Запуск и экран")
                gameDisplay
                smoothness
            }
            PanoramaChapterContent(chapter:.memory) {
                PanoramaSection(title:"Память и производительность")
                gameMemory
            }
            PanoramaChapterContent(chapter:.benchmark) { benchmarkCard }
            PanoramaChapterContent(chapter:.about) { about }
        } else {
            launcherViewCard
            gameDisplay
            gameMemory
            smoothness
            benchmarkCard
            appearance()
            about
        }
    }

    @ViewBuilder private var gameDisplay: some View {
        Card {
            PanelHeading(title:"Ориентация игры",icon:"iphone.gen3.landscape")
            Picker("Ориентация игры",selection:$landscape) {
                Text("Горизонтальная").tag(true)
                Text("Как на iPhone").tag(false)
            }.launcherPicker(look)
            Text("Определяет, повернётся ли экран сразу после «Играть».")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"Масштаб рендера",icon:"viewfinder")
            Picker("Масштаб рендера",selection:$renderScale) {
                ForEach(GameRenderScale.allCases,id:\.self) { preset in
                    Text(preset.title).tag(preset)
                }
            }.launcherPicker(look)
                .launcherAssistantControl(.renderScale, highlighted:assistantControlHighlight)
            Text("75% — по умолчанию. 100% — полное разрешение. Меняется только разрешение окна игры, не лаунчера. Применяется при следующем запуске игры.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
    }

    @ViewBuilder private var gameMemory: some View {
        Card {
            PanelHeading(title:"Память игры",icon:"memorychip")
            Picker("Память атласа текстур",selection:$atlasBudget) {
                ForEach(GameAtlasBudget.allCases,id:\.self) { preset in
                    Text(preset.title).tag(preset)
                }
            }.launcherPicker(look)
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
            }.launcherPicker(look)
            let budget = memoryProfile.audioCacheMiB(physicalBytes:ProcessInfo.processInfo.physicalMemory)
            Text("Декодированные звуки: до \(budget) МБ. При меньшем лимите звуки чаще загружаются заново. Применяется при следующем запуске игры.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
    }

    @ViewBuilder private var smoothness: some View {
        Card {
            PanelHeading(title:"Плавность",icon:"speedometer")
            Toggle("ProMotion 120 Hz",isOn:$fast)
            Text("Лимит \(fast ? 120:60) FPS. Фактическая частота зависит от устройства и мира.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
    }

    private var benchmarkCard: some View {
        BenchmarkVersionCard(look:look,modernAvailable:available,
                             startModern:{ launchGame(benchmark:true) },legacy:nil)
    }

    @ViewBuilder private func appearance(decoding: Bool = false, wallpaperIssue: String? = nil,
                                         chooseWallpaper: @escaping () -> Void = {}) -> some View {
        Card {
            PanelHeading(title:"Оформление",icon:"paintpalette")
            if look == .panorama {
                WallpaperPicker(decoding:decoding,issue:wallpaperIssue,choosePhoto:chooseWallpaper)
                Divider()
            }
            AmbientStylePicker(selection:Binding(get:{ ambientStyle },set:{ ambientStylePreference = $0.rawValue }))
            Toggle("Движение панорам",isOn:$panoramaEnabled)
            Text(reduce ? "Анимация приостановлена: включено «Уменьшение движения»." :
                 "Частицы и наклон панорам действуют только в лаунчере.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
    }

    @ViewBuilder private var about: some View {
        if releaseTelemetryAvailable {
            Card {
                Toggle("Статистика запусков",isOn:$releaseTelemetryConsent)
                Text("При согласии отправляется случайный идентификатор установки и факт запуска. Вход не нужен; почта, ник и переписка не отправляются.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            }
        }
        Card {
            PanelHeading(title:"О приложении",icon:"info.circle")
            Link("Horizon PE  •  \(PanelLook.version)",
                 destination:URL(string:"https://github.com/MEDA898/XorizonePE-ios-rust")!)
            Text("Альфа-релиз").font(.caption).foregroundStyle(PanelLook.dim)
        }
    }

    @ViewBuilder private func flightRows(_ result: GameBenchmarkResult) -> some View {
        LabeledContent("Кадров", value: String(result.frame.frames))
        LabeledContent("Время замера", value: String(format:"%.1f с", result.frame.seconds))
        LabeledContent("Средний FPS", value: String(format:"%.1f", result.frame.avg_fps))
        LabeledContent("FPS у 1% самых медленных кадров", value: String(format:"%.1f", result.frame.low_1pct_fps))
        LabeledContent("Время кадра · P99", value: String(format:"%.1f мс", result.frame.p99_ms))
        LabeledContent("Самый долгий кадр", value: String(format:"%.1f мс", result.frame.max_ms))
    }

    @ViewBuilder private func conditionsRows(_ result: GameBenchmarkResult) -> some View {
        LabeledContent("Дальность отрисовки", value: "\(result.renderDistance) чанков")
        LabeledContent("Дальность симуляции", value: "\(result.simulationDistance) чанков")
        LabeledContent("Настройка масштаба рендера", value: "\(result.renderScale)%")
    }

    @ViewBuilder private func thermalRows(_ result: GameBenchmarkResult) -> some View {
        LabeledContent("До старта", value: result.thermalStart)
        LabeledContent("После полёта", value: result.thermalEnd)
        Text("Это оценка iOS, а не температура в градусах.")
            .font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder private func benchmarkResults(_ result: GameBenchmarkResult) -> some View {
        if look == .panorama {
            PanoramaWorkspace(title:"Результаты",subtitle:"",close:{ feedback.benchmarkResult = nil }) {
                EmptyView()
            } content: {
                Card {
                    PanelHeading(title:"Тестовый полёт",icon:"chart.bar")
                    flightRows(result)
                }
                Card {
                    PanelHeading(title:"Условия замера",icon:"viewfinder")
                    conditionsRows(result)
                }
                Card {
                    PanelHeading(title:"Тепловое состояние iOS",icon:"thermometer.medium")
                    thermalRows(result)
                }
            }.accessibilityIdentifier("benchmark.results")
        } else {
            classicBenchmarkResults(result)
        }
    }

    private func classicBenchmarkResults(_ result: GameBenchmarkResult) -> some View {
        NavigationStack {
            List {
                Section("Тестовый полёт") { flightRows(result) }
                Section("Условия замера") { conditionsRows(result) }
                Section("Тепловое состояние iOS") { thermalRows(result) }
            }
            .navigationTitle("Результаты")
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button("Готово") { feedback.benchmarkResult = nil }
            }}
            .accessibilityIdentifier("benchmark.results")
        }
    }

    @ViewBuilder var profile: some View {
        if look == .panorama {
            PanoramaChapterContent(chapter:.player) {
                PanoramaProfileIdentity(nick:$nick,validateNick:{ rust($0) })
            }
            PanoramaChapterContent(chapter:.skin) { PlayerSkinPanel() }
        } else {
            profileIdentityCard
            PlayerSkinPanel()
        }
    }

    private var profileIdentityCard: some View {
        Card {
            PanelHeading(title:"Офлайн-профиль",icon:"person.text.rectangle")
            TextField("Player67023",text:$nick).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                .foregroundStyle(look == .panorama ? Lagoon.ice : green)
            Text(rust(nick) ?? "3–24 символа • A–Z, a–z, 0–9 и _").font(.caption.monospaced()).textSelection(.enabled)
            Text("Ник передаётся в Horizon при запуске. Офлайн-UUID зависит от имени.").font(.footnote).foregroundStyle(.secondary)
        }
    }
}
