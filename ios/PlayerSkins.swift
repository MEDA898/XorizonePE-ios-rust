import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers

enum SkinPreset: String, CaseIterable, Identifiable {
    case steve, alex, ari, efe, kai, makena, noor, sunny, zuri, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .steve: "Стив"
        case .alex: "Алекс"
        case .ari: "Ари"
        case .efe: "Эфе"
        case .kai: "Кай"
        case .makena: "Макена"
        case .noor: "Нур"
        case .sunny: "Санни"
        case .zuri: "Зури"
        case .custom: "Свой скин"
        }
    }
    var slim: Bool { self == .alex }
}

struct SkinSelection: Codable {
    var preset: SkinPreset.RawValue
    var slim: Bool

    static var location: URL { Resources.docs.appendingPathComponent("horizon-pe-skin.json") }
    static var imported: URL { Resources.docs.appendingPathComponent("horizon-pe-user-skin.png") }

    static func load() -> Self {
        guard let data = try? Data(contentsOf:location),
              let selection = try? JSONDecoder().decode(Self.self,from:data),
              SkinPreset(rawValue:selection.preset) != nil else {
            return .init(preset:"steve",slim:false)
        }
        return selection
    }

    func write() throws {
        try FileManager.default.createDirectory(at:Resources.docs,withIntermediateDirectories:true)
        try JSONEncoder().encode(self).write(to:Self.location,options:.atomic)
    }

    static func url(_ preset: SkinPreset, slim: Bool) -> URL? {
        if preset == .custom { return FileManager.default.fileExists(atPath:imported.path) ? imported : nil }
        let model = slim ? "slim" : "wide"
        let relative = "assets/minecraft/textures/entity/player/\(model)/\(preset.rawValue).png"
        return [PersonalResources.root,PersonalResources.backup,Resources.root]
            .map { $0.appendingPathComponent(relative) }
            .first { FileManager.default.fileExists(atPath:$0.path) }
    }

    static func importPNG(_ source: URL) throws {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let max = 1024*1024
        let h = try FileHandle(forReadingFrom:source)
        defer { try? h.close() }
        guard let bytes = try h.read(upToCount:max+1), bytes.count <= max,
              let image = CGImageSourceCreateWithData(bytes as CFData,nil),
              (CGImageSourceGetType(image) as String?) == UTType.png.identifier,
              CGImageSourceGetCount(image) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(image,0,nil) as? [CFString:Any],
              props[kCGImagePropertyPixelWidth] as? Int == 64,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              height == 64 || height == 32,
              CGImageSourceCreateImageAtIndex(image,0,nil) != nil else {
            throw LocalFailure(detail:"Выбери PNG-скин размером 64 × 64 или 64 × 32, до 1 МБ.")
        }
        try FileManager.default.createDirectory(at:Resources.docs,withIntermediateDirectories:true)
        try bytes.write(to:imported,options:.atomic)
        try SkinSelection(preset:"custom",slim:false).write()
    }

    struct LocalFailure: LocalizedError {
        let detail: String
        var errorDescription: String? { detail }
    }
}

struct PlayerSkinPanel: View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @State private var selection = SkinSelection.load()
    @State private var importing = false
    @State private var issue: String?
    @State private var nonce = 0
    private var active: SkinPreset { SkinPreset(rawValue:selection.preset) ?? .steve }

    var body: some View {
        Card {
            PanelHeading(title:"Скин игрока",icon:"person.crop.square")
            HStack(spacing:15) {
                skinPreview
                VStack(alignment:.leading,spacing:6) {
                    Text(active.title).font(.headline)
                    Text(selection.slim ? "Тонкие руки · 3 px" : "Обычные руки · 4 px")
                        .font(.caption).foregroundStyle(PanelLook.dim)
                    Text("Выбран для следующего запуска").font(.caption2).foregroundStyle(look == .panorama ? Lagoon.ice : green)
                }
                Spacer(minLength:0)
            }.frame(maxWidth:.infinity,alignment:.leading)
            LazyVGrid(columns:[GridItem(.adaptive(minimum:84),spacing:8)],spacing:8) {
                ForEach(SkinPreset.allCases.filter { $0 != .custom || SkinSelection.url(.custom,slim:selection.slim) != nil }) { preset in
                    Button { choose(preset,slim:preset == .custom ? selection.slim : preset.slim) } label: {
                        Text(preset.title).font(.caption.weight(.semibold))
                            .foregroundStyle(active == preset && look == .classic ? green : .white)
                            .frame(maxWidth:.infinity,minHeight:44)
                            .modifier(ThemeTile(selected:active == preset,fill:active == preset ? green.opacity(0.15) : PanelLook.canvas,
                                                edge:active == preset ? green.opacity(0.7) : PanelLook.stroke,radius:8))
                    }.buttonStyle(ChoicePress()).accessibilityAddTraits(active == preset ? .isSelected : [])
                }
            }
            if active == .custom {
                Picker("Модель скина",selection:Binding(get:{selection.slim},set:{choose(.custom,slim:$0)})) {
                    Text("Обычные руки").tag(false)
                    Text("Тонкие руки").tag(true)
                }.launcherPicker(look)
            }
            Button { importing = true } label: {
                Label("Импорт PNG из «Файлов»",systemImage:"square.and.arrow.down")
            }.launcherAction(look)
            if let issue { Text(issue).font(.caption).foregroundStyle(.orange) }
            Text("Пресеты берутся из подключённого пакета. В сетевой игре другие игроки видят скин, предоставленный аккаунтом или сервером.")
                .font(.footnote).foregroundStyle(PanelLook.dim)
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.png]) { result in
            do {
                try SkinSelection.importPNG(result.get())
                selection = .load()
                nonce += 1
                issue = nil
            } catch {
                if (error as NSError).code != NSUserCancelledError { issue = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private var skinPreview: some View {
        if let url=SkinSelection.url(active,slim:selection.slim),
           let pixels=UIImage(contentsOfFile:url.path)?.cgImage {
            PixelSkinPreview(pixels:pixels,slim:selection.slim)
                .id(nonce)
                .accessibilityLabel("Превью: \(active.title)")
                .frame(width:78,height:102)
                .background(PanelLook.canvas,in:RoundedRectangle(cornerRadius:10))
        } else {
            Image(systemName:"person.crop.square").font(.largeTitle)
                .foregroundStyle(PanelLook.dim).frame(width:78,height:102)
                .background(PanelLook.canvas,in:RoundedRectangle(cornerRadius:10))
                .accessibilityLabel("Превью недоступно")
        }
    }

    private func choose(_ preset:SkinPreset, slim:Bool) {
        guard SkinSelection.url(preset,slim:slim) != nil || preset == .steve else {
            issue = "Подключи пакет ресурсов Java 26.3, чтобы выбрать этот скин."
            return
        }
        do {
            let next = SkinSelection(preset:preset.rawValue,slim:slim)
            try next.write()
            selection = next
            issue = nil
        } catch { issue = error.localizedDescription }
    }
}

private struct PixelSkinPreview: View {
    let pixels: CGImage
    let slim: Bool

    var body: some View {
        Canvas { canvas, size in
            let unit = min(size.height / 34, size.width / 18)
            let left = (size.width - 16 * unit) / 2
            let top = (size.height - 32 * unit) / 2
            func face(_ sx: Int, _ sy: Int, _ wide: Int, _ high: Int,
                      _ dx: Int, _ dy: Int, flip: Bool = false) {
                guard let crop = pixels.cropping(to:CGRect(x:CGFloat(sx),y:CGFloat(sy),width:CGFloat(wide),height:CGFloat(high))) else { return }
                let image = UIImage(cgImage:crop,scale:1,orientation:flip ? .upMirrored : .up)
                let rect = CGRect(x:left+CGFloat(dx)*unit,y:top+CGFloat(dy)*unit,
                                  width:CGFloat(wide)*unit,height:CGFloat(high)*unit)
                canvas.draw(Image(uiImage:image).resizable().interpolation(.none),in:rect)
            }
            let w = slim ? 3 : 4
            face(8,8,8,8,4,0)
            face(20,20,8,12,4,8)
            face(44,20,w,12,4-w,8)
            face(pixels.height == 64 ? 36 : 44,pixels.height == 64 ? 52 : 20,w,12,12,8,flip:pixels.height == 32)
            face(4,20,4,12,4,20)
            face(pixels.height == 64 ? 20 : 4,pixels.height == 64 ? 52 : 20,4,12,8,20,flip:pixels.height == 32)
            face(40,8,8,8,4,0)
            if pixels.height == 64 {
                face(20,36,8,12,4,8)
                face(44,36,w,12,4-w,8)
                face(52,52,w,12,12,8)
                face(4,36,4,12,4,20)
                face(4,52,4,12,8,20)
            }
        }
    }
}
