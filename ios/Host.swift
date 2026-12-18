import SwiftUI
import UIKit

@_silgen_name("voxel_play")
func playWorld(_ name:UnsafePointer<CChar>, _ mode:Int32, _ delay:Int32) -> Int32

@MainActor private var launcherWindow:UIWindow?
@MainActor final class Feedback:ObservableObject {
    static let shared = Feedback()
    @Published var problem = ""
    @Published var starting = false
}

@_cdecl("voxel_present")
public func presentVoxel(){
    DispatchQueue.main.async {
        guard launcherWindow == nil else { return }
        // winit 0.30 owns UIApplicationMain and uses the legacy window lifecycle.
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = UIHostingController(rootView: Launcher().preferredColorScheme(.dark))
        w.overrideUserInterfaceStyle = .dark
        launcherWindow = w
        w.makeKeyAndVisible()
    }
}
@_cdecl("voxel_close")
public func closeVoxel(){
    DispatchQueue.main.async {
        launcherWindow?.isHidden = true
        launcherWindow?.rootViewController = nil
        launcherWindow = nil
    }
}
@_cdecl("voxel_failure")
public func failVoxel(_ p: UnsafePointer<CChar>){
    let text = String(cString:p)
    DispatchQueue.main.async {
        Feedback.shared.starting = false
        Feedback.shared.problem = text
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
            throw Problem(detail:"В сборке не найден встроенный пакет VOXEL Lab.")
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
            throw Problem(detail:"В «Файлы → На iPhone → VOXEL iOS → resources» нужен horizon-resources.json. В VOXEL Lab ресурсы должны быть внутри сборки.")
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
