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
    var projectType:String { self == .textures ? "resourcepack" : "shader" }
}

private struct CatalogEntry: Identifiable {
    let id:String
    let title:String
    let description:String
    let author:String?
    let icon:URL?
    let page:URL?
}
private struct ModrinthResponse:Decodable {
    struct Hit:Decodable {
        let project_id:String
        let title:String
        let description:String
        let author:String?
        let icon_url:URL?
    }
    let hits:[Hit]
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
        let versions:[Version]?
        struct Version:Decodable { let game:String }
    }
    let projects:[Entry]
}
private struct InstalledAddon:Identifiable {
    let name:String
    let tab:AddonTab
    var id:String { tab.folder + "/" + name }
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
                .filter { tab.extensions.contains($0.pathExtension.lowercased()) &&
                          ((try? $0.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) ?? false) }
                .map { InstalledAddon(name:$0.lastPathComponent,tab:tab) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    static func request(_ url:URL) -> URLRequest {
        var request=URLRequest(url:url,timeoutInterval:45)
        request.setValue("HorizonPE/0.22.0 (github.com/MEDA898/voxel-ios-rust)",forHTTPHeaderField:"User-Agent")
        return request
    }
    static func fetchSmall(_ url:URL,maxBytes:Int) async throws -> Data {
        let (data,reply)=try await URLSession.shared.data(for:request(url))
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw CatalogError("Сервис не ответил на запрос.") }
        guard data.count <= maxBytes else { throw CatalogError("Ответ каталога слишком большой.") }
        return data
    }
    static func fromModrinth(_ tab:AddonTab,_ query:String) async throws -> [CatalogEntry] {
        var target=URLComponents(url:api.appendingPathComponent("search"),resolvingAgainstBaseURL:false)!
        let filters=[["project_type:"+tab.projectType],["versions:"+gameVersion]]
        let json=String(decoding:try JSONEncoder().encode(filters),as:UTF8.self)
        target.queryItems=[.init(name:"query",value:query),.init(name:"facets",value:json),
                           .init(name:"limit",value:"24"),.init(name:"index",value:query.isEmpty ? "downloads":"relevance")]
        guard let url=target.url else { throw URLError(.badURL) }
        let payload=try await fetchSmall(url,maxBytes:2*1024*1024)
        return try JSONDecoder().decode(ModrinthResponse.self,from:payload).hits.map { hit in
            CatalogEntry(id:hit.project_id,title:hit.title,description:hit.description,author:hit.author,
                         icon:hit.icon_url?.scheme == "https" ? hit.icon_url:nil,
                         page:URL(string:"https://modrinth.com/project/"+hit.project_id))
        }
    }

    static func getRegistry(_ query:String) async throws -> (Data,[CatalogEntry]) {
        let payload=try await fetchSmall(indexURL,maxBytes:16*1024*1024)
        let result=try JSONDecoder().decode(HorizonRegistry.self,from:payload).projects
            .filter { $0.kind=="mod" && ($0.versions ?? []).contains(where:{$0.game==gameVersion}) }
            .filter { query.isEmpty || ($0.name+" "+$0.id).localizedCaseInsensitiveContains(query) }
            .map { CatalogEntry(id:$0.id,title:$0.name,description:$0.summary ?? "Мод Horizon (.hmod)",
                         author:$0.authors?.joined(separator:", "),icon:nil,
                         page:URL(string:"https://horizon-rust.github.io/horizon-mods/")) }
        return (payload,result)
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
    static func installRegistry(_ bytes:Data,id:String) throws {
        let temporary=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".json")
        defer { try? FileManager.default.removeItem(at:temporary) }
        try bytes.write(to:temporary,options:.atomic)
        try checked(3,temporary,id)
    }

    static func save(_ source:URL,as name:String,tab:AddonTab) throws {
        let ext=(name as NSString).pathExtension.lowercased()
        guard nameIsSafe(name),tab.extensions.contains(ext),tab != .mods else {
            throw CatalogError("Формат файла не подходит для этого раздела.")
        }
        let fileSize=try source.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? -1
        guard fileSize > 0 && fileSize <= limit else { throw CatalogError("Выбери пакет размером до 64 МБ.") }
        let opcode:Int32 = tab == .textures ? 0 : (ext=="hshader" ? 2 : 1)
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
            .flatMap { $0.files.sorted { $0.primary && !$1.primary } }
        guard let file=files.first(where:{ f in
            tab.extensions.contains((f.filename as NSString).pathExtension.lowercased()) &&
            f.size > 0 && f.size <= limit && f.hashes["sha512"]?.count == 128 &&
            f.url.scheme == "https" && f.url.host == "cdn.modrinth.com"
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
    @State private var tab:AddonTab = .textures
    @State private var query=""
    @State private var entries:[CatalogEntry]=[]
    @State private var installed:[InstalledAddon]=[]
    @State private var status=""
    @State private var loading=false
    @State private var working: String?
    @State private var registry:Data?
    @State private var importing=false

    var body: some View {
        VStack(spacing:14) {
            Card {
                PanelHeading(title:"Каталог Java 26.3",icon:"square.grid.2x2")
                LazyVGrid(columns:[GridItem(.adaptive(minimum:112),spacing:8)],spacing:8) {
                    ForEach(AddonTab.allCases) { choice in
                        Button { tab=choice } label: {
                            Label(choice.title,systemImage:choice.icon)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth:.infinity,minHeight:44)
                                .foregroundStyle(tab == choice ? green:.white)
                                .background(tab == choice ? green.opacity(0.16):PanelLook.canvas,
                                            in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(.plain)
                         .accessibilityAddTraits(tab == choice ? .isSelected : [])
                    }
                }
                if tab != .installed {
                    HStack(spacing:8) {
                        TextField(tab == .mods ? "Поиск по Horizon" : "Поиск по Modrinth",text:$query)
                            .padding(10).background(PanelLook.canvas,in:RoundedRectangle(cornerRadius:8))
                            .submitLabel(.search).onSubmit { requestSearch() }
                        Button("Найти"){ requestSearch() }.buttonStyle(.borderedProminent)
                    }
                    if tab == .textures || tab == .shaders {
                        Button { importing=true } label: {
                            Label(tab == .textures ? "Импорт ZIP" : "Импорт ZIP / .hshader",systemImage:"square.and.arrow.down")
                        }.buttonStyle(.bordered)
                    }
                }
                Text(tab == .mods ? "Моды Horizon (.hmod). Моды Fabric и Forge сюда не подходят." :
                     tab == .shaders ? "Шейдеры ZIP и .hshader. Итоговая совместимость зависит от движка и GPU." :
                     tab == .installed ? "Установленные файлы доступны в соответствующих настройках игры." :
                     "Текстуры для Java 26.3. Пакеты с обязательными зависимостями не устанавливаются автоматически.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            }.disabled(working != nil || loading)
            if let working { ProgressView(working) }
            if loading { ProgressView("Загрузка каталога…") }
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(PanelLook.dim) }
            if tab == .installed {
                if installed.isEmpty {
                    Card { Label("Пока ничего не установлено",systemImage:"tray").foregroundStyle(PanelLook.dim) }
                }
                ForEach(installed) { file in
                    Card {
                        Label(file.name,systemImage:file.tab.icon).font(.subheadline)
                        Text(file.tab.title).font(.caption).foregroundStyle(green)
                    }
                }
            } else {
                ForEach(entries) { item in entryCard(item) }
                if entries.isEmpty && !loading && status.isEmpty { Text("Нажми «Найти», чтобы открыть список.").font(.footnote) }
            }
        }
        .onAppear { installed=AddonStore.installed() }
        .onChange(of:tab){ _,_ in entries=[];status="";query="";installed=AddonStore.installed() }
        .fileImporter(isPresented:$importing,allowedContentTypes:tab == .shaders ? [.zip,UTType(filenameExtension:"hshader") ?? .data]:[.zip]) { result in
            let category=tab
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
                    } catch { status=error.localizedDescription }
                }
            } catch {
                if (error as NSError).code != NSUserCancelledError { status=error.localizedDescription }
            }
        }
    }

    private func entryCard(_ item:CatalogEntry) -> some View {
        Card {
            HStack(alignment:.top,spacing:10) {
                AsyncImage(url:item.icon) { image in image.resizable().scaledToFill() }
                   placeholder:{ Image(systemName:tab.icon).foregroundStyle(green) }
                   .frame(width:40,height:40).background(PanelLook.canvas,in:RoundedRectangle(cornerRadius:8))
                   .clipShape(RoundedRectangle(cornerRadius:8))
                VStack(alignment:.leading,spacing:4) {
                    Text(item.title).font(.headline)
                    if let author=item.author { Text(author).font(.caption).foregroundStyle(green) }
                }
                Spacer(minLength:0)
            }
            Text(item.description).font(.footnote).foregroundStyle(PanelLook.dim)
            HStack {
                Button("Установить") { install(item) }.buttonStyle(.borderedProminent).disabled(working != nil || loading)
                if let url=item.page { Link("О проекте",destination:url).font(.footnote) }
            }
        }
    }

    private func requestSearch() {
        guard !loading,working == nil,tab != .installed else { return }
        let category=tab
        let text=query.trimmingCharacters(in:.whitespacesAndNewlines)
        loading=true
        status=""
        Task { @MainActor in
            defer { loading=false }
            do {
                if category == .mods {
                    let output=try await AddonStore.getRegistry(text)
                    registry=output.0
                    entries=output.1
                } else {
                    entries=try await AddonStore.fromModrinth(category,text)
                }
                if entries.isEmpty { status="Для Java 26.3 ничего не найдено." }
            } catch { entries=[];status=error.localizedDescription }
        }
    }
    private func install(_ entry:CatalogEntry) {
        guard working == nil else { return }
        let category=tab, bytes=registry, id=entry.id
        working="Скачиваю и проверяю пакет…"
        status=""
        Task { @MainActor in
            defer { working=nil }
            do {
                if category == .mods {
                    guard let bytes else { throw CatalogError("Сначала загрузи каталог Horizon.") }
                    try await Task.detached(priority:.userInitiated) { try AddonStore.installRegistry(bytes,id:id) }.value
                } else {
                    try await AddonStore.downloadProject(id,tab:category)
                }
                finishInstall()
            } catch { status=error.localizedDescription }
        }
    }
    private func finishInstall() {
        installed=AddonStore.installed()
        tab = .installed
    }
}
