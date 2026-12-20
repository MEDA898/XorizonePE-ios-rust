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

common = ["swiftc", "-swift-version", "5", "ios/LauncherAssistantCore.swift",
          "ios/LauncherAssistantInteraction.swift"]
run("swiftc", "-frontend", "-parse", "-swift-version", "5", *sorted(ios.glob("*.swift")))
with tempfile.TemporaryDirectory() as directory:
    binary = Path(directory) / "tests"
    run(*common, "tests/ios/LauncherAssistantTests.swift", "-o", binary)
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
    fixture += segment("App.swift", "    @State private var panelStep", '    @AppStorage("launcherAssistant.enabled")').replace("@State ", "").replace('@AppStorage("launcherAssistant.hintSeen") ', '')
    fixture += segment("App.swift", "    enum Page:", "    enum InventoryMode")
    fixture += segment("App.swift", "    private var guiding:", "    @ViewBuilder private var assistantCancel")
    fixture += segment("App.swift", "    private func cancelAssistantNavigation()", "    private func classicLauncher(")
    fixture += '''
    static func main() {
        let app = Launcher()
        let question = "Почему картинка не совсем чёткая?"
        precondition(LauncherAssistantCloud.canonical(question) == "почему картинка не совсем четкая")
        for text in ["Напиши текст в общий чат", "Поменяй мой ник на ABC", "ЛС Ник: Привет", "Админ заблокируй Ник"] {
            precondition(LauncherAssistantCloud.canonical(text) == nil)
        }
        print("PASS production canonical filter")
        for look in [Look.classic, .panorama] {
            app.look = look
            for source in [Page.settings, .catalog, .resources, .news, .profile, .assistant, .controls, .assistantDM] {
                app.page = source
                app.gyroscope = false
                precondition(app.routeAssistant(.gyroEnabled(true)).isEmpty && app.guiding)
                precondition(app.panelStep?.target == .close)
                app.assistantPanelReached(app.panelStep!.id,true)
                precondition(app.page == nil && app.guiding)
                app.resumeAssistantNavigation()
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
    }
}
'''
    harness = Path(directory) / "Harness.swift"
    harness.write_text(fixture)
    run(*common, harness, "-o", binary)
    run(binary)
