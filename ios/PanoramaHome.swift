import SwiftUI

struct PanoramaHome: View {
    let nick: String
    let currentPage: Launcher.Page?
    let ready: Bool
    let starting: Bool
    let particles: AmbientStyle
    let animate: Bool
    let open: (Launcher.Page) -> Void
    let play: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @State private var face: UIImage?
    @ScaledMetric(relativeTo:.largeTitle) private var titleSize: CGFloat = 48

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment:.leading, spacing:0) {
                    profile
                    Spacer(minLength:36)
                    version
                    dock.padding(.top,16)
                }
                .padding(.horizontal,18).padding(.vertical,12)
                .frame(maxWidth:580, minHeight:proxy.size.height)
                .frame(maxWidth:.infinity)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(.white)
        .background {
            ZStack {
                ScenicImage(moving:true)
                AmbientParticles(style:particles, animate:animate, soft:true)
                LinearGradient(stops:[
                    .init(color:.black.opacity(0.24),location:0),
                    .init(color:.clear,location:0.25),
                    .init(color:.clear,location:0.45),
                    .init(color:Lagoon.night.opacity(0.78),location:0.75),
                    .init(color:Lagoon.night.opacity(0.96),location:1)
                ],startPoint:.top,endPoint:.bottom)
            }.ignoresSafeArea().allowsHitTesting(false)
        }
        .buttonStyle(FloatPress())
        .task(id:currentPage) {
            guard currentPage == nil else { return }
            let skin = SkinSelection.load()
            let preset = SkinPreset(rawValue:skin.preset) ?? .steve
            guard let url = SkinSelection.url(preset,slim:skin.slim),
                  let source = UIImage(contentsOfFile:url.path)?.cgImage,
                  source.width == 64, source.height == 64 || source.height == 32,
                  let crop = source.cropping(to:CGRect(x:8,y:8,width:8,height:8)) else {
                face = nil
                return
            }
            face = UIImage(cgImage:crop)
        }
    }

    private var profile: some View {
        HStack(spacing:10) {
            Button { open(.profile) } label: {
                HStack(spacing:9) {
                    Group {
                        if let face { Image(uiImage:face).resizable().interpolation(.none) }
                        else { Image(systemName:"person.fill").font(.body) }
                    }.frame(width:34,height:34).background(.white.opacity(0.16),in:Circle())
                        .clipShape(Circle()).accessibilityHidden(true)
                    Text(nick.isEmpty ? "Профиль" : nick).font(.headline).lineLimit(1)
                    Image(systemName:"chevron.down").font(.caption.bold())
                }.padding(.leading,6).padding(.trailing,15).frame(minHeight:48)
                    .floatingBar()
            }.accessibilityHint("Открыть профиль")
            Spacer(minLength:0)
            Button { open(.news) } label: {
                Image(systemName:"info.circle").font(.title3.weight(.medium))
                    .frame(width:48,height:48).floatingBar()
            }.accessibilityLabel("Что нового и канал Horizon PE")
        }
    }

    private var version: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("HORIZON PE   /   RUST")
                .font(.caption.monospaced().bold()).tracking(1.8).foregroundStyle(Lagoon.ice)
            Text("Java 26.3")
                .font(.system(size:min(titleSize,68),weight:.bold,design:.rounded))
                .minimumScaleFactor(0.68).lineLimit(1).accessibilityAddTraits(.isHeader)
            Button { open(.resources) } label: {
                HStack(spacing:9) {
                    Image(systemName:ready ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                        .foregroundStyle(ready ? Color.mint : Lagoon.ice)
                    Text(ready ? "Ресурсы игры" : "Загрузить или импортировать ресурсы")
                        .font(.subheadline.bold()).multilineTextAlignment(.leading)
                    Image(systemName:"chevron.right").font(.caption.bold())
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("resources")
            Button(action:play) {
                Label(starting ? "Запуск…" : "Играть",systemImage:"play.fill")
                    .font(.title3.bold()).frame(maxWidth:.infinity,minHeight:60)
                    .background(ready ? Lagoon.blue.gradient : Color.gray.opacity(0.4).gradient,in:Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.32)))
                    .opacity(ready ? 1 : 0.68)
            }.disabled(!ready || starting).accessibilityIdentifier("play")
        }
        .shadow(color:.black.opacity(0.44),radius:6,y:2)
    }

    private var dock: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:6)) : AnyLayout(HStackLayout(spacing:2))
        return layout {
            destination(.catalog)
            destination(.controls)
            destination(.settings)
        }.padding(6).background {
            if type.isAccessibilitySize { Frost() }
            else { Color.clear.floatingBar() }
        }
    }

    private func destination(_ item: Launcher.Page) -> some View {
        Button { open(item) } label: {
            VStack(spacing:5) {
                Image(systemName:item.detail.icon).font(.title3.weight(.medium))
                Text(item.rawValue).font(.caption.weight(.semibold))
                    .minimumScaleFactor(0.8).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity,minHeight:56).contentShape(Rectangle())
        }
    }
}
