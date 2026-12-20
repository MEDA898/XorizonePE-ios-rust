import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers

@MainActor final class WallpaperLibrary: ObservableObject {
    static let shared = WallpaperLibrary()
    private let disk = LocalWallpaper(directory: URL.applicationSupportDirectory.appendingPathComponent("Scenery"))
    @Published private(set) var personal: UIImage?
    private var requested = false

    func load() async {
        guard !requested else { return }
        requested = true
        let url = disk.file
        let jpeg = await Task.detached(priority:.utility) {
            try? WallpaperDecoder.prepare(url)
        }.value
        if personal == nil, let jpeg { personal = UIImage(data:jpeg) }
    }

    func image(_ item: Scenery) -> UIImage? {
        switch item {
        case .orchard: Artwork.image("Orchard") ?? image(.blossom)
        case .twilight: Artwork.image("Twilight") ?? image(.valley)
        case .blossom: Artwork.image("Blossom") ?? Artwork.image("Valley")
        case .valley: Artwork.image("Valley")
        case .personal: personal ?? image(.defaultScene)
        }
    }

    func confirm(_ data: Data) throws {
        guard let image = UIImage(data:data) else { throw WallpaperDecoder.Problem.damaged }
        try disk.commit(data)
        personal = image
    }
}

struct ScenicImage: View {
    var moving = false
    @AppStorage(Scenery.key) private var scenery: Scenery = .defaultScene
    @ObservedObject private var library = WallpaperLibrary.shared
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { geo in
            if let image = library.image(scenery) {
                if moving {
                    MovingPanorama(artwork:image, strength:0.6)
                } else {
                    Image(uiImage:image).resizable().scaledToFill()
                        .frame(width:geo.size.width,height:geo.size.height).clipped()
                }
            }
        }
        .background(Lagoon.night)
        .task { if scenery == .personal { await library.load() } }
        .animation(reduced ? nil : .easeOut(duration:0.2),value:scenery)
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

private struct SelectedGalleryWallpaper: Transferable {
    let jpeg: Data

    static var transferRepresentation: some TransferRepresentation {
        // Decode while the provider's temporary file still exists. Keep only the small preview JPEG.
        FileRepresentation(importedContentType:.image) { received in
            Self(jpeg:try WallpaperDecoder.prepare(received.file))
        }
        DataRepresentation(importedContentType:.image) { data in
            Self(jpeg:try WallpaperDecoder.prepare(data))
        }
    }
}

struct WallpaperImportHost<Content: View>: View {
    private struct Candidate: Identifiable {
        let id = UUID()
        let bytes: Data
        let preview: UIImage
    }
    @ViewBuilder var content: (Bool, String?, Binding<Bool>) -> Content
    @AppStorage(Scenery.key) private var scenery: Scenery = .defaultScene
    @Environment(\.dynamicTypeSize) private var type
    @ObservedObject private var library = WallpaperLibrary.shared
    @State private var importing = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var decoding = false
    @State private var candidate: Candidate?
    @State private var issue: String?

    var body: some View {
        content(decoding, issue, $importing)
        .photosPicker(isPresented:$importing,selection:$selectedPhoto,matching:.images,
                      preferredItemEncoding:.compatible)
        .task(id:selectedPhoto) {
            guard let item = selectedPhoto else { return }
            issue = nil
            decoding = true
            defer {
                if selectedPhoto == item {
                    decoding = false
                    selectedPhoto = nil
                }
            }
            do {
                guard let photo = try await item.loadTransferable(type:SelectedGalleryWallpaper.self),
                      let image = UIImage(data:photo.jpeg) else { throw WallpaperDecoder.Problem.damaged }
                try Task.checkCancellation()
                guard selectedPhoto == item else { return }
                candidate = Candidate(bytes:photo.jpeg,preview:image)
            } catch is CancellationError {
                return
            } catch {
                if selectedPhoto == item && !Task.isCancelled { issue = error.localizedDescription }
            }
        }
        .sheet(item:$candidate) { item in
            GeometryReader { geo in
                let row = geo.size.width > 520 && !type.isAccessibilitySize
                    ? AnyLayout(HStackLayout(spacing:16)) : AnyLayout(VStackLayout(spacing:8))
                ScrollView {
                    row {
                        Text("Новый фон").font(.headline)
                        Button("Отмена",role:.cancel) { candidate = nil }.frame(minHeight:44)
                        Button {
                            do {
                                try library.confirm(item.bytes)
                                scenery = .personal
                            } catch { issue = error.localizedDescription }
                            candidate = nil
                        } label: {
                            Text("Применить").frame(minHeight:34)
                        }.launcherAction(.panorama,primary:true)
                    }
                    .padding(.horizontal,18).padding(.vertical,8).background(Frost())
                    .padding(12).frame(maxWidth:.infinity,minHeight:geo.size.height,alignment:.bottom)
                }.scrollBounceBehavior(.basedOnSize)
            }
            .presentationCompactAdaptation(.fullScreenCover)
            .background {
                GeometryReader { geo in
                    Image(uiImage:item.preview).resizable().scaledToFill()
                        .frame(width:geo.size.width,height:geo.size.height).clipped()
                }.ignoresSafeArea()
            }
            .preferredColorScheme(.dark)
            .modifier(LauncherAssistantLayer())
        }
    }
}

struct WallpaperPicker: View {
    let decoding: Bool
    let issue: String?
    let choosePhoto: () -> Void
    @AppStorage(Scenery.key) private var scenery: Scenery = .defaultScene
    @Environment(\.dynamicTypeSize) private var type
    @ObservedObject private var library = WallpaperLibrary.shared

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Фон главной и запуска").font(.headline)
            LazyVGrid(columns:[GridItem(.adaptive(minimum:type.isAccessibilitySize ? 180 : 150),spacing:10)],spacing:10) {
                ForEach(Scenery.allCases,id:\.self) { scene in
                    if scene != .personal || library.personal != nil {
                        preview(scene)
                    }
                }
            }
            Button(action: choosePhoto) {
                Label("Выбрать из галереи",systemImage:"photo.on.rectangle.angled")
                    .frame(maxWidth:.infinity,minHeight:44)
                    .contentShape(Rectangle())
            }.buttonStyle(FloatPress()).background(Frost(radius:16))
                .disabled(decoding)
            if decoding { ProgressView("Подготовка фото…") }
            if scenery != .defaultScene {
                Button("Вернуть встроенный фон") { scenery = .defaultScene }
                    .frame(minHeight:44)
            }
            if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
        }
        .task { await library.load() }
    }

    private func preview(_ scene: Scenery) -> some View {
        let chosen = scene == scenery
        return Button { scenery = scene } label: {
            VStack(alignment:.leading,spacing:6) {
                GeometryReader { geo in
                    if let image = library.image(scene) {
                        Image(uiImage:image).resizable().scaledToFill()
                            .frame(width:geo.size.width,height:geo.size.height)
                    }
                }.aspectRatio(2.16,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:14))
                    .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(chosen ? Lagoon.ice : Lagoon.edge,lineWidth:chosen ? 3 : 1))
                    .overlay(alignment:.topTrailing) {
                        if chosen {
                            Image(systemName:"checkmark.circle.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(.white,Lagoon.blue).font(.title2).padding(7)
                        }
                    }
                .allowsHitTesting(false)
                Text(scene.title).font(.caption.bold()).foregroundStyle(.white)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(FloatPress())
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("wallpaper.tile.\(scene.rawValue)")
    }
}
