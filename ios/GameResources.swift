import SwiftUI
import Foundation
import UniformTypeIdentifiers

private typealias ZipProgress = @convention(c) (Int32, UInt64, UInt64) -> Void
private typealias ZipError = @convention(c) (UnsafePointer<CChar>) -> Void

@_silgen_name("voxel_unpack_resources")
private func unpackResources(_ zip:UnsafePointer<CChar>, _ output:UnsafePointer<CChar>,
    _ progress:ZipProgress, _ failed:ZipError) -> Int32

private extension Notification.Name {
    static let voxelZipProgress = Self("voxelZipProgress")
    static let voxelZipFailure = Self("voxelZipFailure")
}

enum PersonalResources {
    static let root = Resources.docs.appendingPathComponent("java-resources-26.3",isDirectory:true)
    static let backup = Resources.docs.appendingPathComponent(".java-resources-26.3-old",isDirectory:true)
    static let maxDownload:Int64 = 1_073_741_824

    static func install(_ archive:URL, accessFiles:Bool) throws {
        let access = accessFiles && archive.startAccessingSecurityScopedResource()
        defer { if access { archive.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let staging = Resources.docs.appendingPathComponent(".voxel-import-"+UUID().uuidString,isDirectory:true)
        defer { try? fm.removeItem(at:staging) }
        let result=archive.path.withCString { src in staging.path.withCString { dst in
            unpackResources(src,dst,{ phase, done, total in
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name:.voxelZipProgress,object:nil,
                                                   userInfo:["phase":phase,"done":done,"total":total])
                }
            },{ reason in
                let msg=String(cString:reason)
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name:.voxelZipFailure,object:msg)
                }
            })
        }}
        guard result==1 else { throw Resources.Problem(detail:"Не удалось установить ZIP.") }
        if !fm.fileExists(atPath:root.path), fm.fileExists(atPath:backup.path) {
            try fm.moveItem(at:backup,to:root)
        }
        if fm.fileExists(atPath:backup.path) { try fm.removeItem(at:backup) }
        let hadOld = fm.fileExists(atPath:root.path)
        if hadOld { try fm.moveItem(at:root,to:backup) }
        do { try fm.moveItem(at:staging,to:root) }
        catch {
            if hadOld && !fm.fileExists(atPath:root.path) { try? fm.moveItem(at:backup,to:root) }
            throw error
        }
    }

    static func releaseLink(_ input:String) -> URL? {
        guard let u=URL(string:input.trimmingCharacters(in:.whitespacesAndNewlines)),
              u.scheme=="https", u.host?.lowercased()=="github.com", u.user==nil, u.password==nil,
              u.port==nil, u.fragment==nil,u.query==nil else {return nil}
        let p=u.pathComponents
        guard p.count==7, p[3]=="releases", p[4]=="download",
              p[6].lowercased().hasSuffix(".zip") else { return nil }
        return u
    }
}

private final class ResourceDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progress:(Int64,Int64)->Void
    private let finish:(Result<URL,Error>)->Void
    private var result:Result<URL,Error>?
    init(progress:@escaping (Int64,Int64)->Void, finish:@escaping (Result<URL,Error>)->Void) {
        self.progress=progress; self.finish=finish
    }
    private func problem(_ msg:String) -> Result<URL,Error> {
        .failure(Resources.Problem(detail:msg))
    }
    func start(_ url:URL) {
        let c=URLSessionConfiguration.ephemeral
        c.timeoutIntervalForResource=1800
        let session=URLSession(configuration:c,delegate:self,delegateQueue:nil)
        session.downloadTask(with:url).resume()
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        guard let u=request.url, u.scheme=="https", u.user==nil, u.password==nil,
              let domain=u.host?.lowercased(),
              domain=="github.com" || domain.hasSuffix(".githubusercontent.com") else {
            completionHandler(nil); return
        }
        completionHandler(request)
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didWriteData:Int64,
                    totalBytesWritten:Int64,totalBytesExpectedToWrite:Int64) {
        if totalBytesWritten>PersonalResources.maxDownload || totalBytesExpectedToWrite>PersonalResources.maxDownload {
            result=problem("Архив слишком большой. Максимум — 1 ГБ.")
            downloadTask.cancel()
        } else { progress(totalBytesWritten,totalBytesExpectedToWrite) }
    }
    func urlSession(_ session:URLSession,downloadTask:URLSessionDownloadTask,didFinishDownloadingTo location:URL) {
        guard result==nil else{return}
        guard let http=downloadTask.response as? HTTPURLResponse else {
            result=problem("Не удалось получить ZIP с GitHub.");return
        }
        guard http.statusCode==200 else {
            result=problem("GitHub не отдал ZIP. Проверь прямую ссылку на файл релиза. Если архив приватный, скачай его в Safari после входа и выбери «Импорт из Файлов».")
            return
        }
        do {
            let size=try location.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            guard size>0,Int64(size)<=PersonalResources.maxDownload else {
                result=problem("Архив пуст или слишком большой.");return
            }
            let staged=FileManager.default.temporaryDirectory.appendingPathComponent("voxel-"+UUID().uuidString+".zip")
            try FileManager.default.moveItem(at:location,to:staged)
            result = .success(staged)
        } catch { result = .failure(error) }
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
        finish(result ?? .failure(error ?? Resources.Problem(detail:"Загрузка ZIP не завершилась.")))
        session.finishTasksAndInvalidate()
    }
}

struct GameResourcesView:View {
    @Environment(\.dismiss) private var dismiss
    private let bundledRelease = "https://github.com/MEDA898/voxel-resources-check/releases/download/resources/resources.zip"
    @State private var choosing = false
    @State private var busy = false
    @State private var label = ""
    @State private var fraction:Double? = nil
    @State private var detail = ""
    @State private var issue = ""
    @State private var unpackIssue = ""
    let didInstall:()->Void

    private func download() {
        guard let link=PersonalResources.releaseLink(bundledRelease) else {
            issue="В сборке указана неверная ссылка на ресурсы.";return
        }
        busy=true; label="Загрузка"; fraction=nil; detail=""; unpackIssue=""
        ResourceDownload(progress:{done,total in
            DispatchQueue.main.async {
                guard busy,label=="Загрузка" else{return}
                fraction=total>0 ? min(1,Double(done)/Double(total)) : nil
                detail=ByteCountFormatter.string(fromByteCount:done,countStyle:.file)
            }
        },finish:{result in
            DispatchQueue.main.async {
                switch result {
                case .success(let zip): install(zip,downloaded:true)
                case .failure(let error): busy=false; label=""; issue=error.localizedDescription
                }
            }
        }).start(link)
    }

    private func install(_ zip:URL,downloaded:Bool) {
        busy=true; label="Проверка архива"; fraction=nil; detail=""; unpackIssue=""
        Task { @MainActor in
            do {
                try await Task.detached(priority:.userInitiated) {
                    defer { if downloaded { try? FileManager.default.removeItem(at:zip) } }
                    try PersonalResources.install(zip,accessFiles:!downloaded)
                }.value
                label="Готово"; fraction=1; detail=""; didInstall()
            } catch {
                label=""; fraction=nil
                issue=unpackIssue.isEmpty ? error.localizedDescription : unpackIssue
            }
            busy=false
        }
    }

    var body:some View {
        HorizonPanel(title:"Ресурсы игры",subtitle:"Текстуры и звуки для Java Edition 26.3.",
                     icon:"shippingbox",section:"ПАКЕТ РЕСУРСОВ",closeEnabled:!busy,close:{dismiss()}) {
            Card {
                PanelHeading(title:"Java 26.3",icon:"square.3.layers.3d")
                let installed = FileManager.default.fileExists(
                    atPath:PersonalResources.root.appendingPathComponent("horizon-resources.json").path)
                Label(installed ? "Личный пакет подключён" : "Используется встроенный тестовый пакет",
                      systemImage:installed ? "checkmark.circle.fill" : "cube")
                    .font(.subheadline)
                    .foregroundStyle(installed ? Color.mint : PanelLook.dim)
            }
            Card {
                PanelHeading(title:"Подключить пакет",icon:"tray.and.arrow.down")
                Button(action:download) {
                    PanelOption(title:"Загрузить",subtitle:"Использовать ссылку на релиз GitHub.",
                                icon:"arrow.down.circle.fill",selected:false,compact:true)
                }.buttonStyle(.plain).disabled(busy)
                Button {choosing=true} label:{
                    PanelOption(title:"Импорт из Файлов",subtitle:"Выбрать ZIP на iPhone или в облаке.",
                                icon:"folder",selected:false,compact:true)
                }.buttonStyle(.plain).disabled(busy)
                Text("Импорт папку миров не меняет.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            }
            if !label.isEmpty {
                Card {
                    PanelHeading(title:"Установка",icon:"clock.arrow.circlepath")
                    if let fraction {
                        ProgressView("\(label): \(Int(fraction*100))%",value:fraction)
                    } else { ProgressView(label) }
                    if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(PanelLook.dim) }
                }
            }
        }
        .interactiveDismissDisabled(busy)
        .fileImporter(isPresented:$choosing,allowedContentTypes:[.zip]) { result in
            switch result {
            case .success(let file): install(file,downloaded:false)
            case .failure(let error): issue=error.localizedDescription
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:.voxelZipProgress)) { n in
            guard busy,let stage=n.userInfo?["phase"] as? Int32 else{return}
            if stage==0 {label="Проверка архива"; fraction=nil}
            else if stage==1,let done=n.userInfo?["done"] as? UInt64,let total=n.userInfo?["total"] as? UInt64,total>0 {
                label="Распаковка"; fraction=min(1,Double(done)/Double(total))
            } else if stage==2 {label="Установка"; fraction=nil}
        }
        .onReceive(NotificationCenter.default.publisher(for:.voxelZipFailure)) { n in
            if busy,let msg=n.object as? String { unpackIssue=msg }
        }
        .alert("Ресурсы игры",isPresented:Binding(get:{!issue.isEmpty},set:{if !$0 {issue=""}})) {
            Button("OK"){issue=""}
        } message:{Text(issue)}
    }
}
