import SwiftUI
import UIKit

@_silgen_name("voxel_play")
func playWorld(_ name:UnsafePointer<CChar>, _ mode:Int32, _ delay:Int32) -> Int32

@_silgen_name("horizon_prepare")
private func prepareGame(_ language: UnsafePointer<CChar>, _ landscape: Int32)

@MainActor private var launcherWindow: UIWindow?
@MainActor private var restoreMask: UIInterfaceOrientationMask?
@MainActor private final class LauncherController: UIHostingController<AnyView> {
    var mask: UIInterfaceOrientationMask = .allButUpsideDown
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { mask }
    override var prefersStatusBarHidden: Bool { true }
    func rotate(_ target: UIInterfaceOrientationMask) {
        mask = target
        setNeedsUpdateOfSupportedInterfaceOrientations()
        if let scene = view.window?.windowScene {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { error in
                NSLog("Horizon PE orientation: %@", error.localizedDescription)
            }
        } else {
            // winit 0.30 can use the pre-scene UIApplication lifecycle.
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

@MainActor final class Feedback: ObservableObject {
    static let shared = Feedback()
    @Published var problem = ""
    @Published var starting = false
    @Published var splash = false
    @Published var lines = [String]()

    func start(_ nickname: String, delay: Int32, landscape: Bool) {
        guard !starting, let window = launcherWindow,
              let controller = window.rootViewController as? LauncherController else { return }
        starting = true
        lines = []
        let scene = window.windowScene
        switch scene?.interfaceOrientation ?? UIApplication.shared.statusBarOrientation {
        case .landscapeLeft: restoreMask = .landscapeLeft
        case .landscapeRight: restoreMask = .landscapeRight
        default: restoreMask = .portrait
        }
        // Keep the splash above winit's new window until its first menu is ready.
        window.windowLevel = .normal + 1
        controller.rotate(landscape ? .landscape : .allButUpsideDown)
        Task { @MainActor in
            if landscape {
                // UIKit rotation is asynchronous. A denied request must never hang Play.
                for _ in 0..<24 {
                    if window.bounds.width > window.bounds.height { break }
                    try? await Task.sleep(nanoseconds: 25_000_000)
                }
            }
            guard launcherWindow === window else { return }
            self.splash = true
            self.lines = ["iOS \(UIDevice.current.systemVersion)  •  Java 26.3", "Загрузка Horizon…"]
            // Let SwiftUI commit a frame before winit starts the Metal device.
            try? await Task.sleep(nanoseconds: 65_000_000)
            let tag = Locale.preferredLanguages.first ?? "en-US"
            tag.withCString { prepareGame($0, landscape ? 1 : 0) }
            if nickname.withCString({ playWorld($0, 2, delay) }) == 0 {
                showLauncher("Horizon не принял запрос запуска.")
            }
        }
    }
}

@MainActor private func showLauncher(_ error: String = "") {
    let feedback = Feedback.shared
    feedback.starting = false
    feedback.splash = false
    feedback.problem = error
    // Do not install a second app/scene delegate. The existing loop owns UIKit.
    let window = launcherWindow ?? UIWindow(frame: UIScreen.main.bounds)
    if window.rootViewController == nil {
        window.rootViewController = LauncherController(rootView: AnyView(Launcher().preferredColorScheme(.dark)))
        window.overrideUserInterfaceStyle = .dark
        launcherWindow = window
    }
    window.windowLevel = .normal
    window.makeKeyAndVisible()
    if let target = restoreMask, let controller = window.rootViewController as? LauncherController {
        restoreMask = nil
        controller.rotate(target)
        DispatchQueue.main.asyncAfter(deadline: .now()+0.55) { [weak controller] in
            guard let controller, !feedback.starting else { return }
            controller.mask = .allButUpsideDown
            controller.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

@_cdecl("voxel_present")
public func presentHorizon() {
    DispatchQueue.main.async { showLauncher() }
}

@_cdecl("voxel_close")
public func dismissLauncher() {
    DispatchQueue.main.async {
        launcherWindow?.isHidden = true
        launcherWindow?.rootViewController = nil
        launcherWindow = nil
    }
}

@_cdecl("voxel_failure")
public func failedLaunch(_ p: UnsafePointer<CChar>) {
    let text = String(cString: p)
    DispatchQueue.main.async { showLauncher(text) }
}

@_cdecl("horizon_log")
public func loadingLog(_ p: UnsafePointer<CChar>) {
    let lines = String(cString: p).components(separatedBy: "\n")
    DispatchQueue.main.async {
        if launcherWindow != nil && Feedback.shared.splash { Feedback.shared.lines = lines }
    }
}

enum Resources {
    static let docs = URL.documentsDirectory
    static let root = docs.appendingPathComponent("lab-resources-v2",isDirectory:true)
    struct Manifest:Decodable {let schema:Int; let minecraft:String; let data_version:Int; let voxel_fixture:String?}
    struct Problem:LocalizedError {
        let detail:String
        var errorDescription:String? {detail}
    }
    static func installBundledLab() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath:root.path) { return }
        guard let source = Bundle.main.resourceURL?.appendingPathComponent("LabResources",isDirectory:true) else {
            throw Problem(detail:"В сборке не найден встроенный пакет Horizon PE.")
        }
        try verify(source)
        let temp = docs.appendingPathComponent(".lab-"+UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        try fm.copyItem(at:source,to:temp)
        try fm.moveItem(at:temp,to:root)
    }
    static func verify(_ folder:URL) throws {
        let fm = FileManager.default
        let file = folder.appendingPathComponent("horizon-resources.json")
        guard fm.fileExists(atPath:file.path) else {
            throw Problem(detail:"Во встроенном пакете Horizon PE отсутствует horizon-resources.json.")
        }
        let info = try JSONDecoder().decode(Manifest.self,from:Data(contentsOf:file))
        guard info.minecraft=="26.3", info.schema==7, info.data_version==5023, info.voxel_fixture=="render-loader-v1" else {
            throw Problem(detail:"Нужен Horizon 26.3 со схемой 7. Найдена версия \(info.minecraft) со схемой \(info.schema).")
        }
        for item in ["block-tags.json","items.json","registries.json","facts.json","cached-collision.nbt","assets/minecraft/textures/block/stone.png","assets/minecraft/font/default.json","assets/minecraft/font/lab.ttf"] {
            guard fm.fileExists(atPath:folder.appendingPathComponent(item).path) else {
                throw Problem(detail:"В resources отсутствует \(item). Проверь распаковку.")
            }
        }
    }
    static func install(_ selected:URL) throws {
        let access = selected.startAccessingSecurityScopedResource()
        defer {if access {selected.stopAccessingSecurityScopedResource()}}
        let fm = FileManager.default
        let child = selected.appendingPathComponent("resources")
        let folder = fm.fileExists(atPath:child.appendingPathComponent("horizon-resources.json").path) ? child : selected
        try verify(folder)
        if folder.resolvingSymlinksInPath().standardizedFileURL.path == root.resolvingSymlinksInPath().standardizedFileURL.path {return}
        guard !fm.fileExists(atPath:root.path) else {
            throw Problem(detail:"Папка resources уже есть. Перед заменой перемести её через «Файлы» в резервную папку.")
        }
        let temp = docs.appendingPathComponent(".import-"+UUID().uuidString)
        defer {try? fm.removeItem(at:temp)}
        try fm.copyItem(at:folder,to:temp)
        try verify(temp)
        try fm.moveItem(at:temp,to:root)
    }
}
