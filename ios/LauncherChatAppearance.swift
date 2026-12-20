import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers

// Both pickers accept one image. Only the local, oriented, resampled JPEG survives import.
private struct ChatPickedImage: Transferable {
    let jpeg: Data
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType:.image) { file in
            Self(jpeg:try WallpaperDecoder.prepare(file.file))
        }
        DataRepresentation(importedContentType:.image) { bytes in
            Self(jpeg:try WallpaperDecoder.prepare(bytes))
        }
    }
}

struct ChatPhotoPicker: View {
    let title: String
    let received: (Data) throws -> Void
    @State private var item: PhotosPickerItem?
    @State private var problem: String?

    var body: some View {
        PhotosPicker(selection:$item,matching:.images,preferredItemEncoding:.compatible) {
            Label(title,systemImage:"photo.on.rectangle").frame(minHeight:44)
        }
        .launcherAction(.panorama)
        .disabled(item != nil)
        .task(id:item) {
            guard let selection=item else { return }
            problem=nil
            defer { if item == selection { item=nil } }
            do {
                guard let photo=try await selection.loadTransferable(type:ChatPickedImage.self) else {
                    throw WallpaperDecoder.Problem.damaged
                }
                try Task.checkCancellation()
                try received(photo.jpeg)
            } catch is CancellationError {} catch {
                if !Task.isCancelled { problem=error.localizedDescription }
            }
        }
        if item != nil { ProgressView("Подготовка фото…") }
        if let problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
    }
}

@MainActor private final class ChatWallpapers: ObservableObject {
    static let shared = ChatWallpapers()
    private let disk=LocalWallpaper(directory:URL.applicationSupportDirectory.appendingPathComponent("ChatScenery"))
    @Published private var custom: UIImage?
    private var requested=false
    var hasCustom: Bool { custom != nil }

    func image(_ scene: Scenery) -> UIImage? {
        if scene == .personal { return custom ?? WallpaperLibrary.shared.image(.defaultScene) }
        return WallpaperLibrary.shared.image(scene)
    }
    func load() async {
        guard !requested else { return }
        requested=true
        let file=disk.file
        let data=await Task.detached(priority:.utility) { try? WallpaperDecoder.prepare(file) }.value
        if let data, custom == nil { custom=UIImage(data:data) }
    }
    func save(_ data: Data) throws {
        guard let image=UIImage(data:data) else { throw WallpaperDecoder.Problem.damaged }
        try disk.commit(data)
        custom=image
    }
}

struct ChatBackdrop: View {
    @AppStorage("chat.scene") private var scene: Scenery = .defaultScene
    @AppStorage("chat.dimming") private var dimming = 0.35
    @AppStorage("chat.particles") private var particles: AmbientStyle = .fireflies
    @ObservedObject private var library = ChatWallpapers.shared
    @Environment(\.launcherEffectsActive) private var animate
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Lagoon.night
                if !opaque, let image=library.image(scene) {
                    Image(uiImage:image).resizable().scaledToFill()
                        .frame(width:geo.size.width,height:geo.size.height).clipped()
                    Color.black.opacity(min(0.92,max(0,dimming)))
                }
                if !opaque && !reduceMotion && particles != .off {
                    AmbientParticles(style:particles,animate:animate,soft:true,vivid:true)
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task { if scene == .personal { await library.load() } }
    }
}

struct ChatBackdropSettings: View {
    @AppStorage("chat.scene") private var scene: Scenery = .defaultScene
    @AppStorage("chat.dimming") private var dimming = 0.35
    @AppStorage("chat.particles") private var particles: AmbientStyle = .fireflies
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @ObservedObject private var library = ChatWallpapers.shared
    @State private var candidate: Data?
    @State private var problem: String?

    var body: some View {
        Text("Фон чата").font(.headline).accessibilityAddTraits(.isHeader)
        if opaque { Text("При уменьшении прозрачности используется однотонный фон.").font(.footnote) }
        LazyVGrid(columns:[GridItem(.adaptive(minimum:124),spacing:10)],spacing:12) {
            ForEach(Scenery.allCases,id:\.self) { choice in
                if choice != .personal || library.hasCustom {
                    Button { scene=choice } label: {
                        VStack(alignment:.leading,spacing:4) {
                            GeometryReader { geo in
                                if let image=library.image(choice) {
                                    Image(uiImage:image).resizable().scaledToFill()
                                        .frame(width:geo.size.width,height:geo.size.height)
                                }
                            }.aspectRatio(2,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:12))
                                .overlay(RoundedRectangle(cornerRadius:12)
                                    .strokeBorder(scene == choice ? Lagoon.ice : Lagoon.edge,lineWidth:scene == choice ? 3 : 1))
                            Text(choice.title).font(.caption.bold())
                        }
                    }
                    .accessibilityAddTraits(scene == choice ? .isSelected : [])
                    .accessibilityIdentifier("chat.wallpaper.\(choice.rawValue)")
                }
            }
        }
        .task { await library.load() }
        ChatPhotoPicker(title:"Выбрать свой фон") { candidate=$0; problem=nil }
        if let candidate, let image=UIImage(data:candidate) {
            Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:150).clipShape(RoundedRectangle(cornerRadius:12))
                .accessibilityLabel("Предпросмотр фона чата")
            Button("Применить фон") {
                do {
                    try library.save(candidate)
                    scene = .personal
                    self.candidate=nil
                } catch { problem=error.localizedDescription }
            }.launcherAction(.panorama,primary:true)
            Button("Отмена",role:.cancel) { self.candidate=nil }.frame(minHeight:44)
        }
        if let problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
        Text("Затемнение · \(Int(dimming*100)) %").font(.subheadline)
        Slider(value:$dimming,in:0...0.9,step:0.05)
            .accessibilityLabel("Затемнение фона чата")
            .accessibilityValue("\(Int(dimming*100)) %")
        Text("Частицы").font(.headline).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns:[GridItem(.adaptive(minimum:110),spacing:8)],spacing:8) {
            ForEach(AmbientStyle.allCases,id:\.self) { effect in
                Button { particles=effect } label: {
                    VStack(alignment:.leading,spacing:4) {
                        ZStack {
                            Lagoon.night
                            if effect == .off {
                                Image(systemName:"sparkles.slash").foregroundStyle(.white.opacity(0.65))
                            } else {
                                AmbientParticles(style:effect,animate:false,soft:false,preview:true,vivid:true)
                            }
                        }
                        .frame(height:48).clipShape(RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(
                            particles == effect ? Lagoon.ice : Lagoon.edge,lineWidth:particles == effect ? 2 : 1))
                        .accessibilityHidden(true)
                        Text(effect.title).font(.caption.bold())
                    }.foregroundStyle(particles == effect ? Lagoon.ice : .white)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(particles == effect ? .isSelected : [])
            }
        }
    }
}

enum ChatPhotoAvatar {
    private static let side = 32

    static func prepare(_ jpeg:Data) throws -> String {
        guard let source=UIImage(data:jpeg)?.cgImage,
              let space=CGColorSpace(name:CGColorSpace.sRGB) else { throw WallpaperDecoder.Problem.damaged }
        let length=min(source.width,source.height)
        let crop=CGRect(x:(source.width-length)/2,y:(source.height-length)/2,width:length,height:length)
        guard let square=source.cropping(to:crop) else { throw WallpaperDecoder.Problem.damaged }
        var pixels=[UInt8](repeating:0,count:side*side*4)
        let success=pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context=CGContext(data:raw.baseAddress,width:side,height:side,bitsPerComponent:8,
                bytesPerRow:side*4,space:space,bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue |
                    CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(square,in:CGRect(x:0,y:0,width:side,height:side))
            return true
        }
        guard success else { throw WallpaperDecoder.Problem.damaged }
        // Our wallpaper decoder has already flattened the source to an opaque JPEG.
        return Data(pixels).base64EncodedString()
    }

    static func image(_ base64:String) -> CGImage? {
        guard base64.utf8.count == 5464, let data=Data(base64Encoded:base64),
              data.count == side*side*4,
              stride(from:3,to:data.count,by:4).contains(where:{ data[$0] > 0 }),
              let provider=CGDataProvider(data:data as CFData),
              let space=CGColorSpace(name:CGColorSpace.sRGB) else { return nil }
        return CGImage(width:side,height:side,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:side*4,
            space:space,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue),
            provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
    }
}

struct ChatAvatarSettings: View {
    @ObservedObject var model: LauncherChatModel
    let profile: LauncherChatProfile
    @State private var preview: String?

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Аватар").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Аватар видят все, включая гостей. В чат отправляется только маленькое изображение.")
                .font(.footnote)
            HStack {
                LauncherChatPlayerAvatar(appearance:.init(nickname:profile.nickname,
                    skinFace:profile.skin_face,custom:profile.custom_avatar),side:56)
                Text(profile.custom_avatar != nil ? "Своя картинка" : (profile.skin_face != nil ? "Лицо скина" : "Значок профиля"))
            }
            if profile.avatar_mode != nil {
                if profile.custom_avatar == nil {
                    Toggle("Показывать лицо текущего скина",isOn:Binding(
                        get:{ profile.avatar_mode == "skin" || profile.skin_face != nil },
                        set:{ enabled in if enabled { useSkin() } else { remove() } }))
                } else {
                    Button("Вернуть лицо скина",action:useSkin).launcherAction(.panorama)
                    Button("Удалить аватар",role:.destructive,action:remove).frame(minHeight:44)
                }
                ChatPhotoPicker(title:"Выбрать картинку") { preview=try ChatPhotoAvatar.prepare($0) }
                if let preview {
                    Text("Предпросмотр · 32 × 32").font(.caption.bold())
                    LauncherChatPlayerAvatar(appearance:.init(nickname:profile.nickname,custom:preview),side:96)
                    Button("Опубликовать аватар") {
                        Task {
                            if await model.setAvatar("custom",pixels:preview) { self.preview=nil }
                        }
                    }.launcherAction(.panorama,primary:true)
                    Button("Отмена",role:.cancel) { self.preview=nil }.frame(minHeight:44)
                }
            } else {
                Text("Для новых аватаров требуется обновление сервера.").font(.footnote)
                if profile.skin_face != nil {
                    Button("Скрыть лицо скина") { Task { await model.clearLegacySkin() } }.frame(minHeight:44)
                }
            }
        }.disabled(model.working)
    }

    private func useSkin() {
        guard let pixels=LauncherChatSkinFace.selectedBase64() else {
            model.problem="Не удалось прочитать текущий скин."
            return
        }
        Task { if await model.setAvatar("skin",pixels:pixels) { preview=nil } }
    }

    private func remove() {
        Task { if await model.setAvatar("off",pixels:nil) { preview=nil } }
    }
}


/// Preferences describe rendering on this device only. A future remote appearance policy
/// belongs at the message-to-style boundary, not in the RPC payload or these preferences.
enum ChatBubbleShape: String, CaseIterable {
    case round, soft, square
    var radius: CGFloat { switch self { case .round: 18; case .soft: 11; case .square: 4 } }
    var title: String { switch self { case .round: "Круглее"; case .soft: "Мягче"; case .square: "Прямее" } }
}

enum ChatBubbleTint: String, CaseIterable {
    case blue, plum, moss
    var title: String { switch self { case .blue: "Синий"; case .plum: "Сливовый"; case .moss: "Хвойный" } }
    var fill: Color {
        switch self {
        case .blue: Color(red:0.09,green:0.22,blue:0.48)
        case .plum: Color(red:0.29,green:0.13,blue:0.34)
        case .moss: Color(red:0.09,green:0.26,blue:0.20)
        }
    }
}

struct ChatBubbleSurface: View {
    let shape: ChatBubbleShape
    let tint: ChatBubbleTint
    var mine = true
    var shimmer = false
    var shimmerRGB = 0x85CDF4
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.launcherEffectsActive) private var active

    static func color(_ rgb: Int) -> Color {
        Color(red:Double((rgb >> 16) & 255)/255,
              green:Double((rgb >> 8) & 255)/255,blue:Double(rgb & 255)/255)
    }

    var body: some View {
        let contour = RoundedRectangle(cornerRadius:shape.radius,style:.continuous)
        ZStack {
            // Opaque dark base and capped highlight keep text legible over bright wallpapers.
            contour.fill(mine ? tint.fill : Lagoon.night)
            if shimmer && !reduced && active {
                TimelineView(.animation(minimumInterval:1.0/18.0)) { frame in
                    let phase = frame.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy:5)/5
                    let x = CGFloat(phase * 2 - 0.5)
                    contour.fill(LinearGradient(colors:[.clear,Self.color(shimmerRGB).opacity(0.20),.clear],
                        startPoint:UnitPoint(x:x-0.42,y:0.15),endPoint:UnitPoint(x:x+0.42,y:0.85)))
                }
            }
            contour.strokeBorder(Lagoon.edge)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ChatBubbleSettings: View {
    @Binding var shape: ChatBubbleShape
    @Binding var tint: ChatBubbleTint
    @Binding var shimmer: Bool
    @Binding var shimmerRGB: Int
    let mayShimmer: Bool

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Оформление видно только на этом устройстве.").font(.footnote)
            Text("Пример сообщения").font(.subheadline)
                .padding(9).frame(maxWidth:.infinity,alignment:.leading)
                .background {
                    ChatBubbleSurface(shape:shape,tint:tint,shimmer:mayShimmer && shimmer,shimmerRGB:shimmerRGB)
                }
            Picker("Форма",selection:$shape) {
                ForEach(ChatBubbleShape.allCases,id:\.self) { Text($0.title).tag($0) }
            }
            Picker("Цвет своих сообщений",selection:$tint) {
                ForEach(ChatBubbleTint.allCases,id:\.self) { Text($0.title).tag($0) }
            }
            if mayShimmer {
                Toggle("Перелив моих сообщений",isOn:$shimmer)
                ColorPicker("Цвет перелива",selection:Binding(
                    get:{ ChatBubbleSurface.color(shimmerRGB) },
                    set:{ value in
                        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                        guard UIColor(value).getRed(&r,green:&g,blue:&b,alpha:&a) else { return }
                        func byte(_ x: CGFloat) -> Int { Int((min(1,max(0,x))*255).rounded()) }
                        shimmerRGB = (byte(r) << 16) | (byte(g) << 8) | byte(b)
                    }),supportsOpacity:false)
                    .disabled(!shimmer)
            }
        }
    }
}
