#if HPE_LEGACY_NATIVE_COPY && HPE_NATIVE_LEGACY
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@_silgen_name("hpelab_pack_validate_texture_overlay")
private func validateLegacyTextureOverlay(_ path: UnsafePointer<CChar>) -> UInt8

enum LegacyTextureAddons {
    private static let maxBytes = 32 * 1024 * 1024
    private static let maxPacks = 16
    private static let markerName = ".active-texture"

    private struct Failure: LocalizedError {
        let detail:String
        var errorDescription:String? { detail }
        init(_ detail:String) { self.detail = detail }
    }

    private static func root(create:Bool) throws -> URL? {
        let fm=FileManager.default
        var result=try fm.url(for:.applicationSupportDirectory,in:.userDomainMask,
                              appropriateFor:nil,create:create).resolvingSymlinksInPath()
        for segment in ["horizon-pe-addons","1.12.2","textures"] {
            result.appendPathComponent(segment,isDirectory:true)
            if create && !fm.fileExists(atPath:result.path) {
                try fm.createDirectory(at:result,withIntermediateDirectories:false)
            }
            guard fm.fileExists(atPath:result.path) else { return nil }
            let values=try result.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard values.isDirectory == true,values.isSymbolicLink != true else {
                throw Failure("Некорректная папка текстур 1.12.2.")
            }
        }
        return result
    }

    private static func safeName(_ name:String) -> Bool {
        !name.isEmpty && name.utf8.count<=160 && !name.hasPrefix(".")
            && (name as NSString).pathExtension.lowercased()=="zip"
            && !name.contains("/") && !name.contains("\\")
            && name.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    }

    private static func checkFile(_ url:URL,cap:Int=maxBytes) throws {
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true,info.isSymbolicLink != true,
              let size=info.fileSize,size>0,size<=cap else { throw Failure("Ожидается обычный файл допустимого размера.") }
    }

    private static func package(_ name:String,in root:URL) throws -> URL {
        guard safeName(name) else { throw Failure("Выбери текстурпак с расширением ZIP.") }
        let url=root.appendingPathComponent(name,isDirectory:false)
        try checkFile(url)
        return url
    }

    private static func validate(_ url:URL) throws {
        try checkFile(url)
        guard url.path.withCString({ validateLegacyTextureOverlay($0) })==1 else {
            throw Failure("Этот ZIP не прошёл проверку формата текстурпака 1.12.2.")
        }
    }

    static func entries() throws -> [String] {
        guard let root=try root(create:false) else { return [] }
        return try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:[.isRegularFileKey],
                                                            options:[.skipsHiddenFiles])
            .map(\.lastPathComponent).filter { (try? package($0,in:root)) != nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func activeTextureName() throws -> String? {
        guard let root=try root(create:false) else { return nil }
        let marker=root.appendingPathComponent(markerName)
        guard FileManager.default.fileExists(atPath:marker.path) else { return nil }
        try checkFile(marker,cap:160)
        let name=try String(contentsOf:marker,encoding:.utf8)
        _ = try package(name,in:root)
        return name
    }

    /// The caller must pass this URL only to the 1.12.2 material loader.
    /// No default overlay is substituted if the active marker is invalid.
    static func activeTextureOverlayURL() throws -> URL? {
        guard let name=try activeTextureName(),let root=try root(create:false) else { return nil }
        let url=try package(name,in:root)
        try validate(url)
        return url
    }

    static func importZIP(_ source:URL) throws {
        let scoped=source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let name=source.lastPathComponent
        guard safeName(name) else { throw Failure("Выбери текстурпак с расширением ZIP.") }
        try checkFile(source)
        guard let root=try root(create:true) else { throw Failure("Не удалось открыть хранилище текстур 1.12.2.") }
        guard try entries().count<maxPacks else { throw Failure("Удалите один из пакетов. Лимит — 16 ZIP.") }
        let destination=root.appendingPathComponent(name)
        let fm=FileManager.default
        guard !fm.fileExists(atPath:destination.path) else { throw Failure("Пакет с таким именем уже установлен.") }
        let staged=root.appendingPathComponent("."+UUID().uuidString+".zip")
        defer { try? fm.removeItem(at:staged) }
        try fm.copyItem(at:source,to:staged)
        try validate(staged)
        try fm.moveItem(at:staged,to:destination)
    }

    static func setActive(_ name:String?) throws {
        guard let root=try root(create:false) else {
            if name == nil { return }
            throw Failure("Пакет не установлен.")
        }
        let marker=root.appendingPathComponent(markerName)
        if let name {
            let overlay=try package(name,in:root)
            try validate(overlay)
            let base=LegacySelection.textureOverlayBaseArchive
            guard FileManager.default.fileExists(atPath:base.path) else {
                throw Failure("Сначала загрузи основные ресурсы 1.12.2.")
            }
            // A valid 1.12 ZIP can still have no supported terrain materials.
            // Check the actual combined material result before activating.
            _ = try LabResourcePack.load(base,textureOverlay:overlay)
            try Data(name.utf8).write(to:marker,options:.atomic)
        } else if FileManager.default.fileExists(atPath:marker.path) {
            try FileManager.default.removeItem(at:marker)
        }
    }

    static func remove(_ name:String) throws {
        guard let root=try root(create:false) else { throw Failure("Пакет не установлен.") }
        let url=try package(name,in:root)
        if try activeTextureName()==name { try setActive(nil) }
        try FileManager.default.removeItem(at:url)
    }
}

struct LegacyTextureAddonControls: View {
    @Binding var busy:Bool
    @State private var names:[String]=[]
    @State private var active:String?
    @State private var issue:String?
    @State private var importing=false
    @State private var removing:String?
    var body: some View {
        Card {
            Text("Текстурпаки 1.12.2").font(.headline)
            Text("Из Файлов можно добавить совместимый ZIP. Активен один пакет; он применяется при следующем запуске 1.12.2.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
            Button("Импорт ZIP") { importing=true }.accessibilityIdentifier("catalog.legacy.texture-import")
            if busy { ProgressView("Проверяю пакет…") }
            if names.isEmpty { Text("Нет установленных пакетов.").font(.caption) }
            ForEach(names,id:\.self) { name in
                VStack(alignment:.leading,spacing:4) {
                    Text(name).font(.subheadline)
                    Text(active==name ? "Включён для следующего запуска" : "Установлен, не включён")
                        .font(.caption).foregroundStyle(PanelLook.dim)
                    HStack {
                        Button(active==name ? "Выключить" : "Включить") {
                            let next=active==name ? nil:name
                            perform { try LegacyTextureAddons.setActive(next) }
                        }
                        Button("Удалить",role:.destructive) { removing=name }
                    }.buttonStyle(.borderless)
                }
            }
            if let issue {
                Label(issue,systemImage:"exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
                    .accessibilityIdentifier("catalog.legacy.texture-error")
            }
        }.disabled(busy)
            .onAppear(perform:reload)
            .fileImporter(isPresented:$importing,allowedContentTypes:[.data]) { result in
                do {
                    let source=try result.get()
                    perform { try LegacyTextureAddons.importZIP(source) }
                } catch {
                    if (error as NSError).code != NSUserCancelledError { issue=error.localizedDescription }
                }
            }
            .confirmationDialog("Удалить текстурпак?",isPresented:Binding(
                get:{ removing != nil },set:{ if !$0 { removing=nil } }),presenting:removing) { name in
                    Button("Удалить",role:.destructive) { perform { try LegacyTextureAddons.remove(name) } }
                }
    }

    private func reload() {
        do {
            names=try LegacyTextureAddons.entries()
            active=try LegacyTextureAddons.activeTextureName()
        } catch { issue=error.localizedDescription }
    }

    private func perform(_ action:@escaping @Sendable () throws -> Void) {
        guard !busy else { return }
        busy=true
        issue=nil
        Task { @MainActor in
            defer { busy=false }
            do { try await Task.detached(priority:.utility) { try action() }.value }
            catch { issue=error.localizedDescription }
            reload()
        }
    }
}
#endif
