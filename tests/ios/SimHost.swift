// Test-only UIApplication host for the launcher, matching winit's legacy lifecycle.
// This file and its C shim are outside ios/ and never linked into the IPA.
import UIKit
import SwiftUI

@main
final class SimHost: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey:Any]?) -> Bool {
        let orbitalRedirectCases: [(String, Bool)] = [
            ("https://github.com/MEDA898/voxel-ios-rust/releases/download/orbital-pe-content-0.5.20.1/orbital-pe-content-0.5.20.1.hmod", true),
            ("https://github.com/MEDA898/XorizonePE-ios-rust/releases/download/orbital-pe-content-0.5.20.1/orbital-pe-content-0.5.20.1.hmod", true),
            ("https://release-assets.githubusercontent.com/object?signature=test", true),
            ("https://objects.githubusercontent.com/object", true),
            ("https://github.com/MEDA898/XorizonePE-ios-rust/releases/download/orbital-pe-content-0.5.20.1/orbital-pe-content-0.5.20.1.hmod?unexpected=1", false),
            ("https://github.com/MEDA898/unrelated/releases/download/orbital-pe-content-0.5.20.1/orbital-pe-content-0.5.20.1.hmod", false),
            ("https://github.com:443/MEDA898/XorizonePE-ios-rust/releases/download/orbital-pe-content-0.5.20.1/orbital-pe-content-0.5.20.1.hmod", false),
            ("https://github.com/MEDA898/XorizonePE-ios-rust/releases/download/orbital-pe-content-0.5.20.1/orbital-pe-content-0.5.20.2.hmod", false),
            ("https://github.com/MEDA898/XorizonePE-ios-rust", false),
            ("https://release-assets.githubusercontent.com.example.org/object", false)
        ]
        for (raw, expected) in orbitalRedirectCases {
            guard let url = URL(string:raw),
                  OrbitalPreview.allowsContentRedirect(to:url) == expected else {
                trace("FAIL Orbital download redirect policy")
                return true
            }
        }
        trace("OK Orbital download redirect policy")
        let docs = URL.documentsDirectory
        try! FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try! "maxFps:90\nrenderDistance:18\nsimulationDistance:12\n".write(
            to: docs.appendingPathComponent("options.txt"), atomically: true, encoding: .utf8)
        let format=UIGraphicsImageRendererFormat()
        format.scale=1
        let png=UIGraphicsImageRenderer(size:CGSize(width:64,height:64),format:format).pngData { drawing in
            UIColor(red:0.60,green:0.43,blue:0.89,alpha:1).setFill()
            drawing.fill(CGRect(x:0,y:0,width:64,height:64))
            UIColor.systemTeal.setFill()
            drawing.fill(CGRect(x:8,y:8,width:8,height:8))
            UIColor.black.setFill()
            drawing.fill(CGRect(x:9,y:11,width:2,height:1))
            drawing.fill(CGRect(x:13,y:11,width:2,height:1))
        }
        let source = docs.appendingPathComponent("sim-skin-source.png")
        do {
            try png.write(to:source,options:.atomic)
            try SkinSelection.importPNG(source)
            let current=SkinSelection.load()
            guard current.preset == "custom",
                  SkinSelection.url(.custom,slim:current.slim) != nil else {
                trace("FAIL custom skin not persisted")
                return true
            }
            let bad=docs.appendingPathComponent("sim-bad-skin.png")
            try Data([0,1,2,3]).write(to:bad)
            var rejected=false
            do { try SkinSelection.importPNG(bad) } catch { rejected=true }
            guard rejected, FileManager.default.contents(atPath:SkinSelection.imported.path)==png else {
                trace("FAIL invalid skin replaced imported PNG")
                return true
            }
            trace("OK PNG imported and persisted; invalid PNG rejected without overwrite")
        } catch { trace("FAIL skin import: \(error)"); return true }
        UserDefaults.standard.removeObject(forKey:"gameRenderScale")
        UserDefaults.standard.removeObject(forKey:"gameMemoryProfile")
        UserDefaults.standard.removeObject(forKey:"gameAtlasBudgetMiB")
        UserDefaults.standard.set(1,forKey:"inventoryMode")
        UserDefaults.standard.set(false,forKey:"touchHUD")
        presentHorizon()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds:1_500_000_000)
            if let visible = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) {
                screenshot("Launcher.png",visible)
                for (value, file) in [("off","Particles-off.png"),("stardust","Particles-stardust.png"),("fireflies","")] {
                    NotificationCenter.default.post(name:Notification.Name("checkAmbient"),object:value)
                    try? await Task.sleep(nanoseconds:500_000_000)
                    guard UserDefaults.standard.string(forKey:"ambientStyle") == value else {
                        trace("FAIL ambient selection was not persisted")
                        return
                    }
                    if !file.isEmpty { screenshot(file,visible) }
                }
            }
            trace("OK saved particle modes: off, stardust, fireflies")
            for (page, name) in [("controls","Controls.png"),("settings","Settings.png"),
                                 ("resources","Resources.png"),("profile","Profile.png"),("catalog","Catalog.png")] {
                NotificationCenter.default.post(name:Notification.Name("checkPane"),object:page)
                try? await Task.sleep(nanoseconds:1_100_000_000)
                if let visible = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) {
                    screenshot(name,visible)
                }
                if page == "catalog" {
                    let addonDir=docs.appendingPathComponent("shaderpacks")
                    let selectorFile=addonDir.appendingPathComponent("Test-Shader-0221.zip")
                    try? FileManager.default.createDirectory(at:addonDir,withIntermediateDirectories:true)
                    try? Data("UI-only fixture".utf8).write(to:selectorFile)
                    var eventText=""
                    let token=NotificationCenter.default.addObserver(forName:Notification.Name("catalogTestResult"),object:nil,queue:.main) { result in
                        eventText += (result.object as? String ?? "") + "\n"
                    }
                    defer {NotificationCenter.default.removeObserver(token)}
                    let send: (String) -> Void = { command in
                        NotificationCenter.default.post(name:Notification.Name("catalogTest"),object:command)
                    }
                    send("shaders")
                    try? await Task.sleep(nanoseconds:1_300_000_000)
                    if let visible = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) { screenshot("Catalog.png",visible) }
                    send("query:Crystal")
                    try? await Task.sleep(nanoseconds:1_100_000_000)
                    if let visible = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) { screenshot("Catalog-search.png",visible) }
                    send("installed")
                    try? await Task.sleep(nanoseconds:650_000_000)
                    if let visible = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) { screenshot("Catalog-installed.png",visible) }
                    send("remove")
                    try? await Task.sleep(nanoseconds:350_000_000)
                    send("confirm")
                    try? await Task.sleep(nanoseconds:1_100_000_000)
                    if let visible = UIApplication.shared.windows.first(where: { $0.isKeyWindow }) { screenshot("Catalog-removed.png",visible) }
                    guard eventText.contains("1::3"),eventText.contains("1:Crystal:1"),
                          eventText.contains("removed:Test-Shader-0221.zip:0"),
                          !FileManager.default.fileExists(atPath:selectorFile.path) else {
                        trace("FAIL catalog flow: \(eventText)")
                        return
                    }
                    trace("OK shader autoload without search button, live query 3→1 and confirmed fixture deletion")
                }
                NotificationCenter.default.post(name:Notification.Name("checkPane"),object:"none")
                try? await Task.sleep(nanoseconds:850_000_000)
            }
            checkLauncher()
        }
        return true
    }
}

@MainActor private func trace(_ line:String) {
    let path = URL.documentsDirectory.appendingPathComponent("launcher-check.txt")
    let previous = (try? String(contentsOf:path,encoding:.utf8)) ?? ""
    try! (previous + line + "\n").write(to:path,atomically:true,encoding:.utf8)
}

@MainActor private func screenshot(_ name: String, _ window: UIWindow) {
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    try? image.pngData()?.write(to: URL.documentsDirectory.appendingPathComponent(name), options: .atomic)
}

@MainActor private func checkLauncher() {
    guard !Feedback.shared.starting, !Feedback.shared.splash,
          let view = UIApplication.shared.windows.first(where: { $0.isKeyWindow }),
          view.rootViewController != nil else { trace("FAIL missing launcher"); return }
    guard (Artwork.image("Valley")?.size.height ?? 0) > 100,
          (Artwork.image("SplashPortrait")?.size.height ?? 0) > 100,
          (Artwork.image("SplashLandscape")?.size.width ?? 0) > 100 else {
        trace("FAIL artwork could not be decoded")
        return
    }
    trace("OK decoded launcher background and both splashes")
    if !FileManager.default.fileExists(atPath:URL.documentsDirectory.appendingPathComponent("Launcher.png").path) {
        screenshot("Launcher.png", view)
    }
    trace("launcher \(view.bounds.width)x\(view.bounds.height)")
    // The production launcher now requires installed personal resources. Supply
    // synthetic shapes for the mocked launcher test; no game code reads them.
    let docs = URL.documentsDirectory
    let package = PersonalResources.root
    let fm = FileManager.default
    do {
        if !ResourcePackageRemoval.canLaunch(from:docs) {
            let paths = ["facts.json","block-tags.json","items.json","registries.json","cached-collision.nbt",
                         "assets/minecraft/textures/block/stone.png","assets/minecraft/font/default.json",
                         "assets/minecraft/sounds.json","data/minecraft/dimension_type/overworld.json","worldgen/test.json"]
            for name in paths {
                let file = package.appendingPathComponent(name)
                try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
                try Data("fixture".utf8).write(to:file)
            }
            try Data(#"{"schema":7,"minecraft":"26.3","data_version":5023}"#.utf8)
                .write(to:package.appendingPathComponent("horizon-resources.json"))
        }
        guard ResourcePackageRemoval.canLaunch(from:docs) else { trace("FAIL resource gate fixture"); return }
    } catch { trace("FAIL resource gate fixture: \(error)"); return }
    NotificationCenter.default.post(name:Notification.Name("checkPlay"),object:nil)
}

@_cdecl("check_play")
public func checkPlay(_ index:Int32, _ landscape:Int32, _ player:UnsafePointer<CChar>, _ mode:Int32,
                      _ inventoryMode:Int32, _ hud:Int32, _ renderScale:Int32,
                      _ screenScale:Double, _ cacheMiB:Int32, _ atlasMiB:Int32) {
    let name = String(cString:player)
    DispatchQueue.main.async {
        guard Feedback.shared.starting, Feedback.shared.splash,
              mode == 2, name == "Player67023", landscape == (index == 1 ? 1 : 0),
              let window = UIApplication.shared.windows.first(where: { $0.isKeyWindow }),
              ResourcePackageRemoval.canLaunch(from:Resources.docs),
              FileManager.default.fileExists(atPath:Resources.docs.appendingPathComponent("options.txt").path),
              FileManager.default.fileExists(atPath:Resources.docs.appendingPathComponent("touch-controls.txt").path)
        else { trace("FAIL state at Play"); return }
        let options = (try? String(contentsOf:Resources.docs.appendingPathComponent("options.txt"),encoding:.utf8)) ?? ""
        guard options == "maxFps:90\nrenderDistance:18\nsimulationDistance:12\n" else {
            trace("FAIL launcher rewrote game graphics")
            return
        }
        guard inventoryMode == (index == 1 ? 1 : 3), hud == (index == 1 ? 0 : 1) else {
            trace("FAIL input preferences not passed to engine")
            return
        }
        let automaticBudget = GameMemoryProfile.automatic.audioCacheMiB(physicalBytes:ProcessInfo.processInfo.physicalMemory)
        guard renderScale == (index == 1 ? 75 : 65),
              cacheMiB == (index == 1 ? automaticBudget : 16),
              atlasMiB == (index == 1 ? 0 : 128),
              screenScale == Double((window.windowScene?.screen ?? window.screen).scale) else {
            trace("FAIL graphics or memory preferences not passed to engine")
            return
        }
        trace("Input bridge: mode \(inventoryMode), HUD \(hud)")
        let wide = window.bounds.width > window.bounds.height
        trace("Play \(index), landscape requested \(landscape), actual wide \(wide)")
        if index == 1 && !wide { trace("FAIL did not rotate"); return }
        "simulator host check".withCString { loadingLog($0) }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.6) {
            guard Feedback.shared.lines == ["simulator host check"] else { trace("FAIL logs"); return }
            if index == 1 { screenshot("Landscape-splash.png", window) }
            dismissLauncher()
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                if index == 1 {
                    UserDefaults.standard.set(false,forKey:"landscapeGame")
                    UserDefaults.standard.set(3,forKey:"inventoryMode")
                    UserDefaults.standard.set(true,forKey:"touchHUD")
                    UserDefaults.standard.set(65,forKey:"gameRenderScale")
                    UserDefaults.standard.set(16,forKey:"gameMemoryProfile")
                    UserDefaults.standard.set(128,forKey:"gameAtlasBudgetMiB")
                }
                presentHorizon()
                DispatchQueue.main.asyncAfter(deadline:.now()+1.2) {
                    if index == 1 { checkLauncher() }
                    else if index == 2 && !Feedback.shared.starting && !Feedback.shared.splash {
                        trace("PASS")
                    } else { trace("FAIL return") }
                }
            }
        }
    }
}
