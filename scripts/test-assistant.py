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
                     "ios/LauncherAssistantCapabilities.swift", "ios/LauncherAssistantBatch.swift",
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
    var beforePageID:Int?, draft=""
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
    var classicChatOpen=false, chatFull=false, releaseSheet:Int?, gyroscope=false, gyroDeadzone=0.02
    var fast=false, showTouchHUD=true, swipeSpeed=180.0, gyroHorizontal=150.0, gyroVertical=120.0
    var renderScale = GameRenderScale.standard, atlasBudget = GameAtlasBudget.gameDefault, memoryProfile = GameMemoryProfile.automatic
    func launch() { launchBusy=true }
    func launchGame(benchmark:Bool) { feedback.starting=benchmark }
    func refresh() { available=PersonalResources.isInstalled }
    func rust(_ value:String) -> String? { value }
'''
    fixture += segment("App.swift", "    @State private var panelStep", '    @AppStorage("launcherAssistant.enabled")').replace("@State ", "")
    fixture += segment("App.swift", "    enum Page:", "    enum InventoryMode")
    fixture += segment("App.swift", "    private var guiding:", "    @ViewBuilder private var assistantCancel")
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
        app.finishLauncherAssistantControl(reveal(.showGyroscope),true)
        precondition(!app.gyroscope && !app.guiding)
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
        app.finishLauncherAssistantControl(reveal(.audioCache(32)),true)
        precondition(app.memoryProfile == .medium && !app.guiding)
        app.finishLauncherAssistantControl(reveal(.atlas(128)),true)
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
            precondition(url.path == "/v1/assistant" && r.httpMethod == "POST")
            let obj = try JSONSerialization.jsonObject(with:r.httpBody!) as! [String:Any]
            precondition(obj.count == 3 && obj["consent"] as? Bool == true)
            lastVersion = obj["version"] as! Int
            lastPhrase = obj["phrase"] as! String
            precondition(r.timeoutInterval == (lastVersion == 2 ? 18 : 8))
        }
        var response = reply
        if let preview = ProcessInfo.processInfo.environment["HPE_PREVIEW_FIXTURE"],
           r.httpMethod == "POST", status == 200,
           lastPhrase.hasPrefix("открой ") || lastPhrase.hasPrefix("установи текстуры ") ||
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
        return (stream,HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:["Content-Type":mime])!)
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
        status = 503
        reply = #"{"kind":"fallback","reason":"invalid_model"}"#
        do { _ = try await LauncherAssistantCloud.checked("открой дополнения"); fatalError() }
        catch { precondition(error as? LauncherAssistantCloud.Problem == .invalidPlan) }
        status = 429
        guard case nil = await ask(question), case .failure(.connection) = await LauncherAssistantCloud.fetchQuota() else { fatalError() }
        status = 200
        reply = #"{"scope":"horizon-assistant","period":"day","status":"no_local_cap","providerQuota":"not_reported"}"#
        guard case .success(.noLocalCap) = await LauncherAssistantCloud.fetchQuota() else { fatalError() }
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
print("PASS source checks for startup alert removal, shared picker, separate opt-in, no automatic link opening")
