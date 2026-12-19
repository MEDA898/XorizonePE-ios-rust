import SwiftUI

struct PanoramaHome: View {
    let nick: String
    let currentPage: Launcher.Page?
    let ready: Bool
    let starting: Bool
    let loading: Bool
    let particles: AmbientStyle
    let animate: Bool
    let open: (Launcher.Page) -> Void
    let play: () -> Void

    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo:.largeTitle) private var titleSize: CGFloat = 43
    @State private var skin: CGImage?
    @State private var slim = false

    var body: some View {
        GeometryReader { proxy in
            let layout = LauncherLayout(size:proxy.size, accessible:type.isAccessibilitySize)
            ScrollView {
                VStack(alignment:.leading, spacing:0) {
                    profile
                    Spacer(minLength:16)
                    HStack(alignment:.bottom, spacing:12) {
                        version(layout)
                        Spacer(minLength:0)
                        if layout.player, let skin, type <= .xLarge {
                            PixelSkinPreview(pixels:skin,slim:slim)
                                .frame(width:layout.playWidth, height:min(194, proxy.size.height * 0.46))
                                .shadow(color:.black.opacity(0.45),radius:10,y:6)
                                .accessibilityHidden(true)
                        }
                    }
                    if layout.split {
                        HStack(spacing:0) {
                            dock(layout).frame(width:layout.dockWidth)
                            Spacer(minLength:16)
                            playButton(layout).frame(width:layout.playWidth)
                        }
                    } else {
                        playButton(layout)
                        dock(layout).padding(.top,12)
                    }
                }
                .padding(.horizontal,layout.inset)
                .padding(.vertical,layout.compact ? 8 : 12)
                .frame(maxWidth:.infinity,minHeight:proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .opacity(loading ? 0 : 1)
        .accessibilityHidden(loading)
        .foregroundStyle(.white)
        .background {
            // Keep the same surface under the loading overlay, including custom images.
            ZStack {
                ScenicImage(moving:true)
                AmbientParticles(style:particles,animate:animate,soft:true)
                LinearGradient(stops:[
                    .init(color:.black.opacity(0.18),location:0),
                    .init(color:.clear,location:0.30),
                    .init(color:Lagoon.night.opacity(0.12),location:0.49),
                    .init(color:Lagoon.night.opacity(0.74),location:1)
                ],startPoint:.top,endPoint:.bottom)
                LinearGradient(colors:[.black.opacity(0.55),.clear],
                               startPoint:.bottomLeading,endPoint:UnitPoint(x:0.55,y:0.45))
            }.ignoresSafeArea().allowsHitTesting(false)
        }
        .buttonStyle(FloatPress())
        .task(id:currentPage) {
            guard currentPage == nil else { return }
            let selection = SkinSelection.load()
            guard let preset = SkinPreset(rawValue:selection.preset),
                  let url = SkinSelection.url(preset,slim:selection.slim),
                  let source = UIImage(contentsOfFile:url.path)?.cgImage,
                  source.width == 64, source.height == 64 || source.height == 32 else {
                skin = nil
                return
            }
            slim = selection.slim
            skin = source
        }
    }

    private var profile: some View {
        HStack(spacing:10) {
            Button { open(.profile) } label: {
                HStack(spacing:9) {
                    Group {
                        if let face = skin?.cropping(to:CGRect(x:8,y:8,width:8,height:8)) {
                            Image(uiImage:UIImage(cgImage:face)).resizable().interpolation(.none)
                        } else {
                            Image(systemName:"person.fill").font(.body)
                        }
                    }.frame(width:32,height:32).background(.white.opacity(0.16),in:Circle())
                        .clipShape(Circle()).accessibilityHidden(true)
                    Text(nick.isEmpty ? "Профиль" : nick).font(.subheadline.bold()).lineLimit(1)
                    Image(systemName:"chevron.down").font(.caption.bold())
                }.padding(.leading,6).padding(.trailing,15).frame(minHeight:44)
                    .floatingBar()
            }.accessibilityHint("Открыть профиль")
            Spacer(minLength:0)
            Button { open(.news) } label: {
                Image(systemName:"info.circle").font(.title3.weight(.medium))
                    .frame(width:44,height:44).floatingBar()
            }.accessibilityLabel("Что нового и канал Horizon PE")
        }
    }

    private func version(_ layout: LauncherLayout) -> some View {
        VStack(alignment:.leading,spacing:2) {
            Text("HORIZON PE  /  JAVA EDITION")
                .font(.caption2.bold()).tracking(1.6).foregroundStyle(.white.opacity(0.88))
            Text("26.3 Rust")
                .font(.system(size:min(titleSize,layout.compact ? 40 : 56),weight:.bold,design:.rounded))
                .minimumScaleFactor(0.75).lineLimit(1).accessibilityAddTraits(.isHeader)
            Button { open(.resources) } label: {
                HStack(spacing:8) {
                    Image(systemName:ready ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                        .foregroundStyle(ready ? Color.mint : Lagoon.ice)
                    Text(ready ? "Ресурсы загружены" : "Загрузить или импортировать ресурсы")
                        .font(.subheadline.bold()).multilineTextAlignment(.leading)
                    Image(systemName:"chevron.right").font(.caption.bold())
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("resources")
        }
        .shadow(color:.black.opacity(0.72),radius:4,y:2)
        .padding(.bottom,layout.compact ? 4 : 10)
    }

    private func playButton(_ layout: LauncherLayout) -> some View {
        Button(action:play) {
            Label(starting ? "Запуск…" : "Играть",systemImage:"play.fill")
                .font(.title3.bold()).padding(.horizontal,8)
                .frame(maxWidth:.infinity,minHeight:layout.buttonHeight)
                .background {
                    Capsule().fill(ready ? Lagoon.play : Lagoon.inactive)
                        .overlay(Capsule().strokeBorder(.white.opacity(ready ? 0.52 : 0.22),lineWidth:1.4))
                }
                .opacity(ready ? 1 : 0.76)
                .shadow(color:.black.opacity(0.25),radius:10,y:4)
        }.disabled(!ready || starting).accessibilityIdentifier("play")
    }

    private func dock(_ layout: LauncherLayout) -> some View {
        let row = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:6)) : AnyLayout(HStackLayout(spacing:2))
        return row {
            destination(.catalog)
            destination(.controls)
            destination(.settings)
        }.padding(.horizontal,9).padding(.vertical,4)
        .frame(minHeight:layout.buttonHeight)
        .background {
            if type.isAccessibilitySize { Frost() }
            else { Color.clear.floatingBar() }
        }
    }

    private func destination(_ item: Launcher.Page) -> some View {
        Button { open(item) } label: {
            VStack(spacing:3) {
                Image(systemName:item.detail.icon).font(.headline)
                Text(item.rawValue).font(.caption.weight(.semibold))
                    .minimumScaleFactor(0.8).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
        }
    }
}

struct PanoramaLoading: View {
    let lines: [String]
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    Spacer(minLength:6)
                    HStack(spacing:12) {
                        if !reduced { ProgressView().tint(.white).accessibilityHidden(true) }
                        Text("Запуск игры…").font(.title2.bold())
                    }
                    if !lines.isEmpty {
                        Divider()
                        ForEach(Array(lines.suffix(proxy.size.width > proxy.size.height ? 3 : 5).enumerated()),id:\.offset) { _,line in
                            Text(verbatim:line).font(.caption.monospaced())
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,20).padding(.bottom,18).background(Frost())
                .padding(16).frame(minHeight:proxy.size.height,alignment:.bottomLeading)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background(Lagoon.night.opacity(0.14).ignoresSafeArea())
        .foregroundStyle(.white)
    }
}
