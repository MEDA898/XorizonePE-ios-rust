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
    @AppStorage(AssistantLauncherSwitch.fps.storageKey) var fast = AssistantLauncherSwitch.fps.defaultValue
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
    @AppStorage(AssistantLauncherSwitch.hud.storageKey) var showTouchHUD = AssistantLauncherSwitch.hud.defaultValue
    @AppStorage(AssistantLauncherSwitch.gyro.storageKey) var gyroscope = AssistantLauncherSwitch.gyro.defaultValue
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
    @StateObject private var pointer = AssistantPointer()
    @StateObject private var homeReference = AssistantReference()
    @State private var panelStep: AssistantStep?
    @State private var remainingActions: [LauncherAssistantAction] = []
    @State private var nextAssistantLeg: AssistantHandoff?
    @State private var savedResults: [String] = []
    @State private var requiredFPS: Int?
    @State private var requiredRender: Int?
    @State private var requiredNick: String?
    @State private var assistantRoutePage: Page?
    @State private var assistantNotice = ""
    @State private var assistantTimer: Task<Void,Never>?
    @State private var assistantAccount: UUID?
    @State private var assistantDeferred: AssistantHandoff?
    @State private var assistantArrival: Page?
    @State private var retrySection: LauncherAssistantSection?
    @State private var assistantDepartureBlocked = false
    @State private var assistantStep: AssistantStep?
    @State private var assistantDestination: LauncherAssistantAction?
    @State private var assistantHomeRequest: UUID?
    @State private var assistantChatRequest: UUID?
    @State private var assistantDMRequest: LauncherAssistantDMRequest?
    @State private var assistantControlRequest: LauncherAssistantControlRequest?
    @State private var assistantRightsTab = false
    @State private var manualPreset: AssistantPresetChoice?
    @State private var assistantPreset: AssistantPresetChoice?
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
        // A late dismissal from the previous sheet must never clear its successor.
        guard page == nil else { return }
        manualPreset = nil
        if panelStep != nil || assistantControlRequest != nil {
            stopAssistant("Окно закрыто. Действие отменено.")
        }
        assistantControlRequest = nil
        assistantPreset = nil
        assistantControlAction = nil
        assistantControlHighlight = nil
        assistantDMRequest = nil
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
            if !benchmark && feedback.starting { GameFriends.shared.monitor(chatModel) }
        } catch {message=error.localizedDescription}
    }

    var body: some View {
        ScrollViewReader { reader in
            launcherHome
                .environment(\.assistantGuiding,assistantStep?.target.isHome == true)
                .modifier(AssistantGuide(step:assistantStep,reader:reader,reached:assistantHomeReached))
        }
        .background(AssistantReferenceView(reference:homeReference).allowsHitTesting(false))
        .task(id:assistantDeferred?.id) {
            guard let pending = assistantDeferred else { return }
            // Sheet teardown, keyboard and orientation updates can finish in
            // different orders. UIKit readiness, not a delay, gates the next step.
            var gate = AssistantHomeGate()
            while !Task.isCancelled, assistantDeferred?.id == pending.id {
                if gate.observe(homeReference.readyHomeBounds) {
                    resumeAssistantNavigation(pending.id)
                    return
                }
                do { try await Task.sleep(for:.milliseconds(50)) } catch { return }
            }
        }
        .assistantRouteLock(guiding)
        .overlay(alignment:homeNoticeAlignment) { if page == nil { assistantCancel } }
        .modifier(LauncherAssistantLayer(visible:assistantHomeVisible, perform:routeAssistant))
        .onPreferenceChange(AssistantDepartureBlock.self) { assistantDepartureBlocked = $0 }
        .environment(\.assistantPointer,pointer)
        .environment(\.assistantAccount,chatModel.myID)
        .environment(\.assistantChatModel,chatModel)
        .onAppear {
            GameFriends.shared.install(chatModel) {
                guard !launchBusy, legacySelected == false else { return false }
                launchGame(benchmark:false)
                return feedback.starting
            }
        }
        .onDisappear { if !guiding { pointer.remove() } }
        .onChange(of:guiding) { _, working in
            if !working { assistantTimer?.cancel(); assistantTimer = nil }
        }
        .onChange(of:showingChatAdmin) { _, visible in if !visible { assistantRightsTab=false } }
        .onChange(of:assistantEnabled) { _, enabled in
            if !enabled { cancelAssistantNavigation(); pointer.clearReceipts() }
        }
        .onChange(of:assistantNotice) { _, result in pointer.record(result) }
        .onChange(of:launchBusy) { _, busy in if busy { cancelAssistantNavigation() } }
        .onChange(of:look) { _, _ in
            classicChatOpen = false
            chatFull = false
            if guiding { stopAssistant("Оформление сменилось. Переход отменён.") }
        }
        .onChange(of:page) { _, next in
            guard next == page else { return }
            if (nextAssistantLeg != nil && next != assistantRoutePage) ||
                (next != nil && (assistantStep != nil || assistantDeferred != nil)) ||
                (assistantArrival != nil && next != assistantArrival) ||
                ((assistantControlRequest != nil || panelStep != nil) && next != assistantRoutePage) {
                stopAssistant("Экран сменился. Переход отменён.")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)) { _ in
            if guiding { stopAssistant("Лаунчер приостановлен. Действие отменено.") }
        }
    }

    private var assistantHomeVisible: Bool {
        #if HPE_NATIVE_LEGACY
        if legacyRoute != nil { return false }
        #endif
        return page == nil && releaseSheet == nil && feedback.benchmarkResult == nil
            && !launchBusy && !guiding && message.isEmpty
    }

    private var launcherHome: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            Group {
                if look == .panorama {
                    PanoramaHome(nick:$nick,chatModel:chatModel,validateNick:{ rust($0) },currentPage:page,ready:readyForPlay,starting:launchBusy,
                                 loading:launchOverlay,particles:ambientStyle,animate:canAnimate && page == nil,
                                 chatForeground:appIsActive && !launchBusy,
                                 updatePostURL:announcedRelease?.postURL,openChatAdmin:chatModel.canModerate ? { showingChatAdmin=true } : nil,
                                 open:{ page = $0 },play:launch,legacySelected:legacySelected,
                                 assistantChatRequest:assistantChatRequest,assistantHomeRequest:assistantHomeRequest,
                                 chatExpanded:$classicChatOpen,chatFull:$chatFull)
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
            ScrollViewReader { reader in
                Group {
                    if item == .resources {
                        GameResourcesView(didInstall:refresh,assistantRequest:assistantControlRequest,
                                          assistantDidReveal:finishLauncherAssistantControl)
                    } else if look == .panorama && item == .catalog {
                        Catalog(legacyMode:legacySelected)
                    } else if item == .settings && look == .panorama {
                        WallpaperImportHost { decoding, issue, importing in
                            launcherPanel(item,decoding:decoding,wallpaperIssue:issue,
                                          chooseWallpaper:{ importing.wrappedValue = true })
                        }
                    } else {
                        launcherPanel(item)
                    }
                }
                .onAppear { assistantPanelAppeared(item) }
                .environment(\.assistantInstall,beginAssistantInstall)
                .modifier(AssistantGuide(step:panelStep,reader:reader,reached:assistantPanelReached))
                .assistantRouteLock(guiding)
                .accessibilityHidden(manualPreset != nil)
                .overlayPreferenceValue(AssistantPresetAnchors.self) { anchors in
                    if let choice = assistantPreset ?? manualPreset, let anchor = anchors[choice.request.control] {
                        GeometryReader { area in
                            if manualPreset != nil {
                                Color.clear.contentShape(Rectangle()).onTapGesture { manualPreset = nil }
                                    .accessibilityHidden(true)
                            }
                            AssistantPresetPalette(choice:choice,current:presetValue(choice),
                                source:area[anchor],bounds:area.size,manual:manualPreset != nil,
                                dismiss:{ manualPreset = nil },reached:choosePresetRow)
                        }
                    }
                }
                // Outside the route lock, always tappable; never reserve layout height.
                .overlay(alignment:.topTrailing) { assistantCancel }
                .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)) { _ in
                    if guiding { stopAssistant("Лаунчер приостановлен. Действие отменено.") }
                }
                .modifier(LauncherAssistantLayer(visible:!launchBusy && !editingLayout && !guiding,
                                                 perform:routeAssistant))
                .environment(\.assistantPointer,pointer)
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
                LauncherChatAdminWindow(model:chatModel,close:{ showingChatAdmin=false; assistantRightsTab=false },active:appIsActive,openRights:assistantRightsTab)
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
        .sheet(item: $releaseSheet) { release in
            ReleaseAnnouncementSheet(release:release)
                .modifier(LauncherAssistantLayer(perform:routeAssistant))
        }
        .sheet(item: $feedback.benchmarkResult) { result in
            benchmarkResults(result).modifier(LauncherAssistantLayer(perform:routeAssistant))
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
            guard page == nil, !launchBusy, !guiding, feedback.benchmarkResult == nil,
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

    private var guiding: Bool {
        nextAssistantLeg != nil || assistantStep != nil || panelStep != nil || assistantDeferred != nil || assistantArrival != nil || assistantControlRequest != nil
    }

    private var homeNoticeAlignment: Alignment {
        switch assistantStep?.target {
        case .admin, .telegram, .profileMenu, .chat, .page(.news): .bottomLeading
        default: .topTrailing
        }
    }

    @ViewBuilder private var assistantCancel: some View {
        if guiding || !assistantNotice.isEmpty {
            AssistantRouteNotice(text:routeStatus, working:guiding,
                                 retry:retrySection != nil && page == nil && !guiding ? retryAssistantOpening : nil) {
                if guiding { pauseAssistant() }
                else { assistantNotice = ""; retrySection = nil }
            }.padding(.top,4).padding(.trailing,8)
        }
    }

    private var routeStatus: String {
        if nextAssistantLeg != nil { return assistantNotice }
        if panelStep?.target == .close || assistantDeferred != nil { return "Возвращаюсь на главную…" }
        if let assistantArrival { return "Открываю «" + assistantArrival.rawValue + "»…" }
        if case .addon = panelStep?.target { return "Выбираю вкладку дополнений…" }
        if case .search(let search) = assistantDestination, panelStep?.target == .catalogSearch { return "Ищу " + search.query + "…" }
        if case .appearance = panelStep?.target { return "Выбираю оформление…" }
        if case .page(let target) = assistantStep?.target { return "Открываю «" + target.rawValue + "»…" }
        if let choice = assistantPreset, let row = choice.options.first(where:{ $0.value == choice.value }) {
            return "Выбираю «" + row.label + "»…"
        }
        if let request = assistantControlRequest { return "Ищу раздел «" + request.chapter.rawValue + "»…" }
        return guiding ? "Перехожу к действию…" : assistantNotice
    }

    private func cancelAssistantNavigation() {
        assistantTimer?.cancel()
        assistantTimer = nil
        nextAssistantLeg = nil
        remainingActions = []
        requiredFPS = nil
        requiredRender = nil
        requiredNick = nil
        savedResults = []
        pointer.remove()
        assistantStep = nil
        panelStep = nil
        assistantRoutePage = nil
        assistantDeferred = nil
        assistantArrival = nil
        assistantDestination = nil
        assistantControlAction = nil
        assistantControlRequest = nil
        assistantPreset = nil
        assistantControlHighlight = nil
        assistantNotice = ""
        retrySection = nil
    }

    private func stopAssistant(_ reason: String) {
        let saved = savedResults.joined(separator:" · ")
        cancelAssistantNavigation()
        assistantNotice = saved.isEmpty ? reason : reason + " Уже применено: " + saved
    }

    private func pauseAssistant() {
        guard guiding else { return }
        let status: String
        if assistantStep?.target == .send {
            status = "Приостановил. Текст остался в черновике общего чата. Ничего не отправлял."
        } else if assistantControlAction != nil && savedResults.isEmpty {
            status = "Приостановил. Настройку ещё не менял."
        } else {
            status = "Приостановил. Следующих шагов не будет."
        }
        stopAssistant(status)
    }

    private func startAssistantTimer() {
        assistantTimer?.cancel()
        assistantTimer = Task { @MainActor in
            do { try await Task.sleep(for:.seconds(10)) } catch { return }
            guard !Task.isCancelled else { return }
            assistantTimedOut()
        }
    }

    private func retryAssistantOpening() {
        guard !guiding, let section = retrySection, page == nil else { return }
        guard !assistantDepartureBlocked, releaseSheet == nil, feedback.benchmarkResult == nil,
              message.isEmpty, !editingLayout else {
            stopAssistant("Заверши работу на текущем экране перед переходом.")
            return
        }
        let issue = routeAssistant(.open(section))
        if !issue.isEmpty { stopAssistant(issue) }
    }

    private func assistantOpeningFailed(_ reason:String) {
        let action = assistantDeferred?.action ?? assistantDestination
        let arrival = assistantArrival
        if let arrival, arrival == page { page = nil }
        stopAssistant(reason)
        guard page == nil else { return }
        if case .open(let section) = action { retrySection = section }
        else if let arrival {
            switch arrival {
            case .settings: retrySection = .settings
            case .catalog: retrySection = .catalog
            case .controls: retrySection = .controls
            case .profile: retrySection = .profile
            case .resources: retrySection = .resources
            case .news: retrySection = .news
            case .assistant: retrySection = .assistant
            case .assistantDM: break
            }
        }
    }

    private func assistantTimedOut() {
        guard guiding else { return }
        let reason: String
        if assistantDeferred != nil { reason = "Главный экран не готов после закрытия окна." }
        else if let assistantArrival { reason = "Не удалось подтвердить открытие «" + assistantArrival.rawValue + "»." }
        else { reason = "Время ожидания элемента истекло." }
        assistantOpeningFailed(reason + " Переход остановлен.")
    }

    private func routeAssistant(_ action: LauncherAssistantAction) -> String {
        guard manualPreset == nil, assistantEnabled, appIsActive, !launchBusy, !guiding else { return "Сейчас лаунчер недоступен." }
        if showingChatAdmin { return "Заверши работу в админ-панели и закрой её перед переходом." }
        if action == .telegram || action == .neighborNews {
            guard page == nil, releaseSheet == nil, feedback.benchmarkResult == nil,
                  !classicChatOpen, pointer.headerReady(news:action == .neighborNews) else {
                return "Сначала покажи кнопку на главном экране."
            }
        }
        if case .chatWindow(let change) = action, change.displacement != nil,
           page != nil || !classicChatOpen || chatFull || releaseSheet != nil || feedback.benchmarkResult != nil {
            return "Сначала покажи компактное окно общего чата."
        }
        let actions = action.steps
        guard let first = actions.first else { return "План пуст." }
        if case .batch = action, !AssistantBatch.valid(actions) { return "Недопустимый порядок действий." }
        // A prior completed plan cannot impose requirements on a new one.
        cancelAssistantNavigation()
        for item in actions {
            if let error = assistantValidation(item,preflight:true) { return error }
        }
        pointer.clearReceipts()
        assistantAccount = chatModel.myID
        remainingActions = Array(actions.dropFirst())
        let issue = beginAssistantLeg(first)
        if !issue.isEmpty { cancelAssistantNavigation() }
        return issue
    }

    private func completeAssistantLeg(_ result:String, saved:Bool = false) {
        if saved && !result.isEmpty { savedResults.append(result) }
        assistantNotice = result
        pointer.record(result)
        guard let action = remainingActions.first else {
            pointer.finish()
            return
        }
        remainingActions.removeFirst()
        let pending = AssistantHandoff(action:action)
        nextAssistantLeg = pending
        assistantRoutePage = page
        assistantTimer?.cancel()
        assistantTimer = Task { @MainActor in
            do { try await Task.sleep(for:.milliseconds(650)) } catch { return }
            advanceAssistantLeg(pending.id)
        }
    }

    private func advanceAssistantLeg(_ id:UUID) {
        guard let pending = nextAssistantLeg, pending.id == id else { return }
        guard page == assistantRoutePage, !editingLayout, !assistantDepartureBlocked, message.isEmpty,
              !showingChatAdmin, appIsActive, assistantEnabled, !launchBusy, assistantAccount == chatModel.myID else {
            stopAssistant("Экран или аккаунт изменился. План остановлен.")
            return
        }
        nextAssistantLeg = nil
        assistantNotice = ""
        let issue = beginAssistantLeg(pending.action)
        if !issue.isEmpty { stopAssistant(issue) }
    }

    private func beginAssistantLeg(_ action:LauncherAssistantAction) -> String {
        if let error = assistantValidation(action) { return error }
        startAssistantTimer()
        if page != nil {
            assistantDestination = action
            assistantRoutePage = page
            panelStep = AssistantStep(id:UUID(),target:.close)
            return ""
        }
        if releaseSheet != nil || feedback.benchmarkResult != nil {
            assistantDeferred = AssistantHandoff(action:action)
            if releaseSheet != nil { releaseSheet = nil }
            else { feedback.benchmarkResult = nil }
            return ""
        }
        return startAssistantNavigation(action)
    }

    private func assistantPanelReached(_ id: UUID, _ visible: Bool) {
        guard panelStep?.id == id, let step = panelStep, let action = assistantDestination else { return }
        guard visible, page != nil, page == assistantRoutePage, appIsActive, !launchBusy, assistantEnabled, !editingLayout else {
            stopAssistant("Элемент недоступен. Переход отменён.")
            return
        }
        panelStep = nil
        assistantDestination = nil
        if step.target == .close {
            assistantDeferred = AssistantHandoff(action:action)
            pointer.click()
            page = nil
        } else if let problem = pointer.invoke(step.target,action:action) {
            stopAssistant(problem)
        } else if case .search = action, case .addon = step.target {
            pointer.click()
            assistantDestination = action
            panelStep = AssistantStep(id:UUID(),target:.catalogSearch)
        } else {
            pointer.click()
            if case .appearance(let style) = action { completeAssistantLeg("Оформление · " + style.title,saved:true) }
            else if case .addon(let tab) = action { completeAssistantLeg("Открыто · " + tab.rawValue) }
            else { pointer.finish() }
        }
    }

    private func beginAssistantInstall(_ id:String) {
        guard !guiding, appIsActive, assistantEnabled, page == .catalog, !launchBusy else { return }
        cancelAssistantNavigation()
        assistantRoutePage = .catalog
        assistantDestination = .installSelected(id)
        panelStep = AssistantStep(id:UUID(),target:.install(id))
        startAssistantTimer()
    }

    private func assistantPanelAppeared(_ item: Page) {
        guard page == item else { return }
        if panelStep != nil && assistantRoutePage == item { pointer.record(item.rawValue + " · раздел открыт") }
        guard assistantArrival == item else { return }
        assistantArrival = nil
        completeAssistantLeg("Открыто · " + item.rawValue)
    }

    private func resumeAssistantNavigation(_ id: UUID) {
        guard let pending = assistantDeferred, pending.id == id else { return }
        guard page == nil, releaseSheet == nil, feedback.benchmarkResult == nil,
              !showingChatAdmin, !editingLayout else {
            stopAssistant("Открыто другое окно. Переход остановлен.")
            return
        }
        assistantDeferred = nil
        startAssistantTimer()
        let issue = startAssistantNavigation(pending.action)
        if !issue.isEmpty { stopAssistant(issue) }
    }

    private func assistantValidation(_ action: LauncherAssistantAction, preflight:Bool = false) -> String? {
        switch action {
        case .open(.adminRights):
            guard chatModel.canModerate && chatModel.managesPermissions else { return "Нет доступа к разделу «Права»." }
        case .open(.admin):
            guard chatModel.canModerate else { return "Нет доступа к админ-панели." }
        case .benchmark(true), .launch:
            if action == .launch && !preflight {
                guard requiredFPS.map({ ($0 == 120) == fast && ($0 != 120 || UIScreen.main.maximumFramesPerSecond >= 120) }) ?? true,
                      requiredRender.map({ $0 == renderScale.rawValue }) ?? true,
                      requiredNick.map({ $0 == nick }) ?? true else {
                    return "Настройки изменились. Запуск остановлен."
                }
            }
            if action == .launch && legacySelected { return legacyReady ? nil : "Сначала подготовь ресурсы выбранной версии." }
            guard PersonalResources.isInstalled else { return "Сначала загрузи ресурсы Java 26.3." }
            guard rust(nick) != nil else { return "Проверь имя игрока в профиле." }
        case .fps(120):
            guard UIScreen.main.maximumFramesPerSecond >= 120 else { return "На этом экране недоступны 120 Гц." }
        case .alex:
            guard SkinSelection.url(.alex,slim:true) != nil else { return "В пакете ресурсов нет скина Алекс." }
            guard chatModel.profile?.avatar_mode != "skin" else {
                return "Аватар чата синхронизируется со скином. Сначала отключи эту связь в настройках чата."
            }
        case .quickProfile(let name):
            guard look == .panorama else { return "Быстрое меню игрока доступно в оформлении «Панорама». Открой полный профиль." }
            if let name, rust(name) == nil { return "Проверь игровой ник. Допустимы 3–24 латинские буквы, цифры и _." }
        case .renameChat, .publicChat:
            guard chatModel.signedIn, chatModel.profile != nil, !chatModel.working else { return "Войди в профиль чата и дождись загрузки." }
            if case .publicChat = action {
                guard !chatModel.chatBlocked, chatModel.beforePageID == nil else { return "Отправка недоступна на этой странице чата." }
                guard chatModel.draft.isEmpty else { return "В общем чате есть черновик. Сначала сохрани или убери его." }
            }
        case .sensitivity100(let kind) where kind != .swipe:
            guard (preflight || gyroscope) && MotionInput.shared.available else { return "Сначала включи гироскоп." }
        case .open(.adminBlocks):
            return "Список блокировок открывается вручную в админ-панели."
        case .adminBlock, .adminUnblock:
            return "Модерация доступна только вручную в админ-панели."
        default: break
        }
        return nil
    }

    private func startAssistantNavigation(_ action: LauncherAssistantAction) -> String {
        guard assistantEnabled, appIsActive, !launchBusy, page == nil else { return "Переход прерван." }
        if let issue = assistantValidation(action) { return issue }
        if action == .telegram || action == .neighborNews {
            guard page == nil, !classicChatOpen, !showingChatAdmin,
                  pointer.headerReady(news:action == .neighborNews) else { return "Кнопка скрыта или расположение изменилось. Назови нужный раздел." }
        }
        if case .chatWindow(let change) = action {
            guard !assistantDepartureBlocked, !editingLayout, !showingChatAdmin else {
                return "Заверши действие в текущем окне чата."
            }
            if change.displacement != nil {
                if let issue = pointer.invoke(.chatGrabber,action:action) { return issue }
                completeAssistantLeg("Окно чата перемещено.",saved:true)
                return ""
            }
            guard change == .hide || chatModel.configured else {
                return "Чат не настроен в этой сборке."
            }
            switch change {
            case .show, .expand:
                if look == .panorama { assistantChatRequest = UUID() }
                classicChatOpen = true
                chatFull = change == .expand
            case .hide: classicChatOpen = false; chatFull = false
            default: return "Уточни действие с окном."
            }
            let done = change == .hide ? "Чат скрыт." : change == .expand ? "Чат развёрнут." : "Чат открыт."
            completeAssistantLeg(done)
            return ""
        }
        let target: AssistantTarget
        switch action {
        case .showGyroscope, .gyroEnabled, .deadzone, .sensitivity100, .hud:
            target = .page(look == .panorama ? .settings : .controls)
        case .atlas, .audioCache, .renderScale, .open(.settings), .open(.graphics), .benchmark, .memory, .fps: target = .page(.settings)
        case .home:
            assistantHomeRequest = UUID()
            classicChatOpen = false
            chatFull = false
            completeAssistantLeg("Главный экран.")
            return ""
        case .open(.controls), .controlsPage: target = .page(.controls)
        case .open(.catalog), .addon, .search: target = .page(.catalog)
        case .open(.resources), .downloadResources: target = .page(.resources)
        case .quickProfile: target = .profileMenu
        case .open(.profile), .alex, .skins, .skinPicker: target = look == .panorama ? .profileMenu : .page(.profile)
        case .open(.news): target = .page(.news)
        case .open(.assistant), .appearance: target = .page(.assistant)
        case .open(.chat), .publicChat, .renameChat, .openChatPlayer: target = .chat
        case .open(.admin), .open(.adminRights): target = .admin
        case .telegram: target = .telegram
        case .neighborNews: target = .page(.news)
        case .launch: target = .play
        default:
            pointer.finish()
            return performLauncherAssistantAction(action)
        }
        classicChatOpen = false
        chatFull = false
        assistantDestination = action
        if case .page(let item) = target { pointer.record("Открываю «" + item.rawValue + "»…") }
        assistantStep = AssistantStep(id:UUID(),target:target)
        return ""
    }

    private func assistantHomeReached(_ id: UUID, _ visible: Bool) {
        guard let step = assistantStep, step.id == id, let action = assistantDestination else { return }
        guard visible else {
            if case .page(let item) = step.target {
                assistantOpeningFailed("Не вижу кнопку «" + item.rawValue + "» на главном экране. Переход остановлен.")
            } else { stopAssistant("Не удалось найти элемент на экране. Переход остановлен.") }
            return
        }
        guard page == nil, !showingChatAdmin, assistantEnabled, appIsActive, !launchBusy else {
            stopAssistant("Цель больше недоступна. Действие отменено.")
            return
        }
        guard !action.requiresAccount || assistantAccount == chatModel.myID else {
            stopAssistant("Аккаунт чата изменился. Действие отменено.")
            return
        }
        if step.target.isHome, let issue = assistantValidation(action) { stopAssistant(issue); return }
        assistantStep = nil
        assistantDestination = nil
        if step.target == .profileMenu || !step.target.isHome {
            if let issue = pointer.invoke(step.target,action:action) { stopAssistant(issue); return }
            pointer.click()
            let next: AssistantTarget?
            switch step.target {
            case .profileMenu:
                if case .quickProfile(let name) = action { next = name == nil ? nil : .quickNick }
                else { next = .page(.profile) }
            case .quickNick where !remainingActions.isEmpty: next = .quickSave
            case .chatSettings: next = .nickname
            case .nickname: next = .nickField
            case .composer where action.requestsPublicSend: next = .send
            default: next = nil
            }
            if let next {
                assistantDestination = action
                assistantStep = AssistantStep(id:UUID(),target:next)
            } else if step.target == .quickSave, case .quickProfile(let name?) = action {
                guard nick == name else { stopAssistant("Игровое имя не сохранилось. План остановлен."); return }
                requiredNick = name
                completeAssistantLeg("Игровой ник сохранён.",saved:true)
            } else {
                pointer.finish()
                if step.target == .quickNick { assistantNotice = "Ник подставлен. Нажми галочку для сохранения." }
                if step.target == .composer { assistantNotice = "Черновик готов. Сообщение не отправлено." }
                if step.target == .nickField { assistantNotice = "Проверь ник и подтверди сохранение в профиле." }
            }
            return
        }
        let issue = performLauncherAssistantAction(action)
        guard issue.isEmpty else { stopAssistant(issue); return }
        pointer.click()
        if !guiding, let page {
            assistantArrival = page
            startAssistantTimer()
        } else if !guiding {
            pointer.finish()
        }
    }

    @MainActor private func performLauncherAssistantAction(_ action: LauncherAssistantAction) -> String {
        guard assistantEnabled, appIsActive, !launchBusy else { return "Сейчас лаунчер недоступен." }
        switch action {
        case .open(let section):
            switch section {
            case .settings: page = .settings
            case .graphics: beginLauncherAssistantControl(.renderScale,action:action,chapter:.display,page:.settings)
            case .assistant: page = .assistant
            case .profile: page = .profile
            case .news: page = .news
            case .controls: page = .controls
            case .resources: page = .resources
            case .catalog: page = .catalog
            case .chat:
                guard chatModel.configured else { return "Чат не настроен в этой сборке." }
                if look == .panorama { assistantChatRequest = UUID() }
                else { classicChatOpen = true }
            case .adminRights:
                guard chatModel.canModerate && chatModel.managesPermissions else { return "Нет доступа к разделу «Права»." }
                assistantRightsTab = true
                showingChatAdmin = true
            case .admin:
                assistantRightsTab = false
                guard chatModel.canModerate else { return "Нет доступа к админ-панели." }
                showingChatAdmin = true
            case .adminBlocks:
                guard chatModel.canModerate, chatModel.allows(.blocked) else { return "Нет доступа к списку блокировок." }
                showingChatAdmin = true
            }
            return ""
        case .telegram, .neighborNews:
            guard !classicChatOpen, pointer.headerReady(news:action == .neighborNews) else { return "Расположение кнопок изменилось. Уточни название." }
            if action == .neighborNews { page = .news }
            else if let error = pointer.invoke(.telegram,action:action) { return error }
        case .launch:
            launch()
            if !launchBusy { return message.isEmpty ? "Не удалось начать запуск." : message }
        case .openChatPlayer(let target):
            guard chatModel.configured, chatModel.signedIn, chatModel.myID == target.actor else {
                return "Аккаунт чата изменился. Повтори запрос."
            }
            if look == .panorama { assistantChatRequest = UUID() }
            else { classicChatOpen = true }
            assistantDestination = action
            assistantStep = AssistantStep(id:UUID(),target:.chatPlayerCard)
        case .renameChat, .publicChat:
            guard assistantAccount == chatModel.myID, chatModel.configured else { return "Аккаунт чата изменился." }
            if look == .panorama { assistantChatRequest = UUID() }
            else { classicChatOpen = true }
            assistantDestination = action
            if case .renameChat = action { assistantStep = AssistantStep(id:UUID(),target:.chatSettings) }
            else { assistantStep = AssistantStep(id:UUID(),target:.composer) }
        case .chatWindow: return "Открой главный экран лаунчера."
        case .batch: return "Вложенные планы недоступны."
        case .home: return ""
        case .appearance(let style):
            page = .assistant
            assistantRoutePage = .assistant
            assistantDestination = action
            panelStep = AssistantStep(id:UUID(),target:.appearance(style))
        case .controlsPage(let subpage):
            switch subpage {
            case .hud: beginLauncherAssistantControl(.hudSection,action:action,chapter:.hudControls,page:.controls)
            case .actions: beginLauncherAssistantControl(.actions,action:action,chapter:.actions,page:.controls)
            case .inventory: beginLauncherAssistantControl(.inventory,action:action,chapter:.inventory,page:.controls)
            }
        case .skins, .skinPicker:
            beginLauncherAssistantControl(.skinPNG,action:action,chapter:.skin,page:.profile)
        case .quickProfile: return "Открой быстрое меню игрока."
        case .installSelected: return "Сначала выбери результат в каталоге."
        case .search(let search):
            page = .catalog
            assistantDestination = action
            assistantRoutePage = .catalog
            panelStep = AssistantStep(id:UUID(),target:.addon(search.tab))
        case .addon(let tab):
            page = .catalog
            assistantDestination = action
            assistantRoutePage = .catalog
            panelStep = AssistantStep(id:UUID(),target:.addon(tab))
        case .downloadResources:
            beginLauncherAssistantControl(.download,action:action,chapter:.source,page:.resources)
        case .alex:
            beginLauncherAssistantControl(.alex,action:action,chapter:.skin,page:.profile)
        case .benchmark:
            refresh()
            beginLauncherAssistantControl(.benchmark,action:action,chapter:.benchmark,page:.settings)
        case .audioCache: beginLauncherAssistantControl(.audio,action:action,chapter:.memory,page:.settings)
        case .memory, .atlas: beginLauncherAssistantControl(.memory,action:action,chapter:.memory,page:.settings)
        case .fps: beginLauncherAssistantControl(.fps,action:action,chapter:.display,page:.settings)
        case .hud:
            beginLauncherAssistantControl(.hud,action:action,chapter:look == .panorama ? .layout : .hudControls,page:look == .panorama ? .settings : .controls)
        case .sensitivity100(let kind):
            let target: LauncherAssistantControl = kind == .swipe ? .swipe : (kind == .horizontal ? .horizontal : .vertical)
            beginLauncherAssistantControl(target,action:action,chapter:look == .panorama ? .layout : .hudControls,page:look == .panorama ? .settings : .controls)
        case .showGyroscope, .gyroEnabled:
            guard action == .showGyroscope || MotionInput.shared.available else { return "На этом устройстве гироскоп недоступен." }
            beginLauncherAssistantControl(.gyroEnabled, action:action, chapter:look == .panorama ? .layout : .hudControls, page:look == .panorama ? .settings : .controls)
        case .deadzone(let value):
            guard MotionInput.shared.available && gyroscope else { return "Сначала включи гироскоп." }
            guard value.isFinite && (0...0.08).contains(value) else { return "Значение вне диапазона мёртвой зоны." }
            beginLauncherAssistantControl(.deadzone, action:action, chapter:look == .panorama ? .layout : .hudControls, page:look == .panorama ? .settings : .controls)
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
        assistantRoutePage = target
        assistantControlAction = action
        assistantControlRequest = LauncherAssistantControlRequest(control:control,chapter:chapter)
        page = target
    }

    @MainActor private func finishLauncherAssistantControl(_ request: LauncherAssistantControlRequest, _ revealed: Bool) {
        guard assistantControlRequest?.id == request.id, let action=assistantControlAction else { return }
        guard assistantPreset == nil else { return }
        guard revealed, assistantEnabled, appIsActive, !launchBusy, page != nil, page == assistantRoutePage, !editingLayout else {
            stopAssistant("Элемент недоступен. Ничего не изменилось.")
            return
        }
        if request.target.isSwitchThumb && (assistantAccount != chatModel.myID || assistantDepartureBlocked || !message.isEmpty) {
            stopAssistant("Экран или аккаунт изменился. Настройку не менял."); return
        }
        if let issue = assistantValidation(action) { stopAssistant(issue); return }
        if let choice = AssistantPresetChoice(request,action:action) {
            pointer.click()
            assistantPreset = choice
            startAssistantTimer()
            return   // Opening the field does not change it or advance the plan.
        }
        applyRevealedControl(request,action)
    }

    private func presetValue(_ choice: AssistantPresetChoice) -> Int {
        switch choice.request.control {
        case .audio: memoryProfile.rawValue
        case .memory: atlasBudget.rawValue
        default: renderScale.rawValue
        }
    }

    @MainActor private func choosePresetRow(_ choice: AssistantPresetChoice,_ row:Int,_ visible:Bool) {
        if manualPreset == choice {
            defer { manualPreset = nil }
            guard page == .settings, appIsActive, !launchBusy, !guiding, visible,
                  choice.options.contains(where:{ $0.value == row }) else { return }
            if !writePreset(choice.request.control,row) { message = "Не удалось сохранить выбранную настройку." }
            return
        }
        finishAssistantPreset(choice,row,visible)
    }

    /// The option buttons and validated guide share this selection handler.
    private func writePreset(_ kind:LauncherAssistantControl,_ n:Int) -> Bool {
        let defaults=UserDefaults.standard
        switch kind {
        case .renderScale:
            guard let scale=GameRenderScale(rawValue:n) else { return false }
            renderScale=scale
            return renderScale == scale && ((defaults.object(forKey:"gameRenderScale") as? NSNumber)?.intValue ?? GameRenderScale.standard.rawValue) == n
        case .memory:
            guard let atlas=GameAtlasBudget(rawValue:n) else { return false }
            atlasBudget=atlas
            return atlasBudget == atlas && defaults.integer(forKey:"gameAtlasBudgetMiB") == n
        case .audio:
            guard let profile=GameMemoryProfile(rawValue:n) else { return false }
            memoryProfile=profile
            return memoryProfile == profile && defaults.integer(forKey:"gameMemoryProfile") == n
        default: return false
        }
    }

    @MainActor private func finishAssistantPreset(_ choice: AssistantPresetChoice, _ row: Int, _ visible: Bool) {
        guard assistantPreset == choice, assistantControlRequest?.id == choice.request.id,
              let action = assistantControlAction else { return }
        guard visible, row == choice.value, assistantEnabled, appIsActive, !launchBusy, !editingLayout,
              page == .settings, page == assistantRoutePage, assistantAccount == chatModel.myID,
              !assistantDepartureBlocked, message.isEmpty,
              AssistantPresetChoice(choice.request,action:action) == choice else {
            stopAssistant("Пункт недоступен. Настройку не менял."); return
        }
        if let issue = assistantValidation(action) { stopAssistant(issue); return }
        applyRevealedControl(choice.request,action)
    }

    private func launcherSwitchBinding(_ kind:AssistantLauncherSwitch) -> Binding<Bool> {
        switch kind {
        case .fps: Binding(get:{ self.fast },set:{ self.fast = $0 })
        case .gyro: Binding(get:{ self.gyroscope },set:{ self.gyroscope = $0 })
        case .hud: Binding(get:{ self.showTouchHUD },set:{ self.showTouchHUD = $0 })
        }
    }

    /// The guide sets a requested value, never blindly inverts the switch.
    /// No click at all when the setting already matches, or for show-only.
    private func writeAssistantSwitch(_ kind:AssistantLauncherSwitch,_ value:Bool) -> Bool {
        let binding = launcherSwitchBinding(kind)
        let defaults = UserDefaults.standard
        let stored = defaults.object(forKey:kind.storageKey) as? Bool
        if binding.wrappedValue == value && (stored ?? kind.defaultValue) == value { return true }
        pointer.click()
        binding.wrappedValue = value
        return binding.wrappedValue == value && (defaults.object(forKey:kind.storageKey) as? Bool) == value
    }

    @MainActor private func applyRevealedControl(_ request: LauncherAssistantControlRequest, _ action: LauncherAssistantAction) {
        assistantPreset = nil
        assistantControlRequest = nil
        assistantControlAction = nil
        let result: String
        switch (request.control,action) {
        case (.gyroEnabled,.showGyroscope): result = "Гироскоп · " + (gyroscope ? "включён" : "выключен")
        case (.gyroEnabled,.gyroEnabled(let enabled)) where MotionInput.shared.available:
            guard writeAssistantSwitch(.gyro,enabled) else { stopAssistant("Изменение гироскопа не подтверждено."); return }
            result = gyroscope ? "Гироскоп включён." : "Гироскоп выключен."
        case (.deadzone,.deadzone(let value)) where gyroscope && MotionInput.shared.available && (0...0.08).contains(value):
            gyroDeadzone = value
            guard gyroDeadzone == value else { stopAssistant("Проверка настройки не прошла. План остановлен."); return }
            result = "Мёртвая зона · " + gyroDeadzone.formatted() + "°"
        case (.renderScale,.open(.graphics)): result = "Масштаб рендера · " + String(renderScale.rawValue) + "%"
        case (.renderScale,.renderScale(let percent)):
            guard writePreset(.renderScale,percent) else { stopAssistant("Изменение рендера не подтверждено."); return }
            requiredRender = percent
            result = "Рендер · " + String(renderScale.rawValue) + "% при следующем запуске"
        case (.swipe,.sensitivity100(.swipe)) where TouchProfile.validSpeed(100):
            swipeSpeed = 100
            guard swipeSpeed == 100 else { stopAssistant("Проверка настройки не прошла. План остановлен."); return }
            result = "Обзор пальцем · " + swipeSpeed.formatted() + "%"
        case (.horizontal,.sensitivity100(.horizontal)) where GyroTuning.sensitivityRange.contains(100):
            gyroHorizontal = 100
            guard gyroHorizontal == 100 else { stopAssistant("Проверка настройки не прошла. План остановлен."); return }
            result = "Гироскоп по горизонтали · " + gyroHorizontal.formatted() + "%"
        case (.vertical,.sensitivity100(.vertical)) where GyroTuning.sensitivityRange.contains(100):
            gyroVertical = 100
            guard gyroVertical == 100 else { stopAssistant("Проверка настройки не прошла. План остановлен."); return }
            result = "Гироскоп по вертикали · " + gyroVertical.formatted() + "%"
        case (.hud,.hud(let value)):
            guard writeAssistantSwitch(.hud,value) else { stopAssistant("Изменение HUD не подтверждено."); return }
            result = showTouchHUD ? "Кнопки HUD включены." : "Кнопки HUD скрыты."
        case (.fps,.fps(let limit)) where limit == 60 || limit == 120:
            guard writeAssistantSwitch(.fps,limit == 120) else { stopAssistant("Изменение частоты не подтверждено."); return }
            requiredFPS = limit
            result = fast ? "Лимит · 120 FPS" : "Лимит · 60 FPS"
        case (.memory,.atlas(let budget)):
            guard budget > 0, writePreset(.memory,budget) else { stopAssistant("Проверка настройки не прошла. План остановлен."); return }
            result = "Память атласа · " + atlasBudget.title
        case (.audio,.audioCache(let budget)):
            guard budget > 0, writePreset(.audio,budget) else { stopAssistant("Проверка настройки не прошла. План остановлен."); return }
            result = "Кэш звуков · " + memoryProfile.title
        case (.hudSection,.controlsPage(.hud)), (.inventory,.controlsPage(.inventory)), (.actions,.controlsPage(.actions)):
            result = "Управление · " + request.chapter.rawValue
        case (.skinPNG,.skins): result = "Выбор скина открыт."
        case (.skinPNG,.skinPicker):
            if let error = pointer.invoke(.control(.skinPNG),action:action) { stopAssistant(error); return }
            result = ""
        case (.memory,.memory): result = "Открыты настройки памяти."
        case (.benchmark,.benchmark(false)): result = "Бенчмарк открыт без запуска."
        case (.benchmark,.benchmark(true)) where available:
            launchGame(benchmark:true)
            guard feedback.starting else { stopAssistant("Не удалось запустить бенчмарк."); return }
            result = ""
        case (.alex,.alex), (.download,.downloadResources):
            if let error = pointer.invoke(.control(request.control),action:action) { stopAssistant(error); return }
            result = action == .alex ? "Выбран скин «Алекс»." : "Загрузка ресурсов началась."
        default: stopAssistant("Настройка больше недоступна. Действие отменено."); return
        }
        if !action.readOnly && !request.target.isSwitchThumb { pointer.click() }
        completeAssistantLeg(result,saved:!action.readOnly && action != .downloadResources)
        assistantControlHighlight = request.control
        Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(950))
            if assistantControlHighlight == request.control { assistantControlHighlight = nil }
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
            Link(destination: AssistantReferenceLink.telegram.url) {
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
            .accessibilityIdentifier("telegram-channel").assistantTelegramButton()
            LauncherChatAdminButton(model:chatModel) { showingChatAdmin=true }.assistantTarget(.admin)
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
            .accessibilityIdentifier("launcher-chat-toggle").assistantTarget(.chat)
            Button { page = .settings } label: {
                Image(systemName: "gearshape").frame(width: 44, height: 44)
                    .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(PixelPress())
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(PanelLook.stroke))
            .accessibilityLabel("Настройки")
            .assistantTarget(.page(.settings))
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
                Button { page = .news } label: {
                    Label("Что нового",systemImage:"newspaper").frame(maxWidth:.infinity,minHeight:44)
                }.launcherAction(look).assistantTarget(.page(.news))
                Button { page = .assistant } label: {
                    Label("Помощник",systemImage:"sparkles")
                        .frame(maxWidth:.infinity,minHeight:44)
                }.launcherAction(look).assistantTarget(.page(.assistant))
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
             .accessibilityIdentifier("play").assistantTarget(.play)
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
            }.buttonStyle(PixelPress()).accessibilityIdentifier("resources").assistantTarget(.page(.resources))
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
        }.buttonStyle(PixelPress()).assistantTarget(.page(item))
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
                .launcherAssistantControl(.hudSection,highlighted:assistantControlHighlight)
            Text("\(touchProfile.rawValue) · Обзор пальцем \(swipeSpeed.formatted()) %")
            Button("Обзор пальцем · 100%") {
                if TouchProfile.validSpeed(100) { swipeSpeed = 100 }
            }.launcherAction(look)
                .launcherAssistantControl(.swipe,highlighted:assistantControlHighlight)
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
                TouchEditor(finish: { _ in editingLayout = false }).modifier(LauncherAssistantLayer())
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
                .launcherAssistantControl(.inventory,highlighted:assistantControlHighlight)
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

    private func launcherSwitchStyle(_ kind:AssistantLauncherSwitch) -> AssistantSwitchStyle {
        AssistantSwitchStyle(kind:kind,onColor:look == .panorama ? Lagoon.blue : green,
                             highlighted:assistantControlHighlight == kind.control)
    }

    private var cameraHUDCard: some View {
        Card {
            PanelHeading(title:"Экран и камера",icon:"viewfinder")
            Toggle("Наэкранные кнопки HUD",isOn:launcherSwitchBinding(.hud))
                .toggleStyle(launcherSwitchStyle(.hud))
                .accessibilityIdentifier("touch-hud")
            Text("Скрывает джойстик и кнопки действий. Хотбар и Esc остаются доступны.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            Divider()
            VStack(alignment:.leading,spacing:6) {
                Toggle(isOn:launcherSwitchBinding(.gyro)) {
                    Label("Гироскоп",systemImage:"rotate.3d").font(.headline)
                }
                .toggleStyle(launcherSwitchStyle(.gyro))
                .accessibilityIdentifier("gyro-enabled")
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
                        .launcherAssistantControl(.horizontal,highlighted:assistantControlHighlight)
                    slider("Чувствительность по вертикали",$gyroVertical,GyroTuning.sensitivityRange,step:1)
                        .accessibilityIdentifier("gyro-sensitivity-vertical")
                        .launcherAssistantControl(.vertical,highlighted:assistantControlHighlight)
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
                .launcherAssistantControl(.actions,highlighted:assistantControlHighlight)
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
                     assistantRequest:assistantPreset == nil ? assistantControlRequest : nil,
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
                LauncherAssistantSettingsView(remoteAvailable:LauncherAssistantCloud.endpoint != nil)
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

    private func presetButton(_ control:LauncherAssistantControl, selected:Int, label:String, name:String) -> some View {
        Button {
            guard !guiding else { return }
            manualPreset = AssistantPresetChoice(browsing:control,selected:selected)
        } label: {
            HStack { Text(label); Image(systemName:"chevron.up.chevron.down").font(.caption); Spacer() }
                .padding(.horizontal,14).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                .background(Frost(radius:14)).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Lagoon.ice)
        .accessibilityLabel(name).accessibilityValue(label)
        .launcherAssistantControl(control,highlighted:assistantControlHighlight)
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
            if look == .panorama {
                presetButton(.renderScale,selected:renderScale.rawValue,label:renderScale.title,name:"Масштаб рендера")
            } else {
                Picker("Масштаб рендера",selection:$renderScale) {
                    ForEach(GameRenderScale.allCases,id:\.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }.launcherPicker(look)
                    .launcherAssistantControl(.renderScale, highlighted:assistantControlHighlight)
            }
            Text("75% — по умолчанию. 100% — полное разрешение. Меняется только разрешение окна игры, не лаунчера. Применяется при следующем запуске игры.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
    }

    @ViewBuilder private var gameMemory: some View {
        Card {
            PanelHeading(title:"Память игры",icon:"memorychip")
            if look == .panorama {
                presetButton(.memory,selected:atlasBudget.rawValue,label:atlasBudget.title,name:"Память атласа текстур")
            } else {
                Picker("Память атласа текстур",selection:$atlasBudget) {
                    ForEach(GameAtlasBudget.allCases,id:\.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }.launcherPicker(look)
                    .launcherAssistantControl(.memory,highlighted:assistantControlHighlight)
            }
            Text(atlasBudget.detail)
                .font(.footnote).foregroundStyle(PanelLook.dim)
            Text("Меньший бюджет может снизить чёткость крупных текстур. Это не лимит всей памяти игры. Применяется при следующем запуске.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        Card {
            PanelHeading(title:"Кэш звуков",icon:"speaker.wave.2")
            if look == .panorama {
                presetButton(.audio,selected:memoryProfile.rawValue,label:memoryProfile.title,name:"Лимит кэша звуков")
            } else {
                Picker("Лимит кэша звуков",selection:$memoryProfile) {
                    ForEach(GameMemoryProfile.allCases,id:\.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }.launcherPicker(look)
                    .launcherAssistantControl(.audio,highlighted:assistantControlHighlight)
            }
            let budget = memoryProfile.audioCacheMiB(physicalBytes:ProcessInfo.processInfo.physicalMemory)
            Text("Декодированные звуки: до \(budget) МБ. При меньшем лимите звуки чаще загружаются заново. Применяется при следующем запуске игры.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
    }

    @ViewBuilder private var smoothness: some View {
        Card {
            PanelHeading(title:"Плавность",icon:"speedometer")
            Toggle("ProMotion 120 Hz",isOn:launcherSwitchBinding(.fps))
                .toggleStyle(launcherSwitchStyle(.fps))
                .accessibilityIdentifier("promotion-fps")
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
