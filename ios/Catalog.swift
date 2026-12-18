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
    var preview:URL? = nil
    var downloads:Int? = nil
    let page:URL?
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
        request.setValue("HorizonPE/0.22.1 (github.com/MEDA898/voxel-ios-rust)",forHTTPHeaderField:"User-Agent")
        return request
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
                         icon:previewURL(hit.icon_url),preview:previewURL(hit.featured_gallery),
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

    static func registryMatches(_ payload:Data,_ query:String) throws -> [CatalogEntry] {
        try JSONDecoder().decode(HorizonRegistry.self,from:payload).projects
            .filter { $0.kind=="mod" && ($0.versions ?? []).contains(where:{$0.game==gameVersion}) }
            .filter { query.isEmpty || ($0.name+" "+$0.id).localizedCaseInsensitiveContains(query) }
            .map { CatalogEntry(id:$0.id,title:$0.name,description:$0.summary ?? "Мод Horizon (.hmod)",
                         author:$0.authors?.joined(separator:", "),icon:nil,
                         page:URL(string:"https://horizon-rust.github.io/horizon-mods/")) }
    }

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
    @State private var fetching=true
    @State private var pageLoading=false
    @State private var working: String?
    @State private var registry:Data?
    @State private var importing=false
    @State private var pendingRemoval:InstalledAddon?
    @State private var nextOffset:Int?
    @State private var revision=0

    private struct SearchKey:Equatable {
        let tab:AddonTab
        let query:String
        let revision:Int
    }
    private var key:SearchKey { SearchKey(tab:tab,query:query.trimmingCharacters(in:.whitespacesAndNewlines),revision:revision) }
    private var visibleInstalled:[InstalledAddon] {
        let text=key.query
        return installed.filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) }
    }

    var body: some View {
        VStack(spacing:16) {
            selector
            if let working { ProgressView(working).font(.footnote) }
            if tab == .installed {
                installedList
            } else {
                results
            }
        }
        .onAppear { installed=AddonStore.installed() }
        .task(id:key) { await reload(key) }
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

    private var selector:some View {
        Card {
            HStack {
                PanelHeading(title:"Библиотека дополнений",icon:"square.grid.2x2")
                Spacer(minLength:4)
                Text("Java 26.3").font(.caption2.weight(.semibold))
                    .padding(.horizontal,7).padding(.vertical,4)
                    .foregroundStyle(green).background(green.opacity(0.13),in:Capsule())
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:112),spacing:8)],spacing:8) {
                ForEach(AddonTab.allCases) { choice in
                    Button { changeTab(choice) } label: {
                        Label(choice.title,systemImage:choice.icon)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth:.infinity,minHeight:44)
                            .foregroundStyle(tab == choice ? green:.white)
                            .background(tab == choice ? green.opacity(0.17):PanelLook.canvas,
                                        in:RoundedRectangle(cornerRadius:9))
                            .overlay(RoundedRectangle(cornerRadius:9)
                                .strokeBorder(tab == choice ? green.opacity(0.6):PanelLook.stroke))
                    }.buttonStyle(.plain)
                     .accessibilityAddTraits(tab == choice ? .isSelected : [])
                }
            }
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass").foregroundStyle(green)
                TextField(tab == .installed ? "Поиск в установленных" : "Поиск по названию",text:$query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                    .accessibilityIdentifier("catalog-search")
                if !query.isEmpty {
                    Button { query="" } label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).foregroundStyle(PanelLook.dim).accessibilityLabel("Очистить поиск")
                }
            }.padding(.horizontal,12).frame(minHeight:46)
                .background(PanelLook.canvas,in:RoundedRectangle(cornerRadius:9))
            if tab == .textures || tab == .shaders {
                Button { importing=true } label: {
                    Label(tab == .textures ? "Импорт ZIP" : "Импорт ZIP / .hshader",systemImage:"square.and.arrow.down")
                }.buttonStyle(.bordered)
            }
        }.disabled(working != nil)
    }

    @ViewBuilder private var results:some View {
        HStack {
            Text(key.query.isEmpty ? "Популярное" : "Результаты").font(.headline)
            Spacer()
            Text(tab == .mods ? "HORIZON REGISTRY" : "MODRINTH").font(.caption2.monospaced())
                .foregroundStyle(PanelLook.dim)
        }.padding(.horizontal,3)
        if fetching && entries.isEmpty {
            Card { ProgressView("Загружаю \(tab.title.lowercased())…") }
        }
        if !status.isEmpty {
            Card {
                Text(status).font(.footnote)
                Button("Повторить") { revision += 1 }.buttonStyle(.bordered)
            }
        } else if entries.isEmpty && !fetching {
            Card {
                Label(key.query.isEmpty ? "Нет пакетов для Java 26.3" : "Ничего не найдено",
                      systemImage:"magnifyingglass").font(.subheadline)
                Text(key.query.isEmpty ? "Список появится, когда каталог добавит совместимые пакеты." :
                     "Попробуй другое название.").font(.caption).foregroundStyle(PanelLook.dim)
            }
        }
        ForEach(entries) { item in entryCard(item) }
        if let more=nextOffset {
            Button { Task { await loadMore(more,for:key) } } label: {
                if pageLoading { ProgressView() }
                else { Label("Показать ещё",systemImage:"arrow.down.circle") }
            }.buttonStyle(.bordered).disabled(pageLoading || fetching || working != nil)
        }
    }

    @ViewBuilder private var installedList:some View {
        if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.orange) }
        if visibleInstalled.isEmpty {
            Card {
                Label(installed.isEmpty ? "Пока ничего не установлено" : "Ничего не найдено",
                      systemImage:installed.isEmpty ? "tray" : "magnifyingglass")
                Text(installed.isEmpty ? "Установленные текстуры, шейдеры и моды появятся здесь." : "Попробуй другое имя файла.")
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
                                    .font(.caption2.monospaced()).foregroundStyle(green)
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

    private func entryCard(_ item:CatalogEntry) -> some View {
        Card {
            if let hero=item.preview {
                GeometryReader { geo in
                    AsyncImage(url:hero) { image in
                        image.resizable().scaledToFill()
                            .frame(width:geo.size.width,height:geo.size.height)
                    } placeholder: {
                        LinearGradient(colors:[green.opacity(0.25),PanelLook.canvas],startPoint:.topTrailing,endPoint:.bottomLeading)
                            .overlay { Image(systemName:tab.icon).foregroundStyle(green) }
                    }
                }.frame(height:116).clipShape(RoundedRectangle(cornerRadius:9)).accessibilityHidden(true)
            }
            HStack(alignment:.center,spacing:10) {
                AsyncImage(url:item.icon) { image in image.resizable().scaledToFill() }
                   placeholder:{ Image(systemName:tab.icon).foregroundStyle(green) }
                   .frame(width:42,height:42).background(PanelLook.canvas,in:RoundedRectangle(cornerRadius:8))
                   .clipShape(RoundedRectangle(cornerRadius:8)).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:4) {
                    Text(item.title).font(.headline)
                    if let author=item.author { Text(author).font(.caption).foregroundStyle(green) }
                }
                Spacer(minLength:4)
                if let downloads=item.downloads {
                    Label(downloads.formatted(.number.notation(.compactName)),systemImage:"arrow.down.circle")
                        .font(.caption2).foregroundStyle(PanelLook.dim)
                }
            }
            Text(item.description).font(.footnote).foregroundStyle(PanelLook.dim)
                .lineLimit(3)
            HStack {
                Button { install(item) } label:{ Label("Установить",systemImage:"arrow.down") }
                    .buttonStyle(.borderedProminent).disabled(working != nil || fetching)
                if let url=item.page { Link("О проекте",destination:url).font(.footnote) }
            }
        }
    }

    private func changeTab(_ choice:AddonTab) {
        guard choice != tab else {return}
        entries=[];status="";query="";nextOffset=nil;tab=choice
        fetching=choice != .installed
        if choice == .installed { installed=AddonStore.installed() }
    }

    @MainActor private func reload(_ request:SearchKey) async {
        if request.tab == .installed { installed=AddonStore.installed();fetching=false;return }
        fetching=true
        status=""
        nextOffset=nil
        do {
            if !request.query.isEmpty {try await Task.sleep(nanoseconds:320_000_000)}
            try Task.checkCancellation()
            if request.tab == .mods {
                let payload:Data
                if let registry {payload=registry}
                else {payload=try await AddonStore.fetchSmall(AddonStore.indexURL,maxBytes:16*1024*1024)}
                let hits=try AddonStore.registryMatches(payload,request.query)
                guard !Task.isCancelled,key==request else {return}
                registry=payload
                entries=hits
            } else {
                let page=try await AddonStore.fromModrinth(request.tab,request.query,offset:0)
                guard !Task.isCancelled,key==request else {return}
                entries=page.entries;nextOffset=page.next
            }
            fetching=false
            #if HORIZON_CATALOG_TEST
            NotificationCenter.default.post(name:Notification.Name("catalogTestResult"),
                object:"\(request.tab.rawValue):\(request.query):\(entries.count)")
            #endif
        } catch {
            guard !Task.isCancelled,key==request else {return}
            entries=[];fetching=false;status=error.localizedDescription
        }
    }

    @MainActor private func loadMore(_ offset:Int,for request:SearchKey) async {
        guard !pageLoading,request.tab == .textures || request.tab == .shaders else {return}
        pageLoading=true
        defer {pageLoading=false}
        do {
            let page=try await AddonStore.fromModrinth(request.tab,request.query,offset:offset)
            guard key==request else {return}
            let known=Set(entries.map(\.id))
            entries.append(contentsOf:page.entries.filter{!known.contains($0.id)})
            nextOffset=page.next
        } catch { if key==request {status=error.localizedDescription} }
    }

    private func delete(_ item:InstalledAddon) {
        pendingRemoval=nil
        working="Удаляю дополнение…"
        Task { @MainActor in
            defer {working=nil}
            do {
                try await Task.detached(priority:.userInitiated) { try AddonStore.remove(item) }.value
                installed=AddonStore.installed()
                status=""
                #if HORIZON_CATALOG_TEST
                NotificationCenter.default.post(name:Notification.Name("catalogTestResult"),
                    object:"removed:\(item.name):\(installed.count)")
                #endif
            } catch { status=error.localizedDescription }
        }
    }

    private func install(_ entry:CatalogEntry) {
        guard working == nil else { return }
        let category=tab, bytes=registry, id=entry.id
        working="Скачиваю и проверяю пакет…"
        status=""
        Task { @MainActor in
            defer {working=nil}
            do {
                if category == .mods {
                    guard let bytes else { throw CatalogError("Сначала загрузи каталог Horizon.") }
                    try await Task.detached(priority:.userInitiated) { try AddonStore.installRegistry(bytes,id:id) }.value
                } else {
                    try await AddonStore.downloadProject(id,tab:category)
                }
                finishInstall()
            } catch {status=error.localizedDescription}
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
                         downloads:nil,page:nil)
        } : [],next:nil)
    }
}
#endif
