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
    @State private var pickedSkin: URL?
    @State private var issue: String?
    @State private var nonce = 0
    @Environment(\.accessibilityReduceTransparency) private var opaqueGlass
    private var active: SkinPreset { SkinPreset(rawValue:selection.preset) ?? .steve }

    var body: some View {
        Group {
            if look == .panorama {
                VStack(alignment:.leading,spacing:14) { skinContents }
                    .frame(maxWidth:.infinity,alignment:.leading).padding(16)
                    .modifier(PanoramaProfileGlass(opaque:opaqueGlass))
            } else {
                Card { skinContents }
            }
        }
        .sheet(isPresented:$importing,onDismiss:applyPickedSkin) {
            SkinPNGPicker { file in
                pickedSkin = file
                importing = false
            }
        }
    }

    private func applyPickedSkin() {
        guard let file = pickedSkin else { return }
        pickedSkin = nil
        defer { SkinPNGPicker.removeImportedCopy(file) }
        do {
            try SkinSelection.importPNG(file)
            selection = .load()
            nonce += 1
            issue = nil
        } catch let error as SkinSelection.LocalFailure {
            issue = error.localizedDescription
        } catch {
            issue = "Не удалось открыть или сохранить выбранный скин. Скачай PNG в «Файлы» и попробуй снова."
        }
    }

    @ViewBuilder private var skinContents: some View {
        if look == .panorama {
            Text("Скин игрока").font(.title3.bold()).accessibilityAddTraits(.isHeader)
        } else {
            PanelHeading(title:"Скин игрока",icon:"person.crop.square")
        }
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
                    .background {
                        if preset == .alex {
                            Color.clear.assistantEndpoint(.control(.alex)) { action in
                                guard action == .alex, !importing else { return "Выбор скина недоступен." }
                                choose(.alex,slim:SkinPreset.alex.slim)
                                return issue ?? (SkinSelection.load().preset == SkinPreset.alex.rawValue ? nil : "Не удалось сохранить скин.")
                            }
                        }
                    }
            }
        }
        if active == .custom {
            Picker("Модель скина",selection:Binding(get:{selection.slim},set:{choose(.custom,slim:$0)})) {
                Text("Обычные руки").tag(false)
                Text("Тонкие руки").tag(true)
            }.launcherPicker(look)
        }
        Button { importing = true } label: {
            Label("Выбрать PNG из файлов",systemImage:"square.and.arrow.down")
        }.launcherAction(look)
        .assistantEndpoint(.control(.skinPNG)) { action in
            guard action == .skinPicker, !importing, pickedSkin == nil else { return "Выбор файла уже открыт." }
            importing = true
            return nil
        }
        if let issue { Text(issue).font(.caption).foregroundStyle(.orange) }
        Text("Пресеты берутся из подключённого пакета. В сетевой игре другие игроки видят скин, предоставленный аккаунтом или сервером.")
            .font(.footnote).foregroundStyle(PanelLook.dim)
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

struct PixelSkinPreview: View {
    let pixels: CGImage
    let slim: Bool
    var yaw: Double = 0

    // Texture net: [right, front, left, back] under the top/bottom row.
    private enum Side: CaseIterable {
        case right, front, left, back

        var oppositeWhenMirrored: Side {
            switch self {
            case .right: .left
            case .left: .right
            case .front: .front
            case .back: .back
            }
        }
    }

    private struct Part {
        let x, y, width, height, depth: Int
        let u, v: Int
        let overlayU, overlayV: Int?
        var mirrored = false

        func uv(_ side: Side, overlay: Bool) -> CGRect? {
            guard let u = overlay ? overlayU : self.u, let v = overlay ? overlayV : self.v else { return nil }
            let source = mirrored ? side.oppositeWhenMirrored : side
            let offset: Int
            let span: Int
            switch source {
            case .right: (offset, span) = (0, depth)
            case .front: (offset, span) = (depth, width)
            case .left: (offset, span) = (depth + width, depth)
            case .back: (offset, span) = (2 * depth + width, width)
            }
            return CGRect(x: CGFloat(u + offset), y: CGFloat(v + depth),
                          width: CGFloat(span), height: CGFloat(height))
        }
    }

    private struct Face {
        let part: Part
        let side: Side
        let minX, maxX, depth: Double
        let index: Int
    }

    var body: some View {
        Canvas { canvas, size in
            guard pixels.width == 64, pixels.height == 32 || pixels.height == 64,
                  size.width > 0, size.height > 0 else { return }
            let modern = pixels.height == 64
            // Legacy 64x32 textures have only the wide right limbs.
            let arm = slim && modern ? 3 : 4
            let parts: [Part] = [
                Part(x: -4, y: 0, width: 8, height: 8, depth: 8, u: 0, v: 0,
                     overlayU: 32, overlayV: 0),
                Part(x: -4, y: 8, width: 8, height: 12, depth: 4, u: 16, v: 16,
                     overlayU: modern ? 16 : nil, overlayV: modern ? 32 : nil),
                Part(x: -4-arm, y: 8, width: arm, height: 12, depth: 4, u: 40, v: 16,
                     overlayU: modern ? 40 : nil, overlayV: modern ? 32 : nil),
                Part(x: 4, y: 8, width: arm, height: 12, depth: 4,
                     u: modern ? 32 : 40, v: modern ? 48 : 16,
                     overlayU: modern ? 48 : nil, overlayV: modern ? 48 : nil, mirrored: !modern),
                Part(x: -4, y: 20, width: 4, height: 12, depth: 4, u: 0, v: 16,
                     overlayU: modern ? 0 : nil, overlayV: modern ? 32 : nil),
                Part(x: 0, y: 20, width: 4, height: 12, depth: 4,
                     u: modern ? 16 : 0, v: modern ? 48 : 16,
                     overlayU: modern ? 0 : nil, overlayV: modern ? 48 : nil, mirrored: !modern),
            ]
            let angle = (yaw.isFinite ? yaw.truncatingRemainder(dividingBy: 360) : 0) * Double.pi / 180
            let c = cos(angle), s = sin(angle)
            func projected(_ x: Double, _ z: Double) -> (x: Double, z: Double) {
                (x * c + z * s, -x * s + z * c)
            }

            var faces: [Face] = []
            for part in parts {
                let left = Double(part.x), right = Double(part.x + part.width)
                let front = Double(part.depth) / 2, back = -front
                for side in Side.allCases {
                    // Start and end follow the left-to-right UV order of each face.
                    let edges: ((Double, Double), (Double, Double))
                    switch side {
                    case .right: edges = ((left, back), (left, front))
                    case .front: edges = ((left, front), (right, front))
                    case .left: edges = ((right, front), (right, back))
                    case .back: edges = ((right, back), (left, back))
                    }
                    let a = projected(edges.0.0, edges.0.1)
                    let b = projected(edges.1.0, edges.1.1)
                    guard b.x - a.x > 0.0001 else { continue } // cull hidden / edge-on faces
                    faces.append(Face(part: part, side: side, minX: a.x, maxX: b.x,
                                      depth: (a.z + b.z) / 2, index: faces.count))
                }
            }

            let unit = min(size.height / 34, size.width / 18)
            let center = size.width / 2
            let top = (size.height - 32 * unit) / 2
            for face in faces.sorted(by: {
                $0.depth == $1.depth ? $0.index < $1.index : $0.depth < $1.depth
            }) {
                let rect = CGRect(x: center + CGFloat(face.minX) * unit,
                                  y: top + CGFloat(face.part.y) * unit,
                                  width: CGFloat(face.maxX - face.minX) * unit,
                                  height: CGFloat(face.part.height) * unit)
                for overlay in [false, true] {
                    guard let uv = face.part.uv(face.side, overlay: overlay),
                          CGRect(x: 0, y: 0, width: CGFloat(pixels.width), height: CGFloat(pixels.height)).contains(uv),
                          let crop = pixels.cropping(to: uv) else { continue }
                    let image = UIImage(cgImage: crop, scale: 1,
                                        orientation: face.part.mirrored ? .upMirrored : .up)
                    canvas.draw(Image(uiImage: image).resizable().interpolation(.none), in: rect)
                }
            }
        }
    }
}

extension SkinSelection {
    static func pixels(_ preset: SkinPreset, slim: Bool) -> CGImage? {
        guard let url = url(preset,slim:slim),
              let image = UIImage(contentsOfFile:url.path)?.cgImage,
              image.width == 64, image.height == 64 || image.height == 32 else { return nil }
        return image
    }
}

struct PanoramaQuickProfile<Header: View>: View {
    @Binding var nick: String
    let validateNick: (String) -> String?
    let selection: SkinSelection
    var skinListHeight: CGFloat = 138
    var embeddedExpanded: Bool? = nil
    @ViewBuilder var toggle: () -> Header
    let didChangeSkin: () -> Void
    let didSaveNick: () -> Void
    let more: () -> Void
    @State private var draft = ""
    @State private var choosingSkin = false
    @State private var issue: String?
    @FocusState private var editing: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    private var active: SkinPreset { SkinPreset(rawValue:selection.preset) ?? .steve }

    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            toggle()
            profileControls
                .opacity(embeddedExpanded == false ? 0 : 1)
                .allowsHitTesting(embeddedExpanded != false)
                .accessibilityHidden(embeddedExpanded == false)
        }
        .padding(.horizontal,10).padding(.bottom,5)
        .frame(maxWidth:.infinity,alignment:.leading)
        .assistantKeepOpen(embeddedExpanded == true && draft != nick)
        .onAppear { draft = nick }
        .onChange(of:nick) { previous, next in if draft == previous { draft = next } }
        .onChange(of:embeddedExpanded) { _, visible in
            if visible == false { editing = false; choosingSkin = false; issue = nil; draft = nick }
        }
        .modifier(PanoramaProfileGlass(opaque:opaque,enabled:embeddedExpanded == nil))
    }

    @ViewBuilder private var profileControls: some View {
        HStack(spacing:6) {
            TextField("Ник игрока",text:$draft)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.done).focused($editing).onSubmit(saveNick)
                .padding(.horizontal,10).frame(minHeight:44)
                .background(.black.opacity(0.23),in:RoundedRectangle(cornerRadius:12))
                .accessibilityLabel("Ник игрока")
                .assistantEndpoint(.quickNick) { action in
                    guard case .quickProfile(let name?) = action, embeddedExpanded == true,
                          draft == nick, validateNick(name) != nil else {
                        return "Поле недоступно или уже менялось. Ник не сохранён."
                    }
                    draft = name
                    issue = nil
                    return nil
                }
            Button(action:saveNick) {
                Image(systemName:"checkmark").font(.body.bold())
                    .frame(width:44,height:44)
                    .background(Lagoon.blue.opacity(0.30),in:RoundedRectangle(cornerRadius:12))
                    .contentShape(Rectangle())
            }.accessibilityLabel("Сохранить ник")
            .assistantEndpoint(.quickSave) { action in
                guard case .quickProfile(let exact?) = action, embeddedExpanded == true,
                      exact == draft, validateNick(exact) != nil else { return "Ник изменился. Сохранение остановлено." }
                saveNick()
                return nick == exact ? nil : "Не удалось подтвердить сохранение ника."
            }
        }
        HStack(spacing:6) {
            Button {
                editing = false
                choosingSkin.toggle()
            } label: {
                HStack(spacing:6) {
                    Label(active.title,systemImage:"tshirt").lineLimit(1)
                    Image(systemName:choosingSkin ? "chevron.up" : "chevron.down")
                        .font(.caption.bold()).accessibilityHidden(true)
                }
                .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
             .accessibilityLabel("Скин: \(active.title)")
             .accessibilityHint(choosingSkin ? "Свернуть список скинов" : "Открыть список скинов")
             .accessibilityIdentifier("quick-profile-skins")
            Button { editing = false; more() } label: {
                Label("Больше",systemImage:"chevron.right").lineLimit(1)
                    .frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityHint("Открыть полный профиль")
                .assistantTarget(.page(.profile))
        }.font(.subheadline.bold()).padding(.horizontal,4)
        if choosingSkin {
            ScrollView {
                VStack(alignment:.leading,spacing:2) {
                    ForEach(SkinPreset.allCases.filter { preset in
                        preset == .steve || SkinSelection.url(preset,slim:preset == .custom ? selection.slim : preset.slim) != nil
                    }) { preset in
                        Button { saveSkin(preset) } label: {
                            HStack {
                                Text(preset.title).lineLimit(1).foregroundStyle(.white)
                                Spacer(minLength:4)
                                if active == preset {
                                    Image(systemName:"checkmark").font(.caption.bold())
                                        .foregroundStyle(Lagoon.ice).accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal,9)
                            .frame(minHeight:44)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                         .accessibilityAddTraits(active == preset ? .isSelected : [])
                    }
                }
            }
            .frame(maxHeight:skinListHeight)
            .scrollBounceBehavior(.basedOnSize)
            .background(.black.opacity(0.20),in:RoundedRectangle(cornerRadius:12))
            .accessibilityIdentifier("quick-profile-skins-list")
        }
        if let issue {
            Text(issue).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
        }
    }

    private func saveNick() {
        guard validateNick(draft) != nil else {
            issue = "3–24 символа: латинские буквы, цифры и _"
            return
        }
        nick = draft
        issue = nil
        editing = false
        didSaveNick()
    }

    private func saveSkin(_ preset: SkinPreset) {
        do {
            try SkinSelection(preset:preset.rawValue,slim:preset == .custom ? selection.slim : preset.slim).write()
            issue = nil
            choosingSkin = false
            didChangeSkin()
        } catch { issue = error.localizedDescription }
    }
}

private struct PanoramaProfileGlass: ViewModifier {
    let opaque: Bool
    var enabled = true
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius:24,style:.continuous) }
    @ViewBuilder func body(content: Content) -> some View {
        if !enabled {
            content
        } else if opaque {
            content.background(Lagoon.night,in:shape).overlay { shape.strokeBorder(Lagoon.edge).allowsHitTesting(false) }
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular.tint(Lagoon.night.opacity(0.45)),in:shape)
            } else { fallback(content) }
            #else
            fallback(content)
            #endif
        }
    }
    private func fallback(_ content: Content) -> some View {
        content.background { Frost(radius:24) }
    }
}

struct PanoramaProfileIdentity: View {
    @Binding var nick: String
    let validateNick: (String) -> String?
    @Environment(\.accessibilityReduceTransparency) private var opaqueGlass
    private var valid: Bool { validateNick(nick) != nil }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:11) {
                Image(systemName:"person.crop.circle.fill").font(.title2).foregroundStyle(Lagoon.ice)
                    .frame(width:44,height:44)
                    .background(Lagoon.blue.opacity(0.24),in:RoundedRectangle(cornerRadius:13))
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:3) {
                    Text("Имя игрока").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Text("ОФЛАЙН-ПРОФИЛЬ").font(.caption2.weight(.bold)).tracking(1.3).foregroundStyle(Lagoon.ice)
                }
            }
            TextField("Ник игрока",text:$nick).textInputAutocapitalization(.never)
                .autocorrectionDisabled().font(.body.monospaced().weight(.semibold))
                .padding(.horizontal,13).frame(minHeight:48)
                .background(.black.opacity(0.22),in:RoundedRectangle(cornerRadius:12))
                .overlay {
                    RoundedRectangle(cornerRadius:12).strokeBorder(valid ? Lagoon.edge : Color.orange.opacity(0.75))
                        .allowsHitTesting(false)
                }
                .accessibilityLabel("Ник игрока")
            Text(valid ? "Это имя используется при запуске игры. Офлайн-UUID зависит от ника." : "3–24 символа: латинские буквы, цифры и _")
                .font(.footnote).foregroundStyle(valid ? PanelLook.dim : Color.orange)
                .fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(16)
            .modifier(PanoramaProfileGlass(opaque:opaqueGlass))
    }
}


/// The user selects one PNG. SkinSelection also validates its contents.
private struct SkinPNGPicker: UIViewControllerRepresentable {
    let finish: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish:finish) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes:[.png],asCopy:true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {
        context.coordinator.finish = finish
    }

    static func removeImportedCopy(_ url: URL) {
        guard url.isFileURL else { return }
        let roots = [FileManager.default.temporaryDirectory, Resources.docs.appendingPathComponent("Inbox")]
            .map { $0.standardizedFileURL.resolvingSymlinksInPath() }
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        guard roots.contains(where:{ resolved.path.hasPrefix($0.path + "/") }),
              (try? resolved.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else { return }
        try? FileManager.default.removeItem(at:resolved)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var finish: (URL?) -> Void
        private var finished = false
        init(finish: @escaping (URL?) -> Void) { self.finish = finish }
        func documentPicker(_ controller: UIDocumentPickerViewController,didPickDocumentsAt urls: [URL]) {
            complete(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { complete(nil) }
        private func complete(_ file: URL?) {
            guard !finished else { return }
            finished = true
            finish(file)
        }
    }
}
