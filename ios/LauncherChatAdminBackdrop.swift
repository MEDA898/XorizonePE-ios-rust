import SwiftUI

private enum AdminScene: String, CaseIterable {
    case polar, evening, deep, personal
    var title: String {
        switch self {
        case .polar: "Полярное сияние"
        case .evening: "Закат"
        case .deep: "Глубина"
        case .personal: "Моё фото"
        }
    }
    var colors: [Color] {
        switch self {
        case .polar,.personal: [Color(red:0.03,green:0.11,blue:0.29),.teal,.indigo,Lagoon.night]
        case .evening: [.indigo,Color(red:0.9,green:0.36,blue:0.34),.purple,Lagoon.night]
        case .deep: [Lagoon.night,Color(red:0.07,green:0.27,blue:0.45),Lagoon.night]
        }
    }
}

@MainActor private final class AdminWallpapers: ObservableObject {
    static let shared = AdminWallpapers()
    private let disk=LocalWallpaper(directory:URL.applicationSupportDirectory.appendingPathComponent("AdminScenery"))
    @Published private(set) var scene = AdminScene(rawValue: UserDefaults.standard.string(forKey:"admin.scene") ?? "") ?? .polar
    @Published private(set) var image: UIImage?

    func select(_ value: AdminScene) {
        guard value != scene else { return }
        scene = value
        UserDefaults.standard.set(value.rawValue,forKey:"admin.scene")
    }
    private var loaded=false

    func load() async {
        guard !loaded else { return }
        loaded=true
        let file=disk.file
        let bytes=await Task.detached(priority:.utility) { try? WallpaperDecoder.prepare(file) }.value
        if let bytes, image == nil { image=UIImage(data:bytes) }
    }
    func save(_ bytes:Data) throws {
        guard let value=UIImage(data:bytes) else { throw WallpaperDecoder.Problem.damaged }
        try disk.commit(bytes)
        image=value
    }
}

private struct AdminSurface: View {
    let scene: AdminScene
    let photo: UIImage?
    var body: some View {
        GeometryReader { geo in
            if scene == .personal, let photo {
                Image(uiImage:photo).resizable().scaledToFill()
                    .frame(width:geo.size.width,height:geo.size.height).clipped()
            } else {
                LinearGradient(colors:scene.colors,startPoint:.topLeading,endPoint:.bottomTrailing)
                    .overlay {
                        RadialGradient(colors:[.white.opacity(0.35),.clear],center:.topTrailing,
                                       startRadius:0,endRadius:max(1,geo.size.width*0.75))
                    }
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct ChatAdminBackdrop: View {
    @AppStorage("admin.dimming") private var dimming = 0.42
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @ObservedObject private var library = AdminWallpapers.shared
    var body: some View {
        ZStack {
            Lagoon.night
            if !opaque {
                AdminSurface(scene:library.scene,photo:library.image)
                Color.black.opacity(min(0.9,max(0.22,dimming)))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
            .task(id:library.scene) { if library.scene == .personal { await library.load() } }
    }
}

struct ChatAdminBackgroundSettings: View {
    @AppStorage("admin.dimming") private var dimming = 0.42
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @ObservedObject private var library = AdminWallpapers.shared
    @State private var candidate: Data?
    @State private var problem: String?

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Обои админ-панели").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Фон и фото сохраняются только для этого окна на этом устройстве.").font(.footnote)
            if opaque { Text("При уменьшении прозрачности используется однотонный фон.").font(.footnote) }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:118),spacing:10)],spacing:12) {
                ForEach(AdminScene.allCases,id:\.self) { choice in
                    if choice != .personal || library.image != nil {
                        Button { library.select(choice) } label: {
                            VStack(spacing:4) {
                                AdminSurface(scene:choice,photo:library.image)
                                    .aspectRatio(1.9,contentMode:.fit)
                                    .clipShape(RoundedRectangle(cornerRadius:13))
                                    .overlay(RoundedRectangle(cornerRadius:13)
                                        .strokeBorder(library.scene == choice ? Lagoon.ice : Lagoon.edge,
                                                      lineWidth:library.scene == choice ? 3 : 1))
                                Text(choice.title).font(.caption.bold())
                            }
                            .frame(maxWidth:.infinity)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityIdentifier("launcher-chat-admin-wallpaper-\(choice.rawValue)")
                            .accessibilityAddTraits(library.scene == choice ? .isSelected : [])
                    }
                }
            }.task { await library.load() }
            ChatPhotoPicker(title:"Выбрать свои обои") { candidate=$0; problem=nil }
            if let candidate, let image=UIImage(data:candidate) {
                Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:150)
                    .clipShape(RoundedRectangle(cornerRadius:12)).accessibilityLabel("Предпросмотр обоев")
                Button("Применить обои") {
                    do {
                        try library.save(candidate)
                        library.select(.personal)
                        self.candidate=nil
                    } catch { problem=error.localizedDescription }
                }.launcherAction(.panorama,primary:true)
                Button("Отмена",role:.cancel) { self.candidate=nil }.frame(minHeight:44)
            }
            if let problem { Text(problem).font(.footnote) }
            Text("Затемнение · \(Int(dimming*100)) %").font(.subheadline)
            Slider(value:$dimming,in:0.22...0.9,step:0.02)
                .accessibilityLabel("Затемнение обоев админ-панели")
                .accessibilityValue("\(Int(dimming*100)) %")
        }
        .padding(12).background(Lagoon.night.opacity(0.83),in:RoundedRectangle(cornerRadius:18))
    }
}
