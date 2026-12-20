import SwiftUI
import UniformTypeIdentifiers
import CryptoKit

@_silgen_name("horizon_addon_action")
private func nativeAddonAction(_ op:Int32,_ path:UnsafePointer<CChar>,_ argument:UnsafePointer<CChar>,
    _ failure:@convention(c) (UnsafePointer<CChar>) -> Void) -> Int32

private let addonFailureKey = "dev.horizonpe.addon.failure"
private func nativeAddonError(_ message:UnsafePointer<CChar>) {
    Thread.current.threadDictionary[addonFailureKey] = String(cString:message)
}

private struct CatalogError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private enum AddonTab: Int, CaseIterable, Identifiable {
    case textures, shaders, mods, installed
    var assistantTab: AssistantAddon {
        switch self { case .textures: .textures; case .shaders: .shaders; case .mods: .mods; case .installed: .installed }
    }
    var id:Int { rawValue }
    var title:String {
        switch self { case .textures:"Текстуры"; case .shaders:"Шейдеры"; case .mods:"Моды"; case .installed:"Установлено" }
    }
    var icon:String {
        switch self { case .textures:"square.stack.3d.up"; case .shaders:"sun.max"; case .mods:"puzzlepiece"; case .installed:"checkmark.circle" }
    }
    var folder:String {
        switch self { case .textures:"resourcepacks"; case .shaders:"shaderpacks"; case .mods:"horizon-mods"; case .installed:"" }
    }
    var extensions:Set<String> {
        switch self { case .textures:["zip"]; case .shaders:["zip","hshader"]; case .mods:["hmod"]; case .installed:[] }
    }
    var projectType:String {
        switch self { case .textures:"resourcepack"; case .shaders:"shader"; case .mods:"mod"; case .installed:"" }
    }
    var horizonKinds:Set<String> {
        switch self { case .textures:["resourcepack"]; case .shaders:["shader","shaderpack"]; case .mods:["mod","native-mod"]; case .installed:[] }
    }
}

private enum CatalogSource:String,CaseIterable,Identifiable {
    case all="Все", modrinth="Modrinth", horizon="Horizon"
    var id:String { rawValue }
}

private struct CatalogEntry: Identifiable {
    let id:String
    var source:CatalogSource = .modrinth
    var listID:String { "\(source.rawValue):\(id)" }
    var horizonAsset: HorizonCatalogAsset? = nil
    func canInstall(in tab:AddonTab) -> Bool {
        (source == .modrinth && (tab == .textures || tab == .shaders))
            || (source == .horizon && horizonAsset != nil && tab != .installed)
    }
    let title:String
    let description:String
    let author:String?
    let icon:URL?
    var preview:URL? = nil
    var horizonArtwork: [HorizonArtworkSource] = []
    var downloads:Int? = nil
    var fixtureArtwork: Bool = false
    let page:URL?
}
private struct HorizonCatalogAsset: Decodable, Sendable {
    let id:String
    let title:String
    let description:String
    let author:String
    let version:String
    let hash:String
    let filename:String
    let icon:String?
    let screenshots:[String]?
    let installed:Bool
}
private struct CatalogPage {
    let entries:[CatalogEntry]
    let next:Int?
}
private struct ModrinthResponse:Decodable {
    struct Hit:Decodable {
        let project_id:String
        let title:String
        let description:String
        let author:String?
        let icon_url:URL?
        let featured_gallery:URL?
        let gallery:[URL]?
        let downloads:Int?
    }
    let hits:[Hit]
    let total_hits:Int
}
private struct ModrinthVersion:Decodable {
    struct File:Decodable {
        let url:URL
        let filename:String
        let primary:Bool
        let size:Int
        let hashes:[String:String]
    }
    let game_versions:[String]
    let files:[File]
    let dependencies:[Dependency]?
    struct Dependency:Decodable { let dependency_type:String }
}
private struct HorizonRegistry:Decodable {
    struct Entry:Decodable {
        let id:String
        let name:String
        let kind:String
        let summary:String?
        let authors:[String]?
        let icon:String?
        let screenshots:[String]?
        let versions:[Version]?
        struct Version:Decodable { let game:String }
    }
    let schema:Int
    let projects:[Entry]
}
private struct InstalledAddon:Identifiable {
    let name:String
    let tab:AddonTab
    let managedOrbital:Bool
    init(name:String, tab:AddonTab, managedOrbital:Bool = false) {
        self.name=name
        self.tab=tab
        self.managedOrbital=managedOrbital
    }
    var id:String { managedOrbital ? "managed/orbital" : tab.folder + "/" + name }
}

private enum AddonStore {
    static let gameVersion = "26.3"
    static let indexURL = URL(string:"https://horizon-rust.github.io/horizon-mods/index.json")!
    static let limit = 64*1024*1024
    static let api = URL(string:"https://api.modrinth.com/v2/")!

    static func directory(_ tab:AddonTab) -> URL {
        Resources.docs.appendingPathComponent(tab.folder,isDirectory:true)
    }
    static func nameIsSafe(_ name:String) -> Bool {
        !name.isEmpty && name.utf8.count <= 160 && !name.hasPrefix(".") &&
        !name.contains("/") && !name.contains("\\") &&
        name.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    }
    static func installed() -> [InstalledAddon] {
        [AddonTab.textures,.shaders,.mods].flatMap { tab in
            ((try? FileManager.default.contentsOfDirectory(at:directory(tab),includingPropertiesForKeys:[.isRegularFileKey],
                    options:[.skipsHiddenFiles])) ?? [])
                .filter { !(tab == .mods && $0.lastPathComponent.lowercased() == "orbital.hmod" && OrbitalPreview.hasReceipt) &&
                          tab.extensions.contains($0.pathExtension.lowercased()) &&
                          ((try? $0.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) ?? false) }
                .map { InstalledAddon(name:$0.lastPathComponent,tab:tab) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    static func request(_ url:URL) -> URLRequest {
        var request=URLRequest(url:url,timeoutInterval:45)
        request.setValue("HorizonPE/0.23.0 (github.com/MEDA898/XorizonePE-ios-rust)",forHTTPHeaderField:"User-Agent")
        return request
    }
    static func horizonDiscovery(_ cached:Data?) async throws -> Data {
        if let cached { return cached }
        #if HORIZON_CATALOG_TEST
        return Data("{\"schema\":1,\"projects\":[]}".utf8)
        #else
        return try await fetchSmall(indexURL,maxBytes:16*1024*1024)
        #endif
    }
    static func fetchSmall(_ url:URL,maxBytes:Int) async throws -> Data {
        let (data,reply)=try await URLSession.shared.data(for:request(url))
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw CatalogError("Сервис не ответил на запрос.") }
        guard data.count <= maxBytes else { throw CatalogError("Ответ каталога слишком большой.") }
        return data
    }
    static func fromModrinth(_ tab:AddonTab,_ query:String,offset:Int) async throws -> CatalogPage {
        #if HORIZON_CATALOG_TEST
        return try await CatalogTestFixture.page(tab,query,offset:offset)
        #else
        var target=URLComponents(url:api.appendingPathComponent("search"),resolvingAgainstBaseURL:false)!
        let filters=[["project_type:"+tab.projectType],["versions:"+gameVersion]]
        let json=String(decoding:try JSONEncoder().encode(filters),as:UTF8.self)
        target.queryItems=[.init(name:"query",value:query),.init(name:"facets",value:json),
                           .init(name:"limit",value:"24"),.init(name:"offset",value:String(offset)),
                           .init(name:"index",value:query.isEmpty ? "downloads":"relevance")]
        guard let url=target.url else { throw URLError(.badURL) }
        let payload=try await fetchSmall(url,maxBytes:2*1024*1024)
        let result=try JSONDecoder().decode(ModrinthResponse.self,from:payload)
        let entries=result.hits.map { hit in
            CatalogEntry(id:hit.project_id,title:hit.title,description:hit.description,author:hit.author,
                         icon:previewURL(hit.icon_url),preview:previewURL(hit.featured_gallery) ?? hit.gallery?.compactMap { previewURL($0) }.first,
                         downloads:hit.downloads,page:URL(string:"https://modrinth.com/project/"+hit.project_id))
        }
        let end=offset+result.hits.count
        return CatalogPage(entries:entries,next:!result.hits.isEmpty && end < result.total_hits ? end:nil)
        #endif
    }

    private static func previewURL(_ url:URL?) -> URL? {
        guard let url,url.scheme == "https",url.host == "cdn.modrinth.com" else {return nil}
        return url
    }

    static let officialBrowseURL = URL(string:"https://playhorizon.dev/mods")!

    static func registryMatches(_ payload:Data,_ tab:AddonTab,_ query:String) throws -> [CatalogEntry] {
        let index = try JSONDecoder().decode(HorizonRegistry.self,from:payload)
        guard index.schema == 1 else { throw CatalogError("Формат каталога Horizon пока не поддерживается.") }
        var seen=Set<String>()
        // This feed is unverified discovery metadata only: no media, links or
        // downloads come from it. Neither this view nor its install handler
        // grants permission to run a package from this feed.
        return index.projects
            .filter { tab.horizonKinds.contains($0.kind) && ($0.versions ?? []).contains(where:{$0.game==gameVersion}) }
            .filter { !(OrbitalPreview.available && $0.id.lowercased() == "orbital") }
            .filter { query.isEmpty || ($0.name+" "+$0.id).localizedCaseInsensitiveContains(query) }
            .filter { seen.insert($0.id).inserted }
            .map { CatalogEntry(id:$0.id,source:.horizon,title:$0.name,description:$0.summary ?? "Дополнение Horizon",
                                author:$0.authors?.joined(separator:", "),icon:nil,page:officialBrowseURL) }
    }

    #if HORIZON_SIGNED_REGISTRY
    private struct HorizonRequest: Encodable {
        let tab:Int
        var query:String = ""
        var id:String = ""
        var version:String = ""
        var hash:String = ""
    }

    static func horizonVerified(_ tab:AddonTab,_ query:String) async throws -> [CatalogEntry] {
        let request=HorizonRequest(tab:tab.rawValue,query:String(query.prefix(120)))
        let cards = try await Task.detached(priority:.utility) {
            try invokeHorizon(request,install:false)
        }.value
        return cards.map { asset in
            CatalogEntry(id:asset.id,source:.horizon,horizonAsset:asset,title:asset.title,
                         description:asset.description,author:asset.author.isEmpty ? nil : asset.author,
                         icon:nil,horizonArtwork:HorizonArtworkSource.verifiedProject(id:asset.id,
                             icon:asset.icon,screenshots:asset.screenshots),page:nil)
        }
    }

    static func installHorizon(_ asset:HorizonCatalogAsset,tab:AddonTab) async throws {
        let request=HorizonRequest(tab:tab.rawValue,id:asset.id,version:asset.version,hash:asset.hash)
        let cards=try await Task.detached(priority:.userInitiated) {
            try invokeHorizon(request,install:true)
        }.value
        guard cards.count == 1, cards.first?.hash == asset.hash, cards.first?.installed == true
        else { throw CatalogError("Не удалось подтвердить установку Horizon.") }
    }

    private static func invokeHorizon(_ request:HorizonRequest,install:Bool) throws -> [HorizonCatalogAsset] {
        let dict=Thread.current.threadDictionary
        dict.removeObject(forKey:addonFailureKey)
        defer { dict.removeObject(forKey:addonFailureKey) }
        let json=String(decoding:try JSONEncoder().encode(request),as:UTF8.self)
        let result=json.withCString { command in
            Resources.docs.path.withCString { root in
                nativeAddonAction(install ? 9 : 8,command,root,nativeAddonError)
            }
        }
        let reply=dict[addonFailureKey] as? String
        guard result == 1, let reply else {
            throw CatalogError(reply ?? "Не удалось проверить дополнения Horizon.")
        }
        return try JSONDecoder().decode([HorizonCatalogAsset].self,from:Data(reply.utf8))
    }
    #endif

    static func remove(_ entry:InstalledAddon) throws {
        guard nameIsSafe(entry.name),entry.tab != .installed else { throw CatalogError("Некорректное имя файла.") }
        #if HORIZON_CATALOG_TEST
        try FileManager.default.removeItem(at:directory(entry.tab).appendingPathComponent(entry.name))
        #else
        let dict=Thread.current.threadDictionary
        dict.removeObject(forKey:addonFailureKey)
        defer { dict.removeObject(forKey:addonFailureKey) }
        let success=entry.name.withCString { name in
            Resources.docs.path.withCString { root in
                nativeAddonAction(Int32(4+entry.tab.rawValue),name,root,nativeAddonError)
            }
        }
        guard success == 1 else {
            throw CatalogError(dict[addonFailureKey] as? String ?? "Не удалось удалить дополнение.")
        }
        #endif
    }

    static func checked(_ op:Int32,_ url:URL,_ argument:String="") throws {
        let dict=Thread.current.threadDictionary
        dict.removeObject(forKey:addonFailureKey)
        defer { dict.removeObject(forKey:addonFailureKey) }
        let success=url.path.withCString { path in
            argument.withCString { arg in nativeAddonAction(op,path,arg,nativeAddonError) }
        }
        guard success == 1 else {
            throw CatalogError(dict[addonFailureKey] as? String ?? "Horizon не принял этот пакет.")
        }
    }
    static func save(_ source:URL,as name:String,tab:AddonTab) throws {
        let ext=(name as NSString).pathExtension.lowercased()
        guard nameIsSafe(name),tab.extensions.contains(ext),tab != .installed else {
            throw CatalogError("Формат файла не подходит для этого раздела.")
        }
        let fileSize=try source.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? -1
        guard fileSize > 0 && fileSize <= limit else { throw CatalogError("Выбери пакет размером до 64 МБ.") }
        let opcode:Int32 = tab == .mods ? 7 : (tab == .textures ? 0 : (ext=="hshader" ? 2 : 1))
        try checked(opcode,source)
        let folder=directory(tab)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let target=folder.appendingPathComponent(name)
        // Do not overwrite another installed file with the same name.
        if FileManager.default.fileExists(atPath:target.path) {
            guard FileManager.default.contentsEqual(atPath:source.path,andPath:target.path) else {
                throw CatalogError("Файл с таким именем уже установлен. Переименуй новый пакет перед импортом.")
            }
            return
        }
        let staged=folder.appendingPathComponent("."+UUID().uuidString+".tmp")
        defer { try? FileManager.default.removeItem(at:staged) }
        try FileManager.default.copyItem(at:source,to:staged)
        try FileManager.default.moveItem(at:staged,to:target)
    }

    static func downloadProject(_ id:String,tab:AddonTab) async throws {
        guard id.utf8.count <= 32, !id.isEmpty,
              id.unicodeScalars.allSatisfy({$0.isASCII && CharacterSet.alphanumerics.contains($0)}) else {
            throw CatalogError("Неверный ID проекта.")
        }
        var target=URLComponents(url:api.appendingPathComponent("project").appendingPathComponent(id).appendingPathComponent("version"),
                                 resolvingAgainstBaseURL:false)!
        target.queryItems=[.init(name:"game_versions",value:"[\""+gameVersion+"\"]")]
        let payload=try await fetchSmall(target.url!,maxBytes:4*1024*1024)
        let versions=try JSONDecoder().decode([ModrinthVersion].self,from:payload)
        let files=versions
            .filter { $0.game_versions.contains(gameVersion) && !($0.dependencies ?? []).contains(where:{$0.dependency_type=="required"}) }
            .flatMap { version in
                version.files.filter(\.primary) + version.files.filter { !$0.primary }
            }
        guard let file=files.first(where:{ f in
            nameIsSafe(f.filename) && tab.extensions.contains((f.filename as NSString).pathExtension.lowercased()) &&
            f.size > 0 && f.size <= limit && f.hashes["sha512"].map { digest in
                digest.utf8.count == 128 && digest.utf8.allSatisfy {
                    (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
                }
            } == true && f.url.scheme == "https" && f.url.host == "cdn.modrinth.com" &&
            f.url.user == nil && f.url.password == nil && (f.url.port == nil || f.url.port == 443)
        }) else { throw CatalogError("Нет самостоятельного файла для Java 26.3 в поддерживаемом формате.") }

        let (download,response)=try await URLSession.shared.download(for:request(file.url))
        defer { try? FileManager.default.removeItem(at:download) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.url?.scheme == "https", response.url?.host == "cdn.modrinth.com",
              try download.resourceValues(forKeys:[.fileSizeKey]).fileSize == file.size else {
            throw CatalogError("Файл скачался не полностью.")
        }
        let data=try Data(contentsOf:download,options:.mappedIfSafe)
        let digest=SHA512.hash(data:data).map{String(format:"%02x",$0)}.joined()
        guard digest == file.hashes["sha512"]?.lowercased() else {
            throw CatalogError("Контрольная сумма файла не совпала.")
        }
        try save(download,as:file.filename,tab:tab)
    }
}

struct Catalog:View {
    // Kept during the release migration so older call sites stay source-compatible.
    // The catalog always targets 26.3 here.
    init(legacyMode _: Bool = false) {}

    @Environment(\.dismiss) private var dismiss
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    private var accent: Color { look == .panorama ? Lagoon.ice : green }
    @State private var tab:AddonTab = .textures
    private var source:CatalogSource { tab == .mods ? .horizon : .modrinth }
    @State private var query=""
    @Environment(\.assistantInstall) private var requestInstall
    @Environment(\.assistantPointer) private var assistantPointer
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("launcherAssistant.enabled") private var assistantEnabled = false
    @State private var assistantSearch: AssistantSearch?
    @State private var typed: String?
    @State private var selectedResult: String?
    @State private var assistantOutcome: String?
    @State private var confirmedKey: SearchKey?
    @State private var searchToken: UUID?
    @State private var entries:[CatalogEntry]=[]
    @State private var installed:[InstalledAddon]=[]
    @State private var status=""
    @State private var fetching=true
    @State private var pageLoading=false
    @State private var working: String?
    @State private var installingTextureID: String?
    @State private var textureInstallFailure: (id: String, message: String)?
    @State private var catalogInstallAlert: String?
    @State private var registry:Data?
    @State private var importing=false
    @State private var importTab:AddonTab = .textures
    @State private var pendingRemoval:InstalledAddon?
    @State private var nextOffset:Int?
    @State private var revision=0
    @State private var orbitalState: OrbitalPreview.State?
    private var orbitalInstalled:Bool {
        orbitalState == .installed || orbitalState == .enabled
    }
    private var allInstalled:[InstalledAddon] {
        guard orbitalInstalled else { return installed }
        return installed + [InstalledAddon(name:"Orbital Laser.hmod",tab:.mods,managedOrbital:true)]
    }

    private static let orbitalEntry = CatalogEntry(
        id:"built-in:orbital",title:"Orbital Laser",
        description:"Оригинальный мод v0.5.20 для одиночной игры.",
        author:"Поддерживается Horizon PE · не из Modrinth",icon:nil,page:nil)

    private struct SearchKey:Equatable {
        let tab:AddonTab
        let query:String
        let source:CatalogSource
        let revision:Int
    }
    private var key:SearchKey { SearchKey(tab:tab,query:query.trimmingCharacters(in:.whitespacesAndNewlines),source:source,revision:revision) }
    private var showsPinnedOrbital:Bool {
        tab == .mods && OrbitalPreview.available &&
            (key.query.isEmpty || Self.orbitalEntry.title.localizedCaseInsensitiveContains(key.query))
    }
    private var visibleInstalled:[InstalledAddon] {
        let text=key.query
        return allInstalled.filter {
            text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) ||
                ($0.managedOrbital && "orbital.hmod".localizedCaseInsensitiveContains(text))
        }
    }

    private var assistantQuery: Binding<String> {
        Binding(get:{ typed ?? query },set:{ value in
            cancelAssistantSearch()
            query = value
        })
    }

    private func cancelAssistantSearch() {
        searchToken = nil
        assistantSearch = nil
        selectedResult = nil
        confirmedKey = nil
        assistantOutcome = nil
        typed = nil
    }

    private func beginAssistantSearch(_ action:LauncherAssistantAction) -> String? {
        guard case .search(let request) = action, tab.assistantTab == request.tab, query.isEmpty,
              working == nil, !importing else { return "Поиск уже изменился." }
        cancelAssistantSearch()
        assistantSearch = request
        typed = ""
        searchToken = UUID()
        return nil
    }

    // Only the final query changes SearchKey. Editing or leaving during the
    // animation cancels it, without a network request for each character.
    private func typeSearch() async {
        guard let request = assistantSearch, let token = searchToken else { return }
        if !reduced {
            for length in 1...request.query.count {
                do { try await Task.sleep(for:.milliseconds(45)) } catch { return }
                guard searchToken == token, assistantEnabled, tab.assistantTab == request.tab else { return }
                typed = String(request.query.prefix(length))
            }
        }
        guard !Task.isCancelled, searchToken == token, assistantEnabled else { return }
        typed = nil
        query = request.query
        fetching = true
    }

    private var candidates: [CatalogEntry] {
        (showsPinnedOrbital ? [Self.orbitalEntry] : []) + entries
    }

    private func sourceLabel(_ item:CatalogEntry) -> String {
        item.id == Self.orbitalEntry.id ? "Horizon PE · Orbital Laser" : item.source.rawValue
    }

    private func installedAlready(_ item:CatalogEntry) -> Bool {
        if item.id == Self.orbitalEntry.id { return orbitalInstalled }
        guard let asset = item.horizonAsset else { return false }
        return asset.installed && installed.contains { $0.tab == tab && $0.name == asset.filename }
    }

    private func assistantInstall(_ item:CatalogEntry, _ action:LauncherAssistantAction) -> String? {
        guard case .installSelected(let id) = action, item.listID == id, selectedResult == id,
              assistantSearch?.install == true, confirmedKey == key, working == nil,
              !fetching, !pageLoading, !installedAlready(item), !importing, assistantEnabled,
              candidates.filter({ $0.listID == id }).count == 1,
              item.id == Self.orbitalEntry.id ? (showsPinnedOrbital && orbitalState == .missing) : item.canInstall(in:tab)
        else { return "Вариант изменился или больше недоступен. Проверь каталог." }
        cancelAssistantSearch()
        install(item,assistant:true)
        return working == nil ? "Установка не началась." : nil
    }

    @ViewBuilder private var assistantMatches: some View {
        if let request = assistantSearch {
            Card {
                if fetching || typed != nil || pageLoading {
                    Label(typed == nil && query == request.query ? "Ввёл " + query + ". Ищу…" : "Ищу " + request.query + "…",systemImage:"magnifyingglass")
                } else if candidates.isEmpty {
                    Text(status.isEmpty ? "Совместимых вариантов не найдено." : "Не удалось получить результаты.")
                } else {
                    Text(candidates.count == 1 && nextOffset == nil && status.isEmpty
                         ? "Нашёл один вариант" : "Вариантов на экране · " + String(candidates.count)).font(.headline)
                    if request.install {
                        if let current = candidates.first(where:{ $0.listID == selectedResult }) {
                            Text(current.title + " · " + sourceLabel(current))
                            if installedAlready(current) {
                                Text("Пакет уже установлен.")
                            } else if current.id == Self.orbitalEntry.id && orbitalState != .missing {
                                Text("Не удалось подтвердить состояние мода. Проверь «Установлено».")
                            } else if current.id == Self.orbitalEntry.id || current.canInstall(in:tab) {
                                Text("Жду подтверждения. Пакет будет скачан и проверен. Совпадающие файлы могут быть заменены.")
                                    .font(.footnote)
                                Button("Подтвердить установку") {
                                    confirmedKey = key
                                    requestInstall?(current.listID)
                                }.launcherAction(look,primary:true)
                                    .disabled(requestInstall == nil || working != nil)
                                    .accessibilityIdentifier("assistant.install.confirm")
                            } else { Text("Для этого пакета доступен только просмотр.") }
                        } else {
                            Text("Выбери пакет и источник. Установка начнётся после подтверждения.")
                            ForEach(candidates, id: \.listID) { item in
                                Button(item.title + " · " + sourceLabel(item)) { selectedResult = item.listID }
                                    .launcherAction(look)
                            }
                        }
                    }
                }
                Button("Закрыть подсказку",action:cancelAssistantSearch).launcherAction(look)
            }
        }
        if let assistantOutcome { Text(assistantOutcome).font(.subheadline) }
    }

    @ViewBuilder private var listings: some View {
        assistantMatches
        if let working { ProgressView(working).font(.footnote) }
        if tab == .installed { installedList } else { results }
    }

    var body: some View {
        Group {
            if look == .panorama {
                PanoramaWorkspace(title:Launcher.Page.catalog.rawValue,subtitle:"",close:{ dismiss() }) {
                    selector
                } content: {
                    listings
                }
            } else {
                VStack(spacing:16) {
                    selector
                    listings
                }
            }
        }
        .assistantKeepOpen(working != nil || importing || pendingRemoval != nil || !query.isEmpty)
        .onAppear { installed=AddonStore.installed() }
        .onChange(of:query) { _, current in
            if assistantSearch?.query == current {
                assistantPointer?.reportCatalog(current == "Orbital Laser" ? "Ввёл Orbital Laser" : "Ввёл запрос в поиск.")
            }
        }
        .task(id:searchToken) { await typeSearch() }
        .onChange(of:assistantEnabled) { _, enabled in if !enabled { cancelAssistantSearch() } }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification)) { _ in
            cancelAssistantSearch()
        }
        .task(id:key) { await reload(key) }
        .task {
            guard OrbitalPreview.available else { return }
            let snapshot = try? await Task.detached(priority:.utility) { try OrbitalPreview.state() }.value
            if !Task.isCancelled && working == nil && orbitalState == nil { orbitalState = snapshot }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:importTypes) { result in
            let category=importTab
            do {
                let file=try result.get()
                working="Проверяю пакет…"
                Task {
                    defer { working=nil }
                    do {
                        try await Task.detached(priority:.userInitiated) {
                            let allowed=file.startAccessingSecurityScopedResource()
                            defer { if allowed { file.stopAccessingSecurityScopedResource() } }
                            try AddonStore.save(file,as:file.lastPathComponent,tab:category)
                        }.value
                        finishInstall()
                    } catch {
                        catalogInstallAlert = "\(file.lastPathComponent)\n\n\(error.localizedDescription)"
                    }
                }
            } catch {
                if (error as NSError).code != NSUserCancelledError {
                    catalogInstallAlert = error.localizedDescription
                }
            }
        }
        .alert("Не удалось установить пакет", isPresented: Binding(
            get: { catalogInstallAlert != nil },
            set: { if !$0 { catalogInstallAlert = nil } }
        )) {
            Button("Понятно", role: .cancel) { catalogInstallAlert = nil }
        } message: {
            Text(catalogInstallAlert ?? "")
        }
        .confirmationDialog("Удалить дополнение?",isPresented:Binding(
            get:{pendingRemoval != nil},set:{if !$0 { pendingRemoval=nil }}),
            titleVisibility:.visible,presenting:pendingRemoval) { item in
                Button("Удалить",role:.destructive) { delete(item) }
                Button("Отмена",role:.cancel) { pendingRemoval=nil }
            } message: { item in
                Text("«\(item.name)» будет удалён с устройства. Сохранения миров не изменятся.")
            }
        #if HORIZON_CATALOG_TEST
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("catalogTest"))) { note in
            guard let command=note.object as? String else { return }
            if command.hasPrefix("query:") { query=String(command.dropFirst(6));return }
            switch command {
            case "shaders": changeTab(.shaders)
            case "installed": changeTab(.installed)
            case "remove": pendingRemoval=visibleInstalled.first
            case "confirm": if let item=pendingRemoval {delete(item)}
            default: break
            }
        }
        #endif
    }

    private var importTypes:[UTType] {
        switch importTab {
        case .shaders: [.zip,UTType(filenameExtension:"hshader") ?? .data]
        // Some Files providers advertise .hmod as generic data or a ZIP.
        // AddonStore.save still checks the exact extension and native format.
        case .mods: [.data]
        default: [.zip]
        }
    }

    private func importFile(_ category:AddonTab) {
        importTab=category
        importing=true
    }

    private var selector:some View {
        VStack(alignment:.leading,spacing:10) {
            if look == .classic {
                ZStack(alignment:.bottomLeading) {
                    if let background=Artwork.image("Valley") {
                        MovingPanorama(artwork:background,strength:0.65)
                    } else { PanelLook.canvas }
                    LinearGradient(colors:[.black.opacity(0.20),PanelLook.canvas.opacity(0.96)],
                                   startPoint:.topTrailing,endPoint:.bottomLeading)
                    VStack(alignment:.leading,spacing:4) {
                        Text("ВИТРИНА  /  JAVA 26.3")
                            .font(.caption2.monospaced().weight(.semibold))
                            .tracking(1.05).foregroundStyle(green)
                        Text("Дополнения").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                        Text("Найди пакеты для своего мира.")
                            .font(.caption).foregroundStyle(.white.opacity(0.78))
                    }.padding(.horizontal,13).padding(.bottom,11)
                }
                .frame(height:104)
                .pixelFrame(edge: green.opacity(0.34))
            }
            HStack(spacing:8) {
                HStack(spacing:7) {
                    Image(systemName:"magnifyingglass").foregroundStyle(accent)
                    TextField(tab == .installed ? "Поиск в установленных" : "Поиск дополнений",text:assistantQuery)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                        .accessibilityIdentifier("catalog-search")
                        .assistantEndpoint(.catalogSearch,beginAssistantSearch)
                    if !query.isEmpty {
                        Button { assistantQuery.wrappedValue="" } label:{Image(systemName:"xmark.circle.fill")}
                            .buttonStyle(.plain).foregroundStyle(PanelLook.dim).accessibilityLabel("Очистить поиск")
                    }
                }
                .padding(.horizontal,11).frame(minHeight:44)
                .modifier(ThemeTile(selected:false,fill:panel,edge:PanelLook.stroke,radius:10))
                Menu {
                    Button {importFile(.textures)} label:{Label("Текстуры (.zip)",systemImage:AddonTab.textures.icon)}
                    Button {importFile(.shaders)} label:{Label("Шейдеры (.zip или .hshader)",systemImage:AddonTab.shaders.icon)}
                    Button {importFile(.mods)} label:{Label("Мод Horizon (.hmod)",systemImage:AddonTab.mods.icon)}
                } label: {
                    Image(systemName:"square.and.arrow.down")
                        .font(.body.weight(.medium)).foregroundStyle(PanelLook.dim)
                        .frame(width:44,height:44)
                        .modifier(ThemeTile(selected:false,fill:panel,edge:PanelLook.stroke,radius:10))
                }.accessibilityLabel("Импорт из «Файлов»")
            }
            let tabs = look == .panorama
                ? AnyLayout(VStackLayout(spacing:6)) : AnyLayout(HStackLayout(spacing:6))
            tabs {
                ForEach([AddonTab.textures,.shaders,.mods]) { tabTile($0) }
            }
            Button { changeTab(.installed) } label: {
                HStack(spacing:9) {
                    Image(systemName:"tray.full").foregroundStyle(accent)
                    Text("Установлено").font(.caption.weight(.semibold))
                    Text(String(allInstalled.count))
                        .font(.caption2.monospaced()).foregroundStyle(accent)
                        .padding(.horizontal,6).padding(.vertical,3)
                        .background(accent.opacity(0.12),in:Capsule())
                    Spacer(minLength:2)
                    Image(systemName:tab == .installed ? "checkmark" : "chevron.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(tab == .installed ? accent:PanelLook.dim)
                }.padding(.horizontal,12).frame(minHeight:44)
                    .modifier(ThemeTile(selected:tab == .installed,fill:tab == .installed ? green.opacity(0.14):panel,
                                        edge:tab == .installed ? green.opacity(0.6):PanelLook.stroke,radius:10))
            }.buttonStyle(ChoicePress()).accessibilityAddTraits(tab == .installed ? .isSelected : [])
                .assistantEndpoint(.addon(.installed)) { selectAssistantTab(.installed,$0) }
        }.disabled(working != nil)
    }

    private func selectAssistantTab(_ choice:AddonTab, _ action:LauncherAssistantAction) -> String? {
        let matches: Bool
        if case .search(let search) = action { matches = search.tab == choice.assistantTab }
        else { matches = action == .addon(choice.assistantTab) }
        guard matches, query.isEmpty, working == nil, !importing else {
            return "Сначала заверши работу в каталоге."
        }
        changeTab(choice)
        return tab == choice ? nil : "Не удалось переключить вкладку."
    }

    private func tabTile(_ choice:AddonTab) -> some View {
        let active=tab == choice
        return Button { changeTab(choice) } label: {
            let layout = look == .panorama ? AnyLayout(HStackLayout(spacing:10)) : AnyLayout(VStackLayout(spacing:5))
            layout {
                Image(systemName:choice.icon)
                    .font(.system(size:15,weight:.semibold)).foregroundStyle(look == .panorama ? Lagoon.ice : green)
                Text(choice.title).font(look == .panorama ? .subheadline.bold() : .caption2.weight(.semibold))
                    .foregroundStyle(active ? .white:PanelLook.dim)
                    .lineLimit(look == .panorama ? nil : 1).minimumScaleFactor(0.75)
                if look == .panorama { Spacer(minLength:0) }
            }.padding(.horizontal,look == .panorama ? 14 : 0)
              .frame(maxWidth:.infinity,minHeight:look == .panorama ? 46 : 52)
              .modifier(ThemeTile(selected:active,fill:active ? green.opacity(0.19):panel,
                                  edge:active ? green.opacity(0.72):PanelLook.stroke,radius:10))
        }.buttonStyle(PixelPress()).accessibilityAddTraits(active ? .isSelected : [])
            .assistantEndpoint(.addon(choice.assistantTab)) { selectAssistantTab(choice,$0) }
    }

    @ViewBuilder private var results:some View {
        HStack {
            Text(key.query.isEmpty ? "Популярное" : "Результаты").font(.headline)
            Spacer()
            Text(tab == .mods ? "HORIZON REGISTRY" : "MODRINTH").font(.caption2.monospaced())
                .foregroundStyle(PanelLook.dim)
        }.padding(.horizontal,3)
        if showsPinnedOrbital {
            entryCard(Self.orbitalEntry,orbital:true)
                .accessibilityElement(children:.contain)
                .accessibilityIdentifier("orbital-catalog-card")
        }
        if fetching && entries.isEmpty {
            Card { ProgressView("Загружаю \(tab.title.lowercased())…") }
        }
        if !status.isEmpty {
            Card {
                Text(status).font(.footnote)
                Button("Повторить") { revision += 1 }.launcherAction(look)
            }
        } else if entries.isEmpty && !fetching && !showsPinnedOrbital {
            Card {
                Label(key.query.isEmpty ? "Нет пакетов для Java 26.3" : "Ничего не найдено",
                      systemImage:"magnifyingglass").font(.subheadline)
                Text(key.query.isEmpty ? "Список появится, когда каталог добавит совместимые пакеты." :
                     "Попробуй другое название.").font(.caption).foregroundStyle(PanelLook.dim)
            }
        }
        ForEach(entries,id:\.listID) { item in entryCard(item) }
        if let more=nextOffset {
            Button { Task { await loadMore(more,for:key) } } label: {
                if pageLoading { ProgressView() }
                else { Label("Показать ещё",systemImage:"arrow.down.circle") }
            }.launcherAction(look).disabled(pageLoading || fetching || working != nil)
        }
    }

    @ViewBuilder private var installedList:some View {
        if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.orange) }
        if visibleInstalled.isEmpty {
            Card {
                Label(allInstalled.isEmpty ? "Пока ничего не установлено" : "Ничего не найдено",
                      systemImage:allInstalled.isEmpty ? "tray" : "magnifyingglass")
                Text(allInstalled.isEmpty ? "Установленные текстуры, шейдеры и моды появятся здесь." : "Попробуй другое имя файла.")
                    .font(.caption).foregroundStyle(PanelLook.dim)
            }
        }
        ForEach([AddonTab.textures,.shaders,.mods]) { category in
            let group=visibleInstalled.filter{$0.tab==category}
            if !group.isEmpty {
                Card {
                    PanelHeading(title:category.title,icon:category.icon)
                    ForEach(group) { file in
                        HStack(alignment:.center,spacing:10) {
                            VStack(alignment:.leading,spacing:3) {
                                Text((file.name as NSString).deletingPathExtension)
                                    .font(.subheadline.weight(.semibold)).lineLimit(2)
                                Text((file.name as NSString).pathExtension.uppercased())
                                    .font(.caption2.monospaced()).foregroundStyle(accent)
                                if file.managedOrbital && orbitalState == .installed {
                                    Text("Выключен в прежней версии. Чтобы включить, удали и установи снова.")
                                        .font(.caption).foregroundStyle(PanelLook.dim)
                                }
                            }
                            Spacer(minLength:4)
                            Button(role:.destructive) {pendingRemoval=file} label: {
                                Image(systemName:"trash").font(.body)
                                    .frame(width:44,height:44)
                                    .foregroundStyle(.red)
                                    .background(.red.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
                            }.buttonStyle(.plain).accessibilityLabel("Удалить \(file.name)").disabled(working != nil)
                        }
                        if file.id != group.last?.id { Divider() }
                    }
                }
            }
        }
    }

    private func entryCard(_ item:CatalogEntry,orbital:Bool=false) -> some View {
        let horizonInstalled = item.horizonAsset?.installed == true && installed.contains {
            $0.tab == tab && $0.name == item.horizonAsset?.filename
        }
        let alreadyInstalled = (orbital && orbitalInstalled) || horizonInstalled
        let texture = tab == .textures
        let textureInstalling = texture && installingTextureID == item.id
        return VStack(alignment:.leading,spacing:0) {
            if item.source == .horizon || item.preview != nil || item.fixtureArtwork {
                GeometryReader { geo in
                    Group {
                        if item.source == .horizon {
                            HorizonArtworkView(sources:item.horizonArtwork) { catalogPlaceholder }
                        } else {
                            #if HORIZON_CATALOG_TEST
                            if item.fixtureArtwork, let art=Artwork.image("Valley") {
                                Image(uiImage:art).resizable().scaledToFill()
                            } else { previewImage(item.preview) }
                            #else
                            previewImage(item.preview)
                            #endif
                        }
                    }.frame(width:geo.size.width,height:geo.size.height).clipped()
                }
                .frame(height:115)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                Rectangle().fill(PanelLook.stroke).frame(height:1)
            }
            VStack(alignment:.leading,spacing:8) {
                HStack(alignment:.center,spacing:9) {
                    AsyncImage(url:item.icon) { image in image.resizable().scaledToFill() }
                        placeholder:{ Image(systemName:tab.icon).foregroundStyle(accent) }
                        .frame(width:38,height:38)
                        .background(PanelLook.canvas,in:RoundedRectangle(cornerRadius:8))
                        .clipShape(RoundedRectangle(cornerRadius:8))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    VStack(alignment:.leading,spacing:3) {
                        Text(item.title).font(.subheadline.weight(.bold))
                        if let author=item.author { Text(author).font(.caption).foregroundStyle(PanelLook.dim) }
                    }
                    Spacer(minLength:2)
                    if let downloads=item.downloads {
                        Label(downloads.formatted(.number.notation(.compactName)),systemImage:"arrow.down.circle")
                            .font(.caption2).foregroundStyle(PanelLook.dim)
                    }
                }
                Text(item.description).font(.caption).foregroundStyle(PanelLook.dim).lineLimit(2)
                HStack {
                        if let url=item.page { Link(destination:url) {
                            Label(item.source == .horizon ? "Каталог Horizon" : "О проекте",systemImage:"arrow.up.right").font(.caption)
                        }.foregroundStyle(PanelLook.dim) }
                        Spacer(minLength:4)
                        if orbital || item.canInstall(in:tab) {
                        Button {
                            if alreadyInstalled { changeTab(.installed) }
                            else { install(item) }
                        } label:{
                            Group {
                                if textureInstalling {
                                    HStack(spacing:6) {
                                        ProgressView().tint(look == .panorama ? .white : green)
                                        Text("Устанавливаю…")
                                    }
                                } else {
                                    Label(alreadyInstalled ? "Установлено" : "Установить",
                                          systemImage:alreadyInstalled ? "checkmark.circle" : "plus.circle")
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal,10).frame(minHeight:look == .panorama || texture ? 44 : 38)
                            .foregroundStyle(look == .panorama ? Color.white : green)
                            .background(look == .panorama ? Lagoon.blue : green.opacity(0.15),in:Capsule())
                            .contentShape(Capsule())
                        }.buttonStyle(ChoicePress()).disabled(working != nil)
                            .assistantEndpoint(.install(item.listID)) { assistantInstall(item,$0) }
                            .accessibilityIdentifier(orbital ? "orbital-install" : "catalog-install-\(item.id)")
                        } else {
                            Text("Только просмотр").font(.caption).foregroundStyle(PanelLook.dim)
                        }
                }
                if texture, let failure = textureInstallFailure, failure.id == item.listID {
                    Label(failure.message,systemImage:"exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.orange)
                        .fixedSize(horizontal:false,vertical:true)
                        .accessibilityIdentifier("catalog-texture-install-error")
                }
            }.padding(11)
        }.pixelFrame(panel)
    }

    private func previewImage(_ url:URL?) -> some View {
        AsyncImage(url:url) { phase in
            switch phase {
            case .success(let image):image.resizable().scaledToFill()
            default:catalogPlaceholder
            }
        }
    }

    private var catalogPlaceholder: some View {
        LinearGradient(colors:[green.opacity(0.25),PanelLook.canvas],
                       startPoint:.topTrailing,endPoint:.bottomLeading)
            .overlay { Image(systemName:tab.icon).foregroundStyle(accent) }
    }

    private func changeTab(_ choice:AddonTab) {
        guard choice != tab else {return}
        cancelAssistantSearch()
        entries=[];status="";query="";nextOffset=nil;tab=choice
        fetching=choice != .installed
        if choice == .installed { installed=AddonStore.installed() }
    }

    @MainActor private func reload(_ request:SearchKey) async {
        if request.tab == .installed { installed=AddonStore.installed();fetching=false;return }
        fetching=true
        status=""
        nextOffset=nil
        entries=[]
        do {
            if !request.query.isEmpty { try await Task.sleep(nanoseconds:320_000_000) }
            try Task.checkCancellation()
        } catch { return }
        var failures:[String]=[]
        async let modrinthPage:CatalogPage? = request.source == .horizon || request.tab == .mods ? nil :
            AddonStore.fromModrinth(request.tab,request.query,offset:0)
        #if HORIZON_SIGNED_REGISTRY
        async let horizonVerified:[CatalogEntry] = request.source == .modrinth ? [] :
            AddonStore.horizonVerified(request.tab,request.query)
        #else
        let cached=registry
        async let horizonPayload:Data? = request.source == .modrinth ? nil :
            AddonStore.horizonDiscovery(cached)
        #endif
        do {
            if let page=try await modrinthPage, !Task.isCancelled,key==request {
                entries=page.entries
                nextOffset=page.next
            }
        } catch { failures.append("Не удалось загрузить Modrinth.") }
        do {
            #if HORIZON_SIGNED_REGISTRY
            let hits=try await horizonVerified
            if !Task.isCancelled,key==request {
                entries.append(contentsOf:request.tab == .mods ? hits.filter { $0.canInstall(in:.mods) } : hits)
            }
            #else
            if let payload=try await horizonPayload, !Task.isCancelled,key==request {
                let hits=try AddonStore.registryMatches(payload,request.tab,request.query)
                registry=payload
                if request.tab != .mods { entries.append(contentsOf:hits) }
            }
            #endif
        } catch { failures.append("Не удалось загрузить Horizon. Можно открыть официальный каталог.") }
        guard !Task.isCancelled,key==request else {return}
        status=failures.joined(separator:" ")
        fetching=false
        if let search = assistantSearch, search.query == request.query, search.tab == request.tab.assistantTab {
            selectedResult = candidates.count == 1 && nextOffset == nil && failures.isEmpty &&
                candidates.first?.title.caseInsensitiveCompare(search.query) == .orderedSame ? candidates.first?.listID : nil
            if failures.isEmpty {
                assistantPointer?.reportCatalog(selectedResult == nil ? "Вариантов на экране · " + String(candidates.count) : "Нашёл один вариант.")
            } else { assistantPointer?.reportCatalog("Не все источники ответили.") }
        }
        #if HORIZON_CATALOG_TEST
        NotificationCenter.default.post(name:Notification.Name("catalogTestResult"),
            object:"\(request.tab.rawValue):\(request.query):\(entries.count)")
        #endif
    }

    @MainActor private func loadMore(_ offset:Int,for request:SearchKey) async {
        guard !pageLoading,!fetching,request.source != .horizon,request.tab != .installed else {return}
        pageLoading=true
        defer {pageLoading=false}
        do {
            let page=try await AddonStore.fromModrinth(request.tab,request.query,offset:offset)
            guard !Task.isCancelled,key==request else {return}
            let known=Set(entries.map(\.listID))
            entries.append(contentsOf:page.entries.filter{!known.contains($0.listID)})
            nextOffset=page.next
        } catch { if key==request {status=error.localizedDescription} }
    }

    private func delete(_ item:InstalledAddon) {
        pendingRemoval=nil
        guard working == nil else { return }
        working="Удаляю дополнение…"
        Task { @MainActor in
            defer {working=nil}
            do {
                if item.managedOrbital {
                    orbitalState = try await Task.detached(priority:.userInitiated) {
                        try await OrbitalPreview.apply(.remove)
                    }.value
                } else {
                    try await Task.detached(priority:.userInitiated) { try AddonStore.remove(item) }.value
                }
                installed=AddonStore.installed()
                status=""
                #if HORIZON_CATALOG_TEST
                NotificationCenter.default.post(name:Notification.Name("catalogTestResult"),
                    object:"removed:\(item.name):\(installed.count)")
                #endif
            } catch { status=error.localizedDescription }
        }
    }

    private func install(_ entry:CatalogEntry, assistant:Bool = false) {
        guard working == nil, entry.id == Self.orbitalEntry.id || entry.canInstall(in:tab) else { return }
        let category=tab, id=entry.id
        working="Скачиваю и проверяю пакет…"
        status=""
        textureInstallFailure=nil
        if category == .textures { installingTextureID = id }
        Task { @MainActor in
            defer {
                working=nil
                if category == .textures { installingTextureID = nil }
            }
            do {
                if id == Self.orbitalEntry.id {
                    orbitalState = try await Task.detached(priority:.userInitiated) {
                        try await OrbitalPreview.apply(.install)
                    }.value
                } else if entry.source == .horizon {
                    #if HORIZON_SIGNED_REGISTRY
                    guard let asset=entry.horizonAsset else { throw CatalogError("Пакет не проверен.") }
                    do {
                        try await AddonStore.installHorizon(asset,tab:category)
                        if category == .mods && !AddonStore.installed().contains(where: {
                            $0.tab == .mods && $0.name == asset.filename
                        }) {
                            throw CatalogError("Мод не появился в разделе «Установлено».")
                        }
                    } catch {
                        if category == .mods {
                            catalogInstallAlert = "\(entry.title)\n\n\(error.localizedDescription)"
                        }
                        throw error
                    }
                    #else
                    throw CatalogError("Установка Horizon в этой сборке выключена.")
                    #endif
                } else {
                    try await AddonStore.downloadProject(id,tab:category)
                }
                finishInstall()
                assistantOutcome = "Установка завершена · " + entry.title
                if assistant && assistantEnabled { assistantPointer?.reportCatalog("Установка завершена.") }
            } catch {
                if assistant && assistantEnabled { assistantPointer?.reportCatalog("Установка не удалась. Проверь сообщение каталога.") }
                if entry.source == .modrinth && id != Self.orbitalEntry.id {
                    catalogInstallAlert = "\(entry.title)\n\n\(error.localizedDescription)"
                }
                if category == .textures {
                    textureInstallFailure = (entry.listID, error.localizedDescription)
                } else {
                    status = error.localizedDescription
                }
            }
        }
    }
    private func finishInstall() { changeTab(.installed) }
}

#if HORIZON_CATALOG_TEST
private enum CatalogTestFixture {
    static func page(_ tab:AddonTab,_ query:String,offset:Int) async throws -> CatalogPage {
        let samples = tab == .shaders
            ? [("dusk","Dusk Lighting","Мягкие тени и тёплый вечерний свет."),
               ("crystal","Crystal Water","Прозрачная вода и холодные блики."),
               ("moon","Moonlight","Синие сумерки и ночное освещение.")]
            : [("forest","Forest Blocks","Мягкая гамма для леса и травы."),
               ("stone","Stonecraft","Текстуры для камня, руды и деревень.")]
        let matches=samples.filter {query.isEmpty || $0.1.localizedCaseInsensitiveContains(query)}
        return CatalogPage(entries:offset == 0 ? matches.map {sample in
            CatalogEntry(id:sample.0,title:sample.1,description:sample.2,author:"Тестовые данные",icon:nil,
                         downloads:nil,fixtureArtwork:true,page:nil)
        } : [],next:nil)
    }
}
#endif
