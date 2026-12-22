"""Portable Swift tests. The route harness substitutes UIKit, storage, hardware and I/O."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
ios = root / "ios"

def segment(filename, start, end):
    text = (ios / filename).read_text()
    a = text.index(start)
    return text[a:text.index(end, a)]

def run(*args):
    subprocess.run(args, cwd=root, check=True)

# On macOS, Foundation can expose the C geometry types without the Swift
# CoreGraphics overlays that provide zero, intersection and Equatable.
# Add the import only to portable test copies; Linux uses Foundation geometry.
host_geometry = "#if canImport(CoreGraphics)\nimport CoreGraphics\n#endif\n"

def host_source(directory, source):
    source = root / source
    copy = Path(directory) / source.name
    copy.write_text(host_geometry + source.read_text())
    return copy

assistant_sources = ["ios/LauncherAssistantCore.swift", "ios/LauncherAssistantInteraction.swift",
                     "ios/LauncherAssistantPlan.swift", "ios/LauncherAssistantWire.swift",
                     "ios/LauncherAssistantPublicPlan.swift", "ios/LauncherAssistantCapabilities.swift", "ios/LauncherAssistantBatch.swift",
                     "ios/LauncherAssistantAdminIntent.swift"]
run("swiftc", "-frontend", "-parse", "-swift-version", "5", *sorted(ios.glob("*.swift")))
with tempfile.TemporaryDirectory() as directory:
    binary = Path(directory) / "tests"
    common = ["swiftc", "-swift-version", "5", *(host_source(directory, source) for source in assistant_sources)]
    run(*common, host_source(directory, "tests/ios/LauncherAssistantTests.swift"), "-o", binary)
    run(binary)
    # Ship the real state transitions, permissions and command rules through the
    # compiler even where UIKit, AVFoundation and the iPhone SDK are unavailable.
    fixture = "import Foundation\n"
    fixture += segment("LauncherAssistantCloud.swift", "struct LauncherAssistantCloud", "    private struct Input") + "}\n"
    fixture += segment("LauncherAssistantReveal.swift", "enum LauncherAssistantControl", "private struct AssistantFrames")
    fixture += segment("LauncherAssistantReveal.swift", "extension AssistantTarget", "private struct AssistantAccountKey")
    fixture += segment("Host.swift", "enum GameAtlasBudget", "/// The original images")
    fixture += segment("PanoramaWorkspace.swift", "enum PanelChapter", "extension Launcher.Page")
    fixture += '''
struct Binding<Value> {
    let get: () -> Value
    let set: (Value) -> Void
    var wrappedValue: Value { get { get() } nonmutating set { set(newValue) } }
}
struct LauncherAssistantDMRequest { let nickname:String; let draft:String }
class Pointer {
    var visibleHeader = true
    func headerReady(news:Bool) -> Bool { visibleHeader }
    func clearReceipts() {}
    func record(_ text:String) {}
    var clicks = 0
    var calls: [AssistantTarget] = []
    func click() { clicks += 1 }
    func remove() {}
    func finish() {}
    func invoke(_ target:AssistantTarget,action:LauncherAssistantAction) -> String? {
        calls.append(target)
        return nil
    }
}
enum PanelLook { static let version="test" }
enum Look { case panorama, classic }
struct UIScreen { static var main = UIScreen(); var maximumFramesPerSecond = 120 }
struct MotionInput { static var shared = MotionInput(); var available = true }
struct PersonalResources { static var isInstalled = true }
enum SkinPreset { case alex }
struct SkinSelection { static func url(_ p:SkinPreset, slim:Bool) -> URL? { nil } }
struct GyroTuning { static let sensitivityRange:ClosedRange<Double> = 25...400 }
struct TouchProfile { static func validSpeed(_ speed:Double) -> Bool { speed == 100 } }
struct Model {
    var profile:ModelProfile? = ModelProfile()
    var myID:UUID? = UUID()
    var signedIn=true, working=false, configured=true, chatBlocked=false, canModerate=false
    var beforePageID:Int?, draft="", managesPermissions=false
    enum Right { case blocked }
    func allows(_ right:Right) -> Bool { false }
}
struct ModelProfile { var avatar_mode = "none" }
class Feedback { var starting=false; var benchmarkResult:Int? }
@MainActor @main final class Launcher {
    let pointer = Pointer(), feedback = Feedback()
    var page:Page?, chatModel=Model(), look = Look.panorama
    var appIsActive=true, launchBusy=false, showingChatAdmin=false, editingLayout=false, assistantEnabled=true
    var available=true, legacySelected=false, legacyReady=false, nick="Player", message=""
    var classicChatOpen=false, chatFull=false, releaseSheet:Int?, gyroDeadzone=0.02
    var dropSwitchSaves=false
    var gyroscope=false { didSet { if !dropSwitchSaves { UserDefaults.standard.set(gyroscope,forKey:"gyroEnabled") } } }
    var fast=false { didSet { if !dropSwitchSaves { UserDefaults.standard.set(fast,forKey:"hz") } } }
    var showTouchHUD=true { didSet { if !dropSwitchSaves { UserDefaults.standard.set(showTouchHUD,forKey:"touchHUD") } } }
    var swipeSpeed=180.0, gyroHorizontal=150.0, gyroVertical=120.0
    var renderScale = GameRenderScale.standard { didSet { UserDefaults.standard.set(renderScale.rawValue,forKey:"gameRenderScale") } }
    var atlasBudget = GameAtlasBudget.gameDefault { didSet { UserDefaults.standard.set(atlasBudget.rawValue,forKey:"gameAtlasBudgetMiB") } }
    var memoryProfile = GameMemoryProfile.automatic { didSet { UserDefaults.standard.set(memoryProfile.rawValue,forKey:"gameMemoryProfile") } }
    func launch() { launchBusy=true }
    func launchGame(benchmark:Bool) { feedback.starting=benchmark }
    func refresh() { available=PersonalResources.isInstalled }
    func rust(_ value:String) -> String? { value }
'''
    fixture += segment("App.swift", "    @State private var panelStep", '    @AppStorage("launcherAssistant.enabled")').replace("@State ", "")
    fixture += segment("App.swift", "    enum Page:", "    enum InventoryMode")
    fixture += segment("App.swift", "    private var guiding:", "    private var homeNoticeAlignment:")
    fixture += segment("App.swift", "    private func cancelAssistantNavigation()", "    private func classicLauncher(")
    fixture += '''
    static func main() {
        let app = Launcher()
        for look in [Look.classic,.panorama] {
            let scene = Launcher()
            scene.look = look
            precondition(scene.routeAssistant(.chatWindow(.show)).isEmpty && scene.classicChatOpen)
            precondition(scene.routeAssistant(.chatWindow(.leftSmall)).isEmpty && scene.pointer.calls.last == .chatGrabber)
            precondition(scene.routeAssistant(.chatWindow(.expand)).isEmpty && scene.chatFull)
            precondition(scene.routeAssistant(.chatWindow(.hide)).isEmpty && !scene.classicChatOpen && !scene.chatFull)
            scene.assistantDepartureBlocked = true
            precondition(!scene.routeAssistant(.chatWindow(.show)).isEmpty && !scene.guiding)
            scene.assistantDepartureBlocked = false
            precondition(scene.routeAssistant(.telegram).isEmpty)
            scene.pointer.visibleHeader = false
            scene.assistantHomeReached(scene.assistantStep!.id,true)
            precondition(!scene.pointer.calls.contains(.telegram) && !scene.guiding)
            precondition(!scene.routeAssistant(.neighborNews).isEmpty)
            scene.pointer.visibleHeader = true
            precondition(scene.routeAssistant(.telegram).isEmpty)
            scene.assistantHomeReached(scene.assistantStep!.id,true)
            precondition(scene.pointer.calls.last == .telegram && !scene.guiding)
        }
        let adminApp = Launcher()
        precondition(!adminApp.routeAssistant(.open(.adminRights)).isEmpty && !adminApp.showingChatAdmin)
        adminApp.chatModel.canModerate=true
        precondition(!adminApp.routeAssistant(.open(.adminRights)).isEmpty && !adminApp.showingChatAdmin)
        adminApp.chatModel.managesPermissions=true
        precondition(adminApp.routeAssistant(.open(.adminRights)).isEmpty && adminApp.assistantStep?.target == .admin)
        adminApp.chatModel.managesPermissions=false
        adminApp.assistantHomeReached(adminApp.assistantStep!.id,true)
        precondition(!adminApp.showingChatAdmin)
        adminApp.chatModel.managesPermissions=true
        precondition(adminApp.routeAssistant(.open(.adminRights)).isEmpty)
        adminApp.assistantHomeReached(adminApp.assistantStep!.id,true)
        precondition(adminApp.showingChatAdmin && adminApp.assistantRightsTab)
        print("PASS rights navigation checked before route and at arrival, including revoked access")
        print("PASS two home layouts, window states, private pane guard, missing Telegram/neighbor, real route with stub endpoint")
        let question = "Почему картинка не совсем чёткая?"
        precondition(LauncherAssistantCloud.canonical(question) == "почему картинка не совсем четкая")
        for text in ["Напиши текст в общий чат", "Поменяй мой ник на ABC", "ЛС Ник: Привет", "Админ заблокируй Ник"] {
            precondition(LauncherAssistantCloud.canonical(text) == nil)
        }
        print("PASS production canonical filter")
        func submit(_ phrase:String) {
            var dialog = AssistantConversation()
            guard case .perform(let action) = dialog.send(phrase,skipSafe:true,useGemma:false) else { fatalError(phrase) }
            precondition(app.routeAssistant(action).isEmpty && app.guiding)
        }
        let viewport = CGRect(x:0,y:0,width:820,height:360)
        for look in [Look.classic,.panorama] {
            app.look = look
            for source:Page? in [nil,.settings,.catalog] {
                for command in ["Открой управление","Включи управление"] {
                    app.page = source
                    submit(command)
                    if source != nil {
                        let close = app.panelStep!.id
                        app.assistantPanelReached(close,true)
                        let pending = app.assistantDeferred!
                        app.assistantPanelReached(close,true)
                        var gate = AssistantHomeGate()
                        for _ in 0..<25 { precondition(!gate.observe(nil)) }
                        precondition(!gate.observe(.zero) && !gate.observe(viewport) && !gate.observe(nil))
                        precondition(!gate.observe(viewport) && gate.observe(viewport))
                        app.resumeAssistantNavigation(UUID())
                        precondition(app.assistantStep == nil && app.assistantDeferred?.id == pending.id)
                        app.resumeAssistantNavigation(pending.id)
                        app.resumeAssistantNavigation(pending.id)
                    }
                    precondition(app.assistantStep?.target == .page(.controls))
                    app.assistantHomeReached(app.assistantStep!.id,true)
                    precondition(app.page == .controls && app.assistantNotice.isEmpty && app.guiding)
                    app.assistantPanelAppeared(.catalog)
                    precondition(app.guiding)
                    app.assistantPanelAppeared(.controls)
                    precondition(!app.guiding && app.assistantNotice.contains("Управление") && !app.gyroscope)
                }
                print("PASS controls from",source?.rawValue ?? "home",look,"both phrases, acknowledgement before success")
            }
        }
        app.page = .settings
        submit("Открой управление")
        app.assistantPanelReached(app.panelStep!.id,true)
        let abandoned = app.assistantDeferred!.id
        app.assistantTimedOut()
        app.resumeAssistantNavigation(abandoned)
        precondition(app.page == nil && !app.guiding && app.assistantNotice.contains("не готов"))
        precondition(app.retrySection == .controls)
        app.retryAssistantOpening()
        precondition(app.guiding && app.retrySection == nil)
        app.assistantHomeReached(app.assistantStep!.id,false)
        precondition(!app.guiding && app.page == nil)
        submit("Открой управление")
        app.assistantHomeReached(app.assistantStep!.id,true)
        app.assistantTimedOut()
        app.assistantPanelAppeared(.controls)
        precondition(!app.guiding && !app.assistantNotice.contains("Открыто") && app.page == nil && app.retrySection == .controls)
        app.page = .catalog
        submit("Открой управление")
        app.assistantPanelReached(app.panelStep!.id,true)
        let stoppedID = app.assistantDeferred!.id
        app.pauseAssistant()
        app.resumeAssistantNavigation(stoppedID)
        precondition(!app.guiding && app.page == nil)
        print("PASS cancelled, timed out, missing or late destination, next route unlocked")
        var dialog = AssistantConversation()
        precondition(dialog.send("Открой свёрнутое меню слева сверху и поменяй ник на Mega898",skipSafe:true,useGemma:false) == .display)
        let profile = dialog.confirm(dialog.pending.proposal!.id)!
        precondition(app.routeAssistant(profile).isEmpty && app.assistantStep?.target == .profileMenu)
        app.assistantHomeReached(app.assistantStep!.id,true)
        precondition(app.assistantStep?.target == .quickNick)
        app.assistantHomeReached(app.assistantStep!.id,true)
        precondition(!app.guiding && app.page == nil && app.nick == "Player" && app.pointer.calls.suffix(2) == [.profileMenu,.quickNick])
        submit("Открой дополнения, введи Orbital Laser в поиск и установи")
        app.assistantHomeReached(app.assistantStep!.id,true)
        app.assistantPanelReached(app.panelStep!.id,true)
        app.assistantPanelReached(app.panelStep!.id,true)
        precondition(!app.guiding && app.pointer.calls.suffix(2) == [.addon(.mods),.catalogSearch])
        precondition(!app.pointer.calls.contains(.install("built-in:orbital")))
        print("PASS typed profile draft and search plan stop before save/install")
        for look in [Look.classic, .panorama] {
            app.look = look
            for source in [Page.settings, .catalog, .resources, .news, .profile, .assistant, .controls, .assistantDM] {
                app.page = source
                app.gyroscope = false
                precondition(app.routeAssistant(.gyroEnabled(true)).isEmpty && app.guiding)
                precondition(app.panelStep?.target == .close)
                app.assistantPanelReached(app.panelStep!.id,true)
                precondition(app.page == nil && app.guiding)
                app.resumeAssistantNavigation(app.assistantDeferred!.id)
                let destination:Page = look == .classic ? .controls : .settings
                precondition(app.assistantStep?.target == .page(destination))
                app.assistantHomeReached(app.assistantStep!.id,true)
                precondition(app.page == destination && !app.gyroscope)
                let request = app.assistantControlRequest!
                app.finishLauncherAssistantControl(request,true)
                precondition(app.gyroscope && !app.guiding)
                app.gyroscope = false
                app.finishLauncherAssistantControl(request,true)
                precondition(!app.gyroscope)
            }
        }
        app.look = .panorama
        for start:Page? in [nil,.catalog,.settings,.resources,.profile,.controls,.assistant] {
            func route(_ action:LauncherAssistantAction) {
                app.page = start
                precondition(app.routeAssistant(action).isEmpty)
                if start != nil {
                    app.assistantPanelReached(app.panelStep!.id,true)
                    app.resumeAssistantNavigation(app.assistantDeferred!.id)
                }
                if let home = app.assistantStep { app.assistantHomeReached(home.id,true) }
            }
            route(.appearance(.eyes))
            precondition(app.page == .assistant && app.panelStep?.target == .appearance(.eyes))
            let style = app.panelStep!.id
            app.assistantPanelReached(style,true)
            let count = app.pointer.calls.count
            app.assistantPanelReached(style,true)
            precondition(app.pointer.calls.count == count && app.assistantNotice.contains("Глазастик") && !app.guiding)
            route(.controlsPage(.inventory))
            precondition(app.page == .controls && app.assistantControlRequest?.chapter == .inventory)
            app.finishLauncherAssistantControl(app.assistantControlRequest!,true)
            precondition(!app.guiding && app.assistantNotice.contains("Инвентарь"))
            route(.skinPicker)
            precondition(app.assistantStep?.target == .page(.profile))
            app.assistantHomeReached(app.assistantStep!.id,true)
            precondition(app.page == .profile && app.assistantControlRequest?.chapter == .skin)
            app.finishLauncherAssistantControl(app.assistantControlRequest!,true)
            precondition(!app.guiding && app.pointer.calls.last == .control(.skinPNG))
            route(.open(.resources))
            app.assistantPanelAppeared(.resources)
            precondition(app.page == .resources && !app.guiding)
            route(.open(.chat))
            precondition(app.assistantChatRequest != nil && !app.guiding)
            route(.home)
            precondition(app.page == nil && !app.guiding && app.assistantHomeRequest != nil)
            app.page = start
            precondition(app.routeAssistant(.open(.catalog)).isEmpty)
            let old = app.panelStep?.id ?? app.assistantStep!.id
            app.appIsActive = false
            app.stopAssistant("Лаунчер приостановлен. Действие отменено.")
            app.assistantPanelReached(old,true)
            app.assistantHomeReached(old,true)
            precondition(!app.guiding && app.page == start)
            app.appIsActive = true
        }
        print("PASS 7 origins × appearance, inventory, PNG handoff, resources, chat, home, interruption with stale callback (UI endpoints simulated)")
        print("PASS 16 source/appearance routes, reveal before mutation, replay blocked")
        func reveal(_ action:LauncherAssistantAction) -> LauncherAssistantControlRequest {
            app.page=nil
            precondition(app.routeAssistant(action).isEmpty)
            app.assistantHomeReached(app.assistantStep!.id,true)
            return app.assistantControlRequest!
        }
        // Test the launcher's typed command entry through home, destination
        // and actual reached callback; only measured UI geometry is simulated.
        UIScreen.main.maximumFramesPerSecond = 120
        let toggles: [(AssistantLauncherSwitch,LauncherAssistantAction,LauncherAssistantAction)] = [
            (.fps,.fps(120),.fps(60)), (.gyro,.gyroEnabled(true),.gyroEnabled(false)), (.hud,.hud(true),.hud(false))]
        for look in [Look.classic,.panorama] {
            app.look = look
            for (kind,on,off) in toggles {
                let binding = app.launcherSwitchBinding(kind)
                binding.wrappedValue = false
                var req = reveal(on)
                precondition(req.target == .switchThumb(kind) && !binding.wrappedValue)
                precondition(app.page == (kind == .fps || look == .panorama ? .settings : .controls))
                let count = app.pointer.clicks
                app.finishLauncherAssistantControl(req,true)
                precondition(binding.wrappedValue && UserDefaults.standard.bool(forKey:kind.storageKey))
                precondition(app.pointer.clicks == count + 1 && !app.guiding)
                req = reveal(on)
                let stillOn = app.pointer.clicks
                app.finishLauncherAssistantControl(req,true)
                precondition(binding.wrappedValue && app.pointer.clicks == stillOn)
                req = reveal(off)
                let clipped = app.pointer.clicks
                app.finishLauncherAssistantControl(req,false)
                precondition(binding.wrappedValue && app.pointer.clicks == clipped && !app.guiding)
                req = reveal(off)
                app.pauseAssistant()
                let stale = app.pointer.clicks
                app.finishLauncherAssistantControl(req,true)
                precondition(binding.wrappedValue && app.pointer.clicks == stale && !app.guiding)
                req = reveal(off)
                let active = app.pointer.clicks
                app.finishLauncherAssistantControl(req,true)
                precondition(!binding.wrappedValue && (UserDefaults.standard.object(forKey:kind.storageKey) as? Bool) == false)
                precondition(app.pointer.clicks == active + 1 && !app.guiding)
                if kind != .fps {
                    let stored = UserDefaults.standard.bool(forKey:kind.storageKey)
                    app.dropSwitchSaves = true
                    app.finishLauncherAssistantControl(reveal(on),true)
                    precondition(!app.guiding && app.assistantNotice.contains("не подтверждено"))
                    precondition(UserDefaults.standard.bool(forKey:kind.storageKey) == stored)
                    app.dropSwitchSaves = false
                    binding.wrappedValue = false
                }
            }
        }
        let show = reveal(.showGyroscope)
        let showClicks = app.pointer.clicks
        precondition(show.target == .switchThumb(.gyro))
        app.finishLauncherAssistantControl(show,true)
        precondition(!app.gyroscope && !app.guiding && app.pointer.clicks == showClicks)
        let blur = reveal(.gyroEnabled(true))
        app.chatModel.myID = UUID()
        let blurClicks = app.pointer.clicks
        app.finishLauncherAssistantControl(blur,true)
        precondition(!app.gyroscope && !app.guiding && app.pointer.clicks == blurClicks)
        print("PASS 3 thumb routes × both layouts, storage read-back, no-op/show-only, clipped/paused/changed account")
        app.look = .panorama
        app.finishLauncherAssistantControl(reveal(.gyroEnabled(true)),false)
        precondition(!app.gyroscope && !app.guiding)
        let stale = reveal(.gyroEnabled(true))
        app.stopAssistant("Отмена")
        app.finishLauncherAssistantControl(stale,true)
        precondition(!app.gyroscope && !app.guiding)
        let interrupted = reveal(.sensitivity100(.swipe))
        app.page = .news
        app.finishLauncherAssistantControl(interrupted,true)
        precondition(app.swipeSpeed == 180 && !app.guiding)
        let stopped = reveal(.sensitivity100(.swipe))
        app.pauseAssistant()
        app.finishLauncherAssistantControl(stopped,true)
        precondition(app.swipeSpeed == 180 && !app.guiding)
        app.finishLauncherAssistantControl(reveal(.sensitivity100(.swipe)),true)
        let actual = app.assistantNotice
        app.pauseAssistant()
        precondition(app.assistantNotice == actual)
        precondition(app.swipeSpeed == 100 && app.gyroHorizontal == 150 && app.gyroVertical == 120 && app.renderScale == .standard)
        app.finishLauncherAssistantControl(reveal(.benchmark(start:false)),true)
        precondition(!app.feedback.starting && !app.guiding)
        let pending = reveal(.benchmark(start:true))
        PersonalResources.isInstalled = false
        app.finishLauncherAssistantControl(pending,true)
        precondition(!app.feedback.starting && !app.guiding)
        PersonalResources.isInstalled = true
        app.finishLauncherAssistantControl(reveal(.benchmark(start:true)),true)
        precondition(app.feedback.starting && !app.guiding)
        app.page = nil
        UIScreen.main.maximumFramesPerSecond = 60
        precondition(!app.routeAssistant(.fps(120)).isEmpty && !app.guiding && !app.fast)
        app.chatModel.draft = "Existing"
        precondition(!app.routeAssistant(.publicChat(text:"Test",send:true)).isEmpty && !app.guiding)
        app.chatModel.draft = ""
        precondition(app.routeAssistant(.publicChat(text:"Test",send:true)).isEmpty)
        app.assistantHomeReached(app.assistantStep!.id,true)
        app.assistantHomeReached(app.assistantStep!.id,true)
        app.chatModel.myID = UUID()
        app.assistantHomeReached(app.assistantStep!.id,true)
        precondition(!app.pointer.calls.contains(.send) && !app.guiding)
        print("PASS cancel/unlock, missing target, gyro read-only, sensitivity, benchmark, FPS, draft and account guards")
        let find = LauncherAssistantAction.search(AssistantSearch(tab:.mods,query:"Orbital Laser",install:false))
        precondition(app.routeAssistant(find).isEmpty)
        app.assistantHomeReached(app.assistantStep!.id,true)
        precondition(app.page == .catalog && app.panelStep?.target == .addon(.mods))
        app.assistantPanelReached(app.panelStep!.id,true)
        precondition(app.panelStep?.target == .catalogSearch)
        app.assistantPanelReached(app.panelStep!.id,true)
        precondition(!app.guiding && app.pointer.calls.suffix(2) == [.addon(.mods),.catalogSearch])
        app.beginAssistantInstall("source:id")
        let install = app.panelStep!.id
        app.pauseAssistant()
        app.assistantPanelReached(install,true)
        precondition(!app.guiding && !app.pointer.calls.contains(.install("source:id")))
        app.page = nil
        app.renderScale = .balanced
        app.page = .settings
        let manual = AssistantPresetChoice(browsing:.renderScale,selected:65)!
        app.manualPreset = manual
        app.choosePresetRow(manual,75,true)
        precondition(app.renderScale.rawValue == 75 && app.manualPreset == nil)
        app.renderScale = .balanced
        let first = reveal(.renderScale(50))
        app.finishLauncherAssistantControl(first,true)
        let staleChoice = app.assistantPreset!
        precondition(app.renderScale.rawValue == 65 && staleChoice.value == 50 && app.guiding)
        app.pauseAssistant()
        app.finishAssistantPreset(staleChoice,50,true)
        precondition(!app.guiding && app.renderScale.rawValue == 65)
        app.finishLauncherAssistantControl(reveal(.renderScale(50)),true)
        app.finishAssistantPreset(staleChoice,50,true)
        precondition(app.guiding && app.renderScale.rawValue == 65)
        app.finishAssistantPreset(app.assistantPreset!,50,false)
        precondition(!app.guiding && app.renderScale.rawValue == 65)
        app.finishLauncherAssistantControl(reveal(.renderScale(50)),true)
        app.finishAssistantPreset(app.assistantPreset!,75,true)
        precondition(!app.guiding && app.renderScale.rawValue == 65)
        app.finishLauncherAssistantControl(reveal(.renderScale(50)),true)
        let chosen = app.assistantPreset!
        app.finishAssistantPreset(chosen,50,true)
        precondition(!app.guiding && app.renderScale.rawValue == 50 && UserDefaults.standard.integer(forKey:"gameRenderScale") == 50)
        print("PASS 65 → visible choice 50 → persisted 50, pause and stale/wrong/missing option refused")
        app.finishLauncherAssistantControl(reveal(.audioCache(32)),true)
        app.finishAssistantPreset(app.assistantPreset!,32,true)
        precondition(app.memoryProfile == .medium && !app.guiding)
        app.finishLauncherAssistantControl(reveal(.atlas(128)),true)
        app.finishAssistantPreset(app.assistantPreset!,128,true)
        precondition(app.atlasBudget == .balanced && !app.guiding)
        print("PASS search-only route, install paused before invocation, audio cache and atlas presets")
        let chain = LauncherAssistantAction.batch([.quickProfile("Player228"),.fps(120),.renderScale(50),.launch])
        app.look = .panorama
        app.page = nil
        app.feedback.starting = false
        precondition(!app.routeAssistant(chain).isEmpty && !app.guiding)
        UIScreen.main.maximumFramesPerSecond = 120
        func hit(_ target:AssistantTarget) {
            precondition(app.assistantStep?.target == target)
            app.assistantHomeReached(app.assistantStep!.id,true)
        }
        func advance() {
            app.advanceAssistantLeg(app.nextAssistantLeg!.id)
            if let close = app.panelStep {
                precondition(close.target == .close)
                app.assistantPanelReached(close.id,true)
                app.resumeAssistantNavigation(app.assistantDeferred!.id)
            }
        }
        for stop in ["noSave","pause","noTarget","overwritten","ok"] {
            app.page = nil
            app.nick = "Original"
            app.fast = false
            app.renderScale = .standard
            precondition(app.routeAssistant(chain).isEmpty && app.guiding)
            hit(.profileMenu)
            hit(.quickNick)
            // Mimic the binding write by the real checkmark, tested below.
            if stop != "noSave" { app.nick = "Player228" }
            hit(.quickSave)
            if stop == "noSave" { precondition(!app.guiding && !app.fast && !app.launchBusy); continue }
            advance()
            hit(.page(.settings))
            app.finishLauncherAssistantControl(app.assistantControlRequest!,true)
            precondition(app.fast && app.guiding)
            if stop == "pause" {
                let stale = app.nextAssistantLeg!.id
                app.pauseAssistant()
                app.advanceAssistantLeg(stale)
                precondition(!app.guiding && !app.launchBusy && app.assistantNotice.contains("120 FPS"))
                continue
            }
            advance()
            hit(.page(.settings))
            app.finishLauncherAssistantControl(app.assistantControlRequest!,stop != "noTarget")
            if stop == "noTarget" { precondition(!app.guiding && !app.launchBusy); continue }
            precondition(app.renderScale == .standard && app.assistantPreset?.value == 50)
            app.finishAssistantPreset(app.assistantPreset!,50,true)
            precondition(app.renderScale.rawValue == 50 && app.guiding)
            advance()
            if stop == "overwritten" { app.fast = false }
            hit(.play)
            precondition(!app.guiding && app.launchBusy == (stop == "ok"))
        }
        print("PASS four-stage route via launcher handlers, 60 Hz guard, failed save, pause + late step, missing target, overwritten FPS and one launch stub")

    }
}
'''
    harness = Path(directory) / "Harness.swift"
    harness.write_text(host_geometry + fixture)
    run(*common, harness, "-o", binary)
    run(binary)
    # Exercise the actual UI endpoint bodies with in-memory catalog/profile
    # state. Stop at the installer boundary; never download a package here.
    endpoints = '''
import Foundation
@main final class EndpointFixture {
    struct Tab { let assistantTab = AssistantAddon.mods }
    struct Key: Equatable { var tab = Tab(); var query:String; var revision = 0
        static func == (l:Self,r:Self) -> Bool { l.revision == r.revision && l.query == r.query }
    }
    enum State { case missing, installed }
    struct CatalogEntry {
        let listID:String
        var id:String { listID }
        let title = "Orbital Laser"
        func canInstall(in:Tab) -> Bool { false }
    }
    static let orbitalEntry = CatalogEntry(listID:"built-in:orbital")
    let tab = Tab()
    var prefixes:[String] = [], changes = 0
    var typed:String? { didSet { if let typed, !typed.isEmpty { prefixes.append(typed) } } }
    var query = "" { didSet { changes += 1 } }
    var key:Key { Key(query:query) }
    var assistantSearch: AssistantSearch?, searchToken: UUID?
    var confirmedKey: Key?, selectedResult:String?, working:String?, assistantOutcome:String?
    var importing = false, assistantEnabled = true, reduced = false, fetching = false, pageLoading = false
    var showsPinnedOrbital = true, entries:[CatalogEntry] = [], orbitalState = State.missing
    var nextOffset:Int?
    func installedAlready(_ item:CatalogEntry) -> Bool { orbitalState != .missing }
    var assistantPointer:EndpointFixture? { nil }
    func reportCatalog(_ text:String) {}
    func install(_ item:CatalogEntry,assistant:Bool) { working = item.listID }
    var nick = "Original", draft = "Original", issue:String?, editing = false, embeddedExpanded = true
    var saves = 0
    func didSaveNick() { saves += 1 }
    func validateNick(_ value:String) -> String? { value == "Mega898" ? value : nil }
    func stage(_ action:LauncherAssistantAction) -> String? {
'''
    endpoints += segment("PlayerSkins.swift","                    guard case .quickProfile(let name?)","\n                }\n            Button(action:saveNick)")
    endpoints += '\n    }\n' + segment("PlayerSkins.swift", "    private func saveNick()", "    private func saveSkin(")
    endpoints += segment("Catalog.swift", "    private func cancelAssistantSearch()", "    private func sourceLabel(")
    endpoints += segment("Catalog.swift","    private func assistantInstall(", "    @ViewBuilder private var assistantMatches")
    endpoints += '    func loaded(failures:[String] = []) {\n        let request = key\n        fetching = false\n'
    endpoints += segment("Catalog.swift","        if let search = assistantSearch, search.query == request.query", "        #if HORIZON_CATALOG_TEST")
    endpoints += '''
    }
    static func main() async {
        let ui = EndpointFixture()
        let plan = LauncherAssistantCore.resolve("Открой дополнения, введи Orbital Laser в поиск и установи")
        guard case .propose(let request) = plan else { fatalError() }
        precondition(ui.beginAssistantSearch(request.action) == nil)
        await ui.typeSearch()
        precondition(ui.changes == 1 && ui.query == orbitalEntry.title)
        precondition(ui.prefixes == (1...ui.query.count).map { String(ui.query.prefix($0)) })
        ui.entries = [CatalogEntry(listID:"other")]
        ui.loaded()
        precondition(ui.selectedResult == nil)
        ui.entries = []
        ui.loaded(failures:["offline"])
        precondition(ui.selectedResult == nil)
        ui.loaded()
        let action = LauncherAssistantAction.installSelected(orbitalEntry.listID)
        precondition(ui.selectedResult == orbitalEntry.listID)
        precondition(ui.assistantInstall(orbitalEntry,action) != nil && ui.working == nil)
        ui.confirmedKey = ui.key
        ui.confirmedKey?.revision = 1
        precondition(ui.assistantInstall(orbitalEntry,action) != nil && ui.working == nil)
        ui.confirmedKey = ui.key
        ui.orbitalState = .installed
        precondition(ui.assistantInstall(orbitalEntry,action) != nil && ui.working == nil)
        ui.orbitalState = .missing
        precondition(ui.assistantInstall(orbitalEntry,action) == nil && ui.working == orbitalEntry.listID)
        precondition(ui.assistantInstall(orbitalEntry,action) != nil)
        print("PASS catalog endpoint: 13 prefixes, one query change, ambiguous/failed load, confirmation, revision, recheck, single installer call (stub)")
        let nick = LauncherAssistantAction.quickProfile("Mega898")
        ui.draft = "Old edit"
        precondition(ui.stage(nick) != nil && ui.draft == "Old edit")
        ui.draft = ui.nick
        ui.embeddedExpanded = false
        precondition(ui.stage(nick) != nil)
        ui.embeddedExpanded = true
        precondition(ui.stage(nick) == nil && ui.draft == "Mega898" && ui.nick == "Original" && ui.saves == 0)
        ui.saveNick()
        precondition(ui.nick == "Mega898" && ui.saves == 1)
        print("PASS quick profile endpoint: collapsed and dirty guards, draft, explicit save (in-memory)")
    }
}
'''
    harness.write_text(host_geometry + endpoints)
    run(*common, harness, "-o", binary)
    run(binary)
    # Exercise the production cloud and quota entry points, intercepting only
    # the plist, preferences suite and bytes(for:) to keep these tests offline.
    transport = (ios / "LauncherAssistantCloud.swift").read_text()
    transport = transport.replace('Bundle.main.object(forInfoDictionaryKey:"HorizonAssistantEndpoint") as? String',
                                  'Fixture.endpoint')
    transport = transport.replace("UserDefaults.standard","Fixture.defaults")
    transport = transport.replace("session.bytes(for:request)", "Fixture.bytes(request)")
    assert "session.bytes(" not in transport
    transport += r'''
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@main enum Fixture {
    static let suite = UUID().uuidString
    static let defaults = UserDefaults(suiteName:suite)!
    static let endpoint:String? = "https://offline-fixture.workers.dev/v1/assistant"
    static var status = 200, calls = 0
    static var mime = "application/json; charset=utf-8"
    static var reply = #"{"kind":"answer","text":"Проверь настройки."}"#
    static var lastVersion = 0, lastPhrase = ""
    static func bytes(_ r:URLRequest) async throws -> (AsyncStream<UInt8>,URLResponse) {
        if status == -1 { throw URLError(.notConnectedToInternet) }
        if status == -2 { throw URLError(.timedOut) }
        calls += 1
        let url = r.url!
        precondition(url.host == "offline-fixture.workers.dev")
        if r.httpMethod == "GET" {
            precondition(url.path == "/v1/quota" && r.httpBody == nil)
        } else {
            precondition(["/v1/assistant","/v3/assistant"].contains(url.path) && r.httpMethod == "POST")
            let obj = try JSONSerialization.jsonObject(with:r.httpBody!) as! [String:Any]
            precondition(obj.count == 3 && obj["consent"] as? Bool == true)
            lastVersion = obj["version"] as! Int
            lastPhrase = obj["phrase"] as! String
            precondition((url.path == "/v3/assistant") == (lastVersion == 3))
            precondition(r.timeoutInterval == (lastVersion >= 2 ? 18 : 8))
        }
        if url.path == "/v3/assistant", status == 404 {
            let buffer = Data(#"{"kind":"fallback","reason":"not_found"}"#.utf8)
            return (AsyncStream { c in for b in buffer { c.yield(b) }; c.finish() },
                HTTPURLResponse(url:url,statusCode:404,httpVersion:nil,headerFields:["Content-Type":"application/json"])!)
        }
        var response = reply
        if let preview = ProcessInfo.processInfo.environment["HPE_PREVIEW_FIXTURE"],
           r.httpMethod == "POST", status == 200,
           lastVersion == 3 || lastPhrase.hasPrefix("открой ") || lastPhrase.hasPrefix("установи текстуры ") ||
           lastPhrase.contains("promotion 120 fps") || lastPhrase.contains("name_slot|") {
            let child = Process(), input = Pipe(), output = Pipe()
            child.executableURL = URL(fileURLWithPath:"/usr/bin/env")
            child.arguments = ["node","scripts/assistant-preview-fixture.mjs",preview]
            child.standardInput = input
            child.standardOutput = output
            let fixture = ["input":try JSONSerialization.jsonObject(with:r.httpBody!), "answer":reply] as [String:Any]
            try child.run()
            input.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject:fixture))
            input.fileHandleForWriting.closeFile()
            response = String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
            child.waitUntilExit()
            precondition(child.terminationStatus == 0,"Worker fixture rejected request")
        }
        let stream = AsyncStream<UInt8> { continuation in
            for byte in response.utf8 { continuation.yield(byte) }
            continuation.finish()
        }
        return (stream,HTTPURLResponse(url:url,statusCode:status == 404 && url.path == "/v1/assistant" ? 200 : status,httpVersion:nil,headerFields:["Content-Type":mime])!)
    }
    static func main() async {
        defer { defaults.removePersistentDomain(forName:suite) }
        defaults.set(true,forKey:"launcherAssistant.enabled")
        let ask = LauncherAssistantCloud.resolve
        let question = "Почему картинка не совсем чёткая?"
        let initial = AssistantChatMode.restored(defaults)
        precondition(initial == .gemma && initial.access(consent:false,available:true) == .consentRequired)
        precondition(initial.access(consent:true,available:false) == .unavailable)
        var surface = AssistantInteraction()
        precondition(surface.surface == .closed)
        precondition(surface.tap(.settings,inPlace:true,capture:.idle) == .showText)
        precondition(surface.surface == .chat && calls == 0)
        _ = await ask(question)
        _ = await LauncherAssistantCloud.fetchQuota()
        precondition(calls == 0)
        defaults.set(true,forKey:"launcherAssistant.remoteEnabled")
        precondition(AssistantChatMode.restored(defaults).access(consent:true,available:true) == .gemma)
        defaults.set(AssistantChatMode.local.rawValue,forKey:AssistantChatMode.key)
        surface.close()
        _ = surface.tap(.circle,inPlace:false,capture:.idle)
        let reopened = AssistantChatMode.restored(UserDefaults(suiteName:suite)!)
        precondition(reopened == .local && reopened.access(consent:true,available:true) == .local)
        _ = await ask(question)
        _ = await LauncherAssistantCloud.fetchQuota()
        precondition(calls == 0)
        defaults.set(AssistantChatMode.gemma.rawValue,forKey:AssistantChatMode.key)
        precondition(AssistantChatMode.restored(UserDefaults(suiteName:suite)!) == .gemma)
        precondition(calls == 0)
        print("PASS startup closed, Gemma tab without consent, explicit local persists on reopen, stored permission alone makes no HTTP")
        guard case .answer = await ask(question) else { fatalError("v1 answer") }
        precondition(lastVersion == 1 && calls == 1)
        guard case .answer = await ask("Где сайт и Telegram проекта?") else { fatalError("v2 answer") }
        precondition(lastVersion == 2 && calls == 2)
        for text in ["Заблокируй игрока TestName", "ЛС TestName: Привет", "Мой пароль TestName"] { _ = await ask(text) }
        precondition(calls == 2)
        _ = await ask("Отправь в общий чат TestName")
        precondition(calls == 3 && lastPhrase == "отправь в общий чат message_slot")
        reply = #"{"kind":"sequence","plans":[[{"kind":"open","section":"quickProfile"},{"kind":"stageName","slot":"name"}],[{"kind":"open","section":"settings"},{"kind":"control","id":"settings.fps","value":"120"}]]}"#
        let dual = "Поменяй ник игрока на Player228 и включи 120 Гц"
        var chat = AssistantConversation()
        guard case .resolve(let id) = chat.send(dual,skipSafe:true,useGemma:true) else { fatalError() }
        let answer = await ask(chat.requestText!)
        precondition(chat.receive(answer,id:id) && chat.pending.proposal?.action.steps == [.quickProfile("Player228"),.fps(120)])
        precondition(lastPhrase == "поменяй ник игрока на name_slot|включи promotion 120 fps")
        for (code,expected) in [(-1,LauncherAssistantCloud.Problem.network),(-2,.slow),(503,.server),(400,.unsupported),(429,.limited)] {
            status = code
            do { _ = try await LauncherAssistantCloud.checked(question); fatalError() }
            catch { precondition(error as? LauncherAssistantCloud.Problem == expected) }
        }
        status = 200
        reply = #"{"kind":"plan","steps":[{"kind":"open","section":"settings"},{"kind":"control","id":"settings.fps","value":"120"}]}"#
        for phrase in ["Включи ProMotion сто двадцать FPS","Включи ProMotion 120 FPS","Привет, нажми „Настройки“ и включи ProMotion 120 FPS","Здравствуй, активируй про моушен сто двадцать герц","Включи про нолшен","Включи ноушен","Активируй про ноушен"] {
            var c = AssistantConversation()
            guard case .resolve(let ticket) = c.send(phrase,skipSafe:true,useGemma:true) else { fatalError() }
            let result = await ask(c.requestText!)
            precondition(lastPhrase == "включи promotion 120 fps" && lastVersion == 2)
            precondition(c.receive(result,id:ticket) && c.pending.proposal?.action == .fps(120))
            precondition(c.takeGemmaSafeAction() == .fps(120))
            precondition(c.takeGemmaSafeAction() == nil && c.pending.proposal == nil)
        }
        print("PASS dictation and typed FPS through conversation and mocked HTTP, settings before FPS, cancellation and four failure classes")
        let exactChain = "Поставь масштаб рендера на 50%, установи лимит 60 FPS и запусти игру."
        let renderFirst = [["kind":"open","section":"settings"],["kind":"renderScale","slot":"percent"]]
        let fpsNext = [["kind":"open","section":"settings"],["kind":"control","id":"settings.fps","value":"60"]]
        let launchLast = [["kind":"open","section":"home"],["kind":"control","id":"home.play","value":"start"]]
        let ordered = [renderFirst,fpsNext,launchLast]
        reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"sequence","plans":ordered] as [String:Any]),as:UTF8.self)
        var chainChat = AssistantConversation()
        guard case .resolve(let chainTicket) = chainChat.send(exactChain,skipSafe:true,useGemma:true),
              let normalizedChain = chainChat.requestText else { fatalError("missing exact chain request") }
        precondition(chainChat.pending.proposal == nil)
        let chainReply = await ask(normalizedChain)
        precondition(lastVersion == 2 && lastPhrase == "поставь масштаб рендера на percent_slot|поставь 60 fps|запусти игру")
        precondition(AssistantPlanWire.validateBatch([renderFirst,[["kind":"open","section":"settings"]],launchLast],for:normalizedChain) == nil)
        precondition(AssistantPlanWire.validateBatch([renderFirst,launchLast,fpsNext],for:normalizedChain) == nil)
        precondition(chainChat.receive(chainReply,id:chainTicket))
        precondition(chainChat.pending.proposal?.action.steps == [.renderScale(50),.fps(60),.launch])
        chainChat.cancel()
        precondition(chainChat.pending.proposal == nil)
        print("PASS reported render 50% / 60 FPS / launch chain; missing or reordered settings rejected; cancellation clears proposal")
        precondition(AssistantBatch.parts("включи 120 FPS, затем нажми   играть") == ["включи 120 FPS","нажми   играть"])
        precondition(AssistantBatch.parts("включи 120 FPS и играть") == ["включи 120 FPS","играть"])
        let highFPS = [["kind":"open","section":"settings"],["kind":"control","id":"settings.fps","value":"120"]]
        reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"sequence","plans":[highFPS,launchLast]] as [String:Any]),as:UTF8.self)
        for phrase in [
            "Включи ProMotion 120 FPS, а затем Играть",
            "Включи бенчмарк ... нет, поменяй режим ... нет-нет-нет, включи ProMotion, затем нажми играть",
            "Включи бенчмарк нет нет запусти игру, точнее, активируй Про Моушен и запусти игру",
            "Запусти бенчмарк. Я передумал, включи промоушн, потом нажми Играть."
        ] {
            var c = AssistantConversation()
            guard case .resolve(let ticket) = c.send(phrase,skipSafe:true,useGemma:true),
                  let input = c.requestText else { fatalError("no plan request for corrected phrase") }
            precondition(!input.lowercased().contains("бенчмарк") && c.pending.proposal == nil)
            precondition(!input.lowercased().contains("поменяй режим"))
            let result = await ask(input)
            let expectedTail = input.lowercased().contains("нажми") ? "нажми играть" : (phrase.contains("а затем") ? "играть" : "запусти игру")
            precondition(lastVersion == 2 && lastPhrase == "включи promotion 120 fps|" + expectedTail,
                         "fixture: \(phrase); normalized: \(input); wire v\(lastVersion): \(lastPhrase)")
            precondition(c.receive(result,id:ticket) && c.pending.proposal?.action.steps == [.fps(120),.launch])
            precondition(c.takeGemmaSafeAction() == nil)
            c.cancel()
            precondition(c.pending.proposal == nil)
            precondition(!c.receive(result,id:ticket))
        }
        let voiceStyle = "Поставь масштаб рендера на пятьдесят процентов, установи лимит шестьдесят FPS и запусти игру"
        reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"sequence","plans":ordered] as [String:Any]),as:UTF8.self)
        var voiceStyleChat = AssistantConversation()
        guard case .resolve(let voiceID) = voiceStyleChat.send(voiceStyle,skipSafe:false,useGemma:true),
              let voiceInput = voiceStyleChat.requestText else { fatalError("spoken values failed") }
        let voiceResult = await ask(voiceInput)
        precondition(lastPhrase == "поставь масштаб рендера на percent_slot|поставь 60 fps|запусти игру")
        precondition(voiceStyleChat.receive(voiceResult,id:voiceID))
        precondition(voiceStyleChat.pending.proposal?.action.steps == [.renderScale(50),.fps(60),.launch])
        let beforeClarification = calls
        for phrase in [
            "Поставь масштаб рендера на пятьдесят процентов, установи лимит шестьдесят процентов и запусти игру",
            "Установи лимит FPS на 60%, затем нажми играть",
            "Включи бенчмарк, нет, режим",
            "Включи бенчмарк, если ресурсы готовы, нет, запусти игру",
            "Напиши в общий чат нет, запусти игру"
        ] {
            var c = AssistantConversation()
            precondition(c.send(phrase,skipSafe:true,useGemma:true) == .display)
            precondition(c.requestText == nil && c.pending.proposal == nil)
        }
        precondition(calls == beforeClarification)
        if case .proceed(let text, let corrected) = AssistantDictation.preflight("Не включай ProMotion и не запускай игру") {
            precondition(!corrected && text.hasPrefix("Не"))
        } else { fatalError("ordinary negation must not be rewritten") }
        precondition(AssistantBatch.mayAutoRunGemma(.batch([.open(.settings),.fps(120),.renderScale(50)])))
        for protected in [LauncherAssistantAction.launch,.installSelected("Orbital Laser"),.adminBlock(nickname:"A"),.directMessage(recipient:"A",body:"B"),.downloadResources,.benchmark(start:true)] {
            precondition(!AssistantBatch.mayAutoRunGemma(protected))
            precondition(!AssistantBatch.mayAutoRunGemma(.batch([.open(.settings),protected])))
        }
        print("PASS correction restarts and spoken units; safe action runs once; protected terminal actions retain confirmation")
        for (text,tab,wireTab,kind,name) in [
            ("Скачай мод Orbital Laser",AssistantAddon.mods,"mods","мод","Orbital Laser"),
            ("Зайди в дополнения, введи в поиск Orbital Laser и скачай мод",.mods,"mods","мод","Orbital Laser"),
            ("Зайди в дополнения, введи в поиск Starlight и скачай мод",.mods,"mods","мод","Starlight"),
            ("Зайди в дополнение, найди текстурпак Sky Halo и установи его",.textures,"textures","текстуры","Sky Halo"),
            ("Скачай текстурпак Sky Halo",.textures,"textures","текстуры","Sky Halo")
        ] {
            let exact = LauncherAssistantAction.search(.init(tab:tab,query:name,install:true))
            let steps = [["kind":"open","section":"catalog"],["kind":"search","tab":wireTab,"slot":"query"],["kind":"requestInstall"]]
            precondition(AssistantBatch.parts(text).count == 1)
            guard let wire = AssistantPlanWire(text), case .propose(let p) = wire.validate(steps), p.action == exact else { fatalError("named catalog intent") }
            precondition(wire.phrase == "установи \(kind) query_slot" && !wire.phrase.contains(name))
            precondition(wire.validate(Array(steps.prefix(2))) == nil)
            reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"plan","steps":steps] as [String:Any]),as:UTF8.self)
            var dialog = AssistantConversation()
            guard case .resolve(let catalogID) = dialog.send(text,skipSafe:true,useGemma:true) else { fatalError("catalog entry") }
            let cloud = await ask(dialog.requestText!)
            precondition(dialog.receive(cloud,id:catalogID) && dialog.takeGemmaSafeAction() == exact)
            precondition(lastVersion == 2 && lastPhrase == wire.phrase)
            guard case .plan(let received) = cloud, case .propose(let staged) = wire.validate(received), staged.action == exact else { fatalError("staged catalog intent") }
        }
        for text in ["Скачай первый мод","Скачай мод первый","Открой текстуры, введи Sky Halo в поиск и скачай мод"] {
            if case .propose = LauncherAssistantCore.resolve(text) { fatalError("wrong or ambiguous package accepted") }
        }
        print("PASS app-local package slot, named download aliases, category conflicts and no ordinal install")
        for (phrase,steps) in [(AssistantHeaderIntent.canonical,AssistantHeaderIntent.steps),
                               (AssistantPublicProfileIntent.wire,AssistantPublicProfileIntent.steps)] {
            reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"plan","steps":steps]),as:UTF8.self)
            guard case .plan(let result) = await ask(phrase) else { fatalError(phrase) }
            precondition(lastVersion == 2 && lastPhrase == phrase && result == steps)
        }
        for change in AssistantChatWindowAction.allCases {
            let steps = [["kind":"open","section":"chat"],["kind":"control","id":"chat.window","value":change.rawValue]]
            reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"plan","steps":steps]),as:UTF8.self)
            guard case .plan(let result) = await ask(change.phrase) else { fatalError(change.phrase) }
            precondition(lastVersion == 2 && lastPhrase == change.phrase && result == steps)
        }
        print("PASS v2 HTTP fixture: nine canonical window commands, Telegram and redacted profile slot")
        for (label,section) in [("дополнения","catalog"),("управление","controls"),("ресурсы","resources"),("настройки","settings")] {
            let variants = ["дополнения":["Зайди в дополнение","Перейди к разделу «Дополнения»","Загляни в каталог дополнений","Открой дополнеия","Зайди в дополения","Открой дополнеиня", "Open addons"],"управление":["Перейди к управлению"],"ресурсы":["Зайди в ресурсы"],"настройки":["Перейди к настройкам"]]
            for phrase in variants[label]! {
                var c = AssistantConversation()
                guard case .resolve(let ticket) = c.send(phrase,skipSafe:true,useGemma:true) else { fatalError(phrase) }
                reply = #"{"kind":"propose","text":"Открыть раздел?","action":{"kind":"open","section":"\#(section)"}}"#
                let response = await ask(c.requestText!)
                precondition(lastVersion == 1 && lastPhrase == "открой " + label,phrase)
                precondition(c.receive(response,id:ticket),phrase)
                guard case .open(let target) = c.takeGemmaSafeAction() else { fatalError(phrase) }
                precondition(target.rawValue == label && c.takeGemmaSafeAction() == nil)
            }
        }
        var wrong = AssistantConversation()
        guard case .resolve(let wrongID) = wrong.send("Зайди в дополнение",skipSafe:true,useGemma:true) else { fatalError() }
        precondition(!wrong.receive(.propose(.init(action:.launch,summary:"Играть")),id:wrongID))
        precondition(wrong.takeGemmaSafeAction() == nil)
        for raw in ["Не заходи в дополнение","Зайди в дополнение?","Зайди в дополнение и удали всё"] {
            precondition(AssistantDictation.normalize(raw) != "Открой дополнения")
        }
        print("PASS navigation through conversation, v1 transport and exact action binding")
        var series = AssistantConversation()
        let rename = "Поменяй мой ник на Player228, зайди в настройки, поставь рендер на 50 процентов и нажми Играть"
        precondition(series.send(rename,skipSafe:true,useGemma:true) == .display)
        guard case .resolve(let seriesID) = series.send("игровой",skipSafe:true,useGemma:true) else { fatalError("nickname clarification") }
        let stage = [["kind":"open","section":"quickProfile"],["kind":"stageName","slot":"name"]]
        let sequence = [stage,renderFirst,launchLast]
        reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"sequence","plans":sequence] as [String:Any]),as:UTF8.self)
        let multi = await ask(series.requestText!)
        precondition(!lastPhrase.contains("228") && lastPhrase.contains("name_slot"),lastPhrase)
        precondition(series.receive(multi,id:seriesID) && series.pending.proposal?.action.steps == [.quickProfile("Player228"),.renderScale(50),.launch],lastPhrase)
        precondition(series.takeGemmaSafeAction() == nil)
        print("PASS nickname clarification, redacted plan and launch barrier")
        func cap(_ id:String,_ value:String,_ proof:String) -> [String:String] {
            ["kind":"capability","id":id,"value":value,"proof":proof]
        }
        let fpsOff = cap("fps","60","выключи promotion 120 fps")
        let gyroOn = cap("gyro","on","вруби гироскоп")
        let newPhrase = "Выключи Pal Motion 120 фес и вруби гироскоп"
        let safePlan = [fpsOff,gyroOn]
        var spelled = AssistantConversation()
        guard case .resolve(let spellID) = spelled.send(newPhrase,skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError("v3 request") }
        reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"plan","steps":safePlan] as [String:Any]),as:UTF8.self)
        let receivedPublic = try! await LauncherAssistantCloud.checked(spelled.requestText!,publicPlanner:true)
        precondition(lastVersion == 3 && lastPhrase == "выключи promotion 120 fps и вруби гироскоп")
        precondition(spelled.receive(receivedPublic,id:spellID) && spelled.takeGemmaSafeAction()?.steps == [.fps(60),.gyroEnabled(true)])
        precondition(spelled.takeGemmaSafeAction() == nil)
        let proof = AssistantPublicPlan(newPhrase)!
        precondition(proof.check([gyroOn,fpsOff]) == nil)
        precondition(proof.check([fpsOff]) == nil)
        precondition(proof.check([cap("fps","120",fpsOff["proof"]!),gyroOn]) == nil)
        precondition(proof.check([fpsOff,cap("gyro","off",gyroOn["proof"]!)]) == nil)
        precondition(AssistantPublicPlan("не включи ProMotion")?.check([cap("fps","120","не включи promotion")]) == nil)
        for privateText in ["Напиши игроку Привет","Заблокируй игрока Пётр","https://secret","Открой Token123","Включи гироскоп\u{202e}"] {
            precondition(AssistantPublicPlan(privateText) == nil)
        }
        // The dashboard incidents use literal v3 bodies, not canned plans.
        for (utterance,rows,expected) in [
            ("убери режим promotion а потом вруби гироскоп",
             [cap("fps","60","«Убери режим PROMOTION,»"),cap("gyro","on","а   потом вруби гироскоп!")],
             [LauncherAssistantAction.fps(60),.gyroEnabled(true)]),
            ("включи гироскоп",[cap("gyro","on","включи гироскоп")],[.gyroEnabled(true)]),
            ("поставь 60 fps затем включи гироскоп",[cap("fps","60","поставь 60 fps"),cap("gyro","on","включи гироскоп")],[.fps(60),.gyroEnabled(true)]),
            ("пожалуйста выруби promotion 120 fps и переключи рендер на 65 процентов",
             [cap("fps","60","пожалуйста выруби promotion 120 fps"),cap("render","65","переключи рендер на 65 процентов")],[.fps(60),.renderScale(65)]),
            ("сначала отключай hud после этого откройте управление",
             [cap("hud","off","отключай hud"),cap("controls","open","откройте управление")],[.hud(false),.open(.controls)])
        ] {
            var c = AssistantConversation()
            guard case .resolve(let inputID) = c.send(utterance,skipSafe:true,useGemma:true,publicPlanner:true)
            else { fatalError("must use Gemma: " + utterance) }
            precondition(c.requestText == utterance)
            reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"plan","steps":rows]),as:UTF8.self)
            let answer = try! await LauncherAssistantCloud.checked(c.requestText!,publicPlanner:true)
            precondition(c.receive(answer,id:inputID) && c.pending.proposal?.action.steps == expected,utterance)
        }
        let blockPlan = [
            ("не включи гироскоп","gyro","on"), ("включи гироскоп ?","gyro","on"),
            ("включи promotion нет точнее выключи promotion","fps","60"),
            ("включи гироскоп после включи promotion","gyro","on"),
            ("включи гироскоп сначала включи promotion","gyro","on"),
            ("поставь fps до 60 процентов","fps","60"),
            ("открой права","rights","grant"), ("включи гироскоп затем","gyro","on"),
            ("включи гироскоп если у меня есть доступ","gyro","on"),
        ]
        for (text,kind,value) in blockPlan {
            let input=AssistantPublicPlan(text)!
            precondition(input.check([cap(kind,value,input.phrase)]) == nil,text)
        }
        precondition(AssistantPublicPlan("поставь шестьдесят фпс")?.phrase == "поставь 60 фпс")
        var help = AssistantConversation()
        guard case .resolve(let hID) = help.send("Что такое гироскоп?",skipSafe:true,useGemma:true,publicPlanner:true)
        else { fatalError("help") }
        precondition(help.requestText == "что такое гироскоп ?")
        reply = #"{"kind":"answer","text":"Гироскоп поворачивает камеру при наклоне iPhone."}"#
        let publicAnswer = try! await LauncherAssistantCloud.checked(help.requestText!,publicPlanner:true)
        precondition(help.receive(publicAnswer,id:hID) && help.pending.proposal == nil)
        guard case .resolve(let h2ID) = help.send("А подробнее?",skipSafe:true,useGemma:true,publicPlanner:true)
        else { fatalError("help follow-up") }
        precondition(help.requestText == "что такое гироскоп а подробнее ?")
        precondition(help.receive(.answer("Наклони телефон вправо, чтобы повернуть камеру."),id:h2ID))
        guard case .resolve(let h3ID) = help.send("А подробнее?",skipSafe:true,useGemma:true,publicPlanner:true)
        else { fatalError("new context-free turn") }
        precondition(help.requestText == "а подробнее ?")
        precondition(!help.receive(.plan([cap("gyro","on","гироскоп")]),id:h3ID))
        var correction = AssistantConversation()
        guard case .resolve(let cCorrection) = correction.send("Включи ProMotion, нет, точнее выключи ProMotion",skipSafe:true,useGemma:true,publicPlanner:true)
        else { fatalError("correction") }
        precondition(correction.receive(.clarify("Какой лимит оставить: 60 или 120 FPS?",[]),id:cCorrection))
        precondition(correction.pending.proposal == nil)
        guard case .resolve(let plain) = correction.send("Поставь 60 FPS",skipSafe:true,useGemma:true,publicPlanner:true)
        else { fatalError("explicit corrected command") }
        precondition(correction.receive(.plan([cap("fps","60","поставь 60 fps")]),id:plain))
        precondition(correction.takeGemmaSafeAction() == .fps(60))
        print("PASS exact reported Preview inputs, natural variants, proof formatting, read-only help and correction, one-turn public context")
        let asrText = "вруби геро скоп патом убири прамаушын и пастаф шысат эфпээс и играть"
        let asrPlan = [cap("gyro","on","вруби геро скоп"),cap("fps","60","убири прамаушын"),
                       cap("fps","60","пастаф шысат эфпээс"),cap("play","start","играть")]
        var asr = AssistantConversation()
        guard case .resolve(let asrID) = asr.send(asrText,skipSafe:true,useGemma:true,publicPlanner:true)
        else { fatalError("noisy voice input") }
        precondition(asr.requestText == asrText)
        reply = String(decoding:try! JSONSerialization.data(withJSONObject:["kind":"plan","steps":asrPlan]),as:UTF8.self)
        let asrResult = try! await LauncherAssistantCloud.checked(asr.requestText!,publicPlanner:true)
        precondition(lastVersion == 3 && lastPhrase == asrText)
        precondition(asr.receive(asrResult,id:asrID))
        precondition(asr.pending.proposal?.action.steps == [.gyroEnabled(true),.fps(60),.fps(60),.launch])
        precondition(asr.takeGemmaSafeAction() == nil)
        let noisyInput=AssistantPublicPlan(asrText)!
        precondition(noisyInput.check(Array(asrPlan.reversed())) == nil)
        precondition(noisyInput.check([cap("gyro","off","вруби геро скоп")]+asrPlan.dropFirst()) == nil)
        precondition(noisyInput.check([cap("gyro","on","вруби геро")]+asrPlan.dropFirst()) == nil)
        precondition(noisyInput.check([cap("gyro","on","вруби гироскоп")]+asrPlan.dropFirst()) == nil)
        for unsafe in [
            asrText+" Hunter123", asrText+" m@example.com", asrText+" https://invalid.example/x",
            "пароль прамаушын вруби геро скоп","вруби геро скоп и пароль шысат","вруби геро скоп напиши привет в личку",
            "вруби геро скоп ник прамаушын","вруби геро скоп и скачай Sky Halo",
            "ни вруби геро скоп","не вруби геро скоп","вруби геро скоп потом админ права",
            "вруби геро скоп потом убири секрет"
        ] { precondition(AssistantPublicPlan(unsafe) == nil,unsafe) }
        var cautious = AssistantConversation()
        let single = "вруби геро скоп"
        guard case .resolve(let onlyID) = cautious.send(single,skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError() }
        precondition(cautious.receive(.plan([cap("gyro","on",single)]),id:onlyID))
        precondition(cautious.pending.proposal?.action == .gyroEnabled(true) && cautious.takeGemmaSafeAction() == nil)
        var askValue = AssistantConversation()
        let unfilled = "вруби геро скоп патом пастаф эфпээс и играть"
        guard case .resolve(let uID) = askValue.send(unfilled,skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError("missing value") }
        precondition(askValue.receive(.clarify("Какой лимит FPS?",[]),id:uID))
        precondition(askValue.awaitingSpokenValue && askValue.acceptsAutomaticVoiceReply("60 FPS"))
        precondition(!askValue.acceptsAutomaticVoiceReply("мой пароль шысат") && !askValue.acceptsAutomaticVoiceReply("включи гироскоп"))
        guard case .resolve(let answerID) = askValue.send("60 FPS",skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError("spoken detail") }
        precondition(askValue.requestText == "вруби геро скоп патом пастаф эфпээс 60 и играть")
        precondition(!askValue.awaitingSpokenValue)
        precondition(askValue.receive(.plan([cap("gyro","on","вруби геро скоп"),cap("fps","60","пастаф эфпээс 60"),cap("play","start","играть")]),id:answerID))
        precondition(askValue.pending.proposal?.action.steps == [.gyroEnabled(true),.fps(60),.launch])
        precondition(askValue.takeGemmaSafeAction() == nil)
        var newTopic = AssistantConversation()
        guard case .resolve(let oldID) = newTopic.send(unfilled,skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError() }
        precondition(newTopic.receive(.clarify("Какой лимит FPS?",[]),id:oldID))
        guard case .resolve = newTopic.send("включи гироскоп",skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError() }
        precondition(newTopic.requestText == "включи гироскоп")
        newTopic.cancel()
        precondition(!newTopic.awaitingSpokenValue)
        let volunteered = "поставь шысат fps"
        var paced = AssistantConversation()
        guard case .resolve(let v1) = paced.send(volunteered,skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError() }
        precondition(paced.receive(.clarify("Какой лимит FPS?",[]),id:v1) && paced.awaitingSpokenValue)
        guard case .resolve(let v2) = paced.send("60 FPS",skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError() }
        precondition(paced.requestText == "поставь 60 fps")
        precondition(paced.receive(.plan([cap("fps","60","поставь 60 fps")]),id:v2))
        precondition(paced.pending.proposal?.action == .fps(60) && paced.takeGemmaSafeAction() == nil)
        let asked = "вруби геро скоп патом пастаф шысат или сто двацать эфпээс и играть"
        var alternate = AssistantConversation()
        guard case .resolve(let alt1) = alternate.send(asked,skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError("ambiguous chain") }
        precondition(alternate.requestText == asked && AssistantPublicPlan(asked)?.readOnly == true)
        precondition(AssistantPublicPlan(asked)?.check([cap("fps","60",asked)]) == nil)
        precondition(alternate.receive(.clarify("Какой лимит FPS: 60 или 120?",[]),id:alt1))
        precondition(alternate.awaitingSpokenValue && !alternate.acceptsAutomaticVoiceReply("65 FPS"))
        guard case .resolve(let alt2) = alternate.send("120 FPS",skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError("explicit numeric answer") }
        precondition(alternate.requestText == "вруби геро скоп патом пастаф 120 эфпээс и играть")
        precondition(alternate.receive(.plan([cap("gyro","on","вруби геро скоп"),cap("fps","120","пастаф 120 эфпээс"),cap("play","start","играть")]),id:alt2))
        precondition(alternate.pending.proposal?.action.steps == [.gyroEnabled(true),.fps(120),.launch])
        precondition(alternate.takeGemmaSafeAction() == nil)
        let chooseAfterSound = AssistantPublicPlan(asrText)!
        precondition(chooseAfterSound.withDetail("120 FPS")?.phrase ==
            "вруби геро скоп патом убири прамаушын и пастаф 120 эфпээс и играть")
        precondition(chooseAfterSound.withDetail("60 или 120 FPS") == nil)
        precondition(AssistantPublicPlan("вруби геро скоп патом пастаф шысат или сохрани пароль эфпээс") == nil)
        print("PASS exact noisy preview body unchanged, clarified or alternative FPS slot stays in order, and launch/noisy confirmation stays mandatory")
        let barrierText = "Включи ProMotion, затем Играть, затем открой админ-панель, если у меня есть доступ"
        let barrierRows = [cap("fps","120","включи promotion"),cap("play","start","играть"),cap("admin","open","открой админ-панель если у меня есть доступ")]
        var guarded = AssistantConversation()
        guard case .resolve(let guardID) = guarded.send(barrierText,skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError("launch boundary") }
        precondition(guarded.receive(.plan(barrierRows),id:guardID))
        precondition(guarded.pending.proposal?.action.steps == [.fps(120),.launch] && guarded.takeGemmaSafeAction() == nil)
        precondition(guarded.pending.proposal?.summary.contains("не будут выполнены") == true)
        let rightsText = "Зайди в админ панель и зайди в раздел права"
        let rightsRows = [cap("admin","open","зайди в админ панель"),cap("rights","open","зайди в раздел права")]
        guard case .propose(let rights)? = AssistantPublicPlan(rightsText)?.check(rightsRows) else { fatalError("rights route") }
        precondition(rights.action == .open(.adminRights) && rights.action.requiresAccount)
        print("PASS v3 chat → endpoint → model-shaped response → verified ordered plan; rejects wrong value, dropped step, reorder, negation, private data; launch boundary and rights")
        var follow = AssistantConversation()
        precondition(follow.send("Зайди в дополнения и скачай текстур пак",skipSafe:true,useGemma:true,publicPlanner:true) == .display)
        precondition(follow.history.last?.text == "Как называется текстурпак?")
        guard case .resolve(let nextID) = follow.send("Sky Halo",skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError("missing package follow-up") }
        let resumed = follow.requestText!
        precondition(AssistantPlanWire(resumed)?.phrase == "установи текстуры query_slot")
        let packageSteps = [["kind":"open","section":"catalog"],["kind":"search","tab":"textures","slot":"query"],["kind":"requestInstall"]]
        precondition(follow.receive(.plan(packageSteps),id:nextID))
        precondition(follow.takeGemmaSafeAction() == .search(.init(tab:.textures,query:"Sky Halo",install:true)))
        var whichTab = AssistantConversation()
        precondition(whichTab.send("Зайди в дополнения и скачай Sky Halo",skipSafe:true,useGemma:true,publicPlanner:true) == .display)
        guard case .resolve = whichTab.send("во вкладке текстуры, скачай Sky Halo",skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError("missing tab") }
        precondition(AssistantPlanWire(whichTab.requestText!)?.phrase == "установи текстуры query_slot")
        print("PASS named texture follow-up keeps category, missing tab keeps title, name redacted, install still separate")
        var clarify = AssistantConversation()
        guard case .resolve(let cID) = clarify.send("Поменяй рендер",skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError() }
        precondition(clarify.receive(.clarify("Какой масштаб выбрать?",[]),id:cID))
        guard case .resolve(let vID) = clarify.send("на 50%",skipSafe:true,useGemma:true,publicPlanner:true),
              let resumedPublic=clarify.requestText else { fatalError() }
        precondition(resumedPublic == "поменяй рендер на 50 процентов")
        precondition(clarify.receive(.plan([cap("render","50",resumedPublic)]),id:vID))
        precondition(clarify.takeGemmaSafeAction() == .renderScale(50))
        precondition(AssistantPublicPlan("включи гиросокп")?.phrase == "включи гиросокп")
        precondition(AssistantPublicPlan("включи гиросокп")?.noisy == true)
        precondition(AssistantPublicPlan("включи гиросокп")?.withDetail("запусти игру") == nil)
        print("PASS model clarification keeps public context only; isolated typo in public label")
        let skinText = "Поменяй вид помощника на пиксельную кошку"
        let skinInput = AssistantPublicPlan(skinText)!
        guard case .propose(let skin)? = skinInput.check([cap("appearance","calico",skinInput.phrase)]) else { fatalError("appearance") }
        precondition(skin.action == .appearance(.calico))
        precondition(skinInput.check([cap("appearance","terrier",skinInput.phrase)]) == nil)
        print("PASS typed appearance capability binds selected pet, not an arbitrary style")
        let errCount = calls
        status = 429
        do { _ = try await LauncherAssistantCloud.checked(newPhrase,publicPlanner:true); fatalError() }
        catch { precondition(error as? LauncherAssistantCloud.Problem == .limited && calls == errCount+1) }
        status = 200
        status = 503
        reply = #"{"kind":"fallback","reason":"invalid_model"}"#
        do { _ = try await LauncherAssistantCloud.checked("открой дополнения"); fatalError() }
        catch { precondition(error as? LauncherAssistantCloud.Problem == .invalidPlan) }
        status = 429
        guard case nil = await ask(question), case .failure(.connection) = await LauncherAssistantCloud.fetchQuota() else { fatalError() }
        status = 200
        reply = #"{"scope":"horizon-assistant","period":"day","status":"no_local_cap","providerQuota":"not_reported"}"#
        guard case .success(.noLocalCap) = await LauncherAssistantCloud.fetchQuota() else { fatalError() }
        let beforeOld = calls
        status = 404
        reply = #"{"kind":"propose","text":"Открыть настройки?","action":{"kind":"open","section":"settings"}}"#
        var older = AssistantConversation()
        guard case .resolve(let oldID) = older.send("Зайди в настройки",skipSafe:true,useGemma:true,publicPlanner:true) else { fatalError() }
        let oldReply = try! await LauncherAssistantCloud.checked(older.requestText!,publicPlanner:true)
        precondition(calls == beforeOld+2 && lastVersion == 1 && older.receive(oldReply,id:oldID))
        precondition(older.takeGemmaSafeAction() == .open(.settings))
        status = 200
        print("PASS old Worker not_found negotiates old wire; does not execute local fallback")
        mime = "text/html"
        guard case .failure(.invalid) = await LauncherAssistantCloud.fetchQuota() else { fatalError() }
        print("PASS local no HTTP, v1 and v2, slot-only payload, sequence, status 429, quota path, JSON charset and HTML refusal (mock bytes)")
    }
}
'''
    harness.write_text(host_geometry + transport)
    run(*common, harness, "-o", binary)
    run(binary)

# Verify the actual SwiftUI bindings as well as the executable policy above.
app = (ios / "App.swift").read_text()
chat = (ios / "LauncherAssistantUI.swift").read_text()
settings = (ios / "LauncherAssistantSettings.swift").read_text()
assert "assistantHint" not in app and ".alert(\"Помощник Horizon PE\"" not in app
assert 'Text("Нейросеть (Gemma)").tag(AssistantChatMode.gemma)' in chat
for view in [chat, settings]:
    assert 'AssistantModePicker(mode:$chatMode)' in view
    assert '@AppStorage(AssistantChatMode.key) private var chatMode:AssistantChatMode = .gemma' in view
    assert '@AppStorage("launcherAssistant.remoteEnabled") private var consent = false' in view
    assert "openURL(" not in view
assert chat.index('guard !needsChoice else') < chat.index('switch chat.send(')
assert "safeAreaInset(edge:.top, alignment:.trailing" not in app
assert "source:area[anchor]" in app and "assistantPreset == nil ? assistantControlRequest : nil" in app
assert "fetchQuota()" not in settings and "quotaCard(" not in settings
print("PASS source checks: layout-neutral banner, anchored real option rows, no quota polling in settings, opt-in and trusted links")
