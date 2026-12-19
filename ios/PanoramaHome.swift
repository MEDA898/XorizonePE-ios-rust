import SwiftUI

private enum PanoramaChatMark: Hashable { case header, actions }
private struct PanoramaChatBounds: PreferenceKey {
    static var defaultValue: [PanoramaChatMark:Anchor<CGRect>] { [:] }
    static func reduce(value:inout [PanoramaChatMark:Anchor<CGRect>],
                       nextValue:()->[PanoramaChatMark:Anchor<CGRect>]) {
        value.merge(nextValue(),uniquingKeysWith:{ _, latest in latest })
    }
}

private struct ProfilePillWidth: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value:inout CGFloat,nextValue:()->CGFloat) { value=max(value,nextValue()) }
}

private struct ProfileGlassReveal: AnimatableModifier {
    var progress: CGFloat
    let collapsedWidth: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress=newValue }
    }
    func body(content:Content) -> some View {
        content.clipShape(RevealMask(progress:progress,collapsedWidth:collapsedWidth))
    }

    private struct RevealMask: Shape {
        let progress: CGFloat
        let collapsedWidth: CGFloat
        func path(in rect:CGRect) -> Path {
            let t=min(1,max(0,progress))
            let startW=min(rect.width,max(44,collapsedWidth))
            let startH=min(rect.height,44)
            let size=CGSize(width:startW+(rect.width-startW)*t,
                            height:startH+(rect.height-startH)*t)
            return RoundedRectangle(cornerRadius:22+2*t,style:.continuous)
                .path(in:CGRect(origin:rect.origin,size:size))
        }
    }
}

struct PanoramaHome: View {
    @Binding var nick: String
    @ObservedObject var chatModel: LauncherChatModel
    let validateNick: (String) -> String?
    let currentPage: Launcher.Page?
    let ready: Bool
    let starting: Bool
    let loading: Bool
    let particles: AmbientStyle
    let animate: Bool
    let chatForeground: Bool
    let open: (Launcher.Page) -> Void
    let play: () -> Void

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceTransparency) private var opaqueGlass
    @ScaledMetric(relativeTo:.largeTitle) private var titleSize: CGFloat = 43
    @State private var skin: CGImage?
    @State private var slim = false
    @State private var skinYaw: Double = 0
    @GestureState private var skinYawPreview: Double = 0
    @State private var profileExpanded = false
    @State private var profilePillWidth: CGFloat = 144
    @State private var chatExpanded = false
    @State private var selection = SkinSelection.load()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let layout = LauncherLayout(size:proxy.size, accessible:type.isAccessibilitySize)
            ScrollView {
                VStack(alignment:.leading, spacing:0) {
                    header(wide:proxy.size.width > proxy.size.height)
                        .anchorPreference(key:PanoramaChatBounds.self,value:.bounds) { [.header:$0] }
                    Spacer(minLength:16)
                    HStack(alignment:.bottom, spacing:12) {
                        version(layout)
                        Spacer(minLength:0)
                        if layout.player, let skin, type <= .xLarge {
                            rotatableSkin(skin,width:layout.playWidth,
                                          height:min(194,proxy.size.height * 0.46))
                                .opacity(chatExpanded ? 0 : 1)
                                .allowsHitTesting(!chatExpanded)
                                .accessibilityHidden(chatExpanded)
                        }
                    }
                    homeActions(layout)
                        .anchorPreference(key:PanoramaChatBounds.self,value:.bounds) { [.actions:$0] }
                }
                .padding(.horizontal,layout.inset)
                .padding(.vertical,layout.compact ? 8 : 12)
                .frame(maxWidth:.infinity,minHeight:proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .overlayPreferenceValue(PanoramaChatBounds.self) { bounds in
                GeometryReader { geo in
                    if chatExpanded && !profileExpanded && !loading && currentPage == nil,
                       let header = bounds[.header], let actions = bounds[.actions] {
                        let top = max(6,geo[header].maxY+7)
                        let bottom = min(geo.size.height-6,geo[actions].minY-7)
                        let width = max(1,min(450,geo.size.width-layout.inset*2))
                        let height = max(0,min(250,bottom-top))
                        LauncherChatPanel(look:.panorama,close:toggleChat,model:chatModel)
                            .frame(width:width,height:height)
                            .position(x:geo.size.width/2,y:top+height/2)
                            .transition(reduceMotion ? .identity : .opacity.combined(with:.scale(scale:0.97,anchor:.top)))
                            .accessibilityHidden(height < 44)
                            .allowsHitTesting(height >= 44)
                    }
                }
            }
            .overlay(alignment:.topLeading) {
                if profileExpanded && !loading {
                    profileOverlay(width:min(350,max(0,proxy.size.width-layout.inset*2)),
                                   leading:layout.inset,top:layout.compact ? 8 : 12,
                                   availableHeight:proxy.size.height)
                }
            }
        }
        .opacity(loading ? 0 : 1)
        .accessibilityHidden(loading)
        .foregroundStyle(.white)
        .background {
            // Keep the same surface under the loading overlay, including custom images.
            ZStack {
                ScenicImage(moving:true)
                LinearGradient(stops:[
                    .init(color:.black.opacity(0.18),location:0),
                    .init(color:.clear,location:0.30),
                    .init(color:Lagoon.night.opacity(0.12),location:0.49),
                    .init(color:Lagoon.night.opacity(0.74),location:1)
                ],startPoint:.top,endPoint:.bottom)
                LinearGradient(colors:[.black.opacity(0.55),.clear],
                               startPoint:.bottomLeading,endPoint:UnitPoint(x:0.55,y:0.45))
                AmbientParticles(style:particles,animate:animate,soft:true,vivid:true)
            }.ignoresSafeArea().allowsHitTesting(false)
        }
        .buttonStyle(FloatPress())
        .task(id:chatFeedKey) {
            if chatFeedKey != nil { await chatModel.readWhileOpen() }
        }
        .onChange(of:loading) { _, value in if value { chatExpanded = false } }
        .task(id:currentPage) {
            guard currentPage == nil else { profileExpanded = false; chatExpanded = false; return }
            refreshSkin()
        }
    }

    private var chatFeedKey: Bool? {
        guard chatExpanded, chatForeground, !profileExpanded, !loading,
              currentPage == nil, chatModel.configured else { return nil }
        return chatModel.signedIn
    }

    private func header(wide: Bool) -> some View {
        HStack(spacing:10) {
            profileButton(expanded:false)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key:ProfilePillWidth.self,value:geo.size.width)
                    }
                }
                .onPreferenceChange(ProfilePillWidth.self) { width in
                    if width > 0 { profilePillWidth=width }
                }
                .opacity(profileExpanded ? 0 : 1)
                .animation(nil,value:profileExpanded)
                .accessibilityHidden(profileExpanded)
                .allowsHitTesting(!profileExpanded)
            Spacer(minLength:0)
            if wide {
                Link(destination:URL(string:"https://t.me/HorizonePE")!) {
                    Image(systemName:"paperplane.fill").font(.title3.weight(.medium))
                        .frame(width:44,height:44).floatingBar()
                }.accessibilityLabel("Telegram-канал Horizon PE")
            }
            Button { open(.news) } label: {
                Image(systemName:"info.circle").font(.title3.weight(.medium))
                    .frame(width:44,height:44).floatingBar()
            }.accessibilityLabel("Что нового")
        }
    }

    private func profileOverlay(width: CGFloat, leading: CGFloat, top: CGFloat, availableHeight: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            Button { expandProfile(false) } label: {
                Color.black.opacity(0.15)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .ignoresSafeArea()
            .accessibilityHidden(true)
            .transition(.opacity)

            PanoramaQuickProfile(nick:$nick,validateNick:validateNick,selection:selection,
                skinListHeight:min(138,max(44,availableHeight-top-151)),
                toggle:{ profileButton(expanded:true) },
                didChangeSkin:{ refreshSkin() },more:{
                    expandProfile(false)
                    open(.profile)
                })
            .frame(width:width,alignment:.leading)
            .transition(reduceMotion ? .opacity : .modifier(
                active:ProfileGlassReveal(progress:0,collapsedWidth:profilePillWidth),
                identity:ProfileGlassReveal(progress:1,collapsedWidth:profilePillWidth)
            ))
            .padding(.leading,leading)
            .padding(.top,top)
            .accessibilityAction(.escape) { expandProfile(false) }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }

    private func profileButton(expanded: Bool) -> some View {
        Button { expandProfile(!expanded) } label: {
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
                if chatModel.signedIn, let prefix=chatModel.profile?.prefix, !prefix.isEmpty {
                    Text(verbatim:prefix)
                        .font(.caption2.weight(.bold)).lineLimit(1)
                        .foregroundStyle(Color(red:0.72,green:0.94,blue:1))
                        .padding(.horizontal,6).padding(.vertical,2)
                        .background(Color(red:0.12,green:0.34,blue:0.50).opacity(0.82),in:Capsule())
                        .accessibilityLabel("Префикс чата: \(prefix)")
                        .layoutPriority(1)
                }
                Image(systemName:"chevron.down").font(.caption.bold())
                    .rotationEffect(.degrees(expanded ? 180 : 0))
                    .accessibilityHidden(true)
            }.padding(.leading,6).padding(.trailing,15).frame(minHeight:44)
                .contentShape(Capsule())
                .background { if !expanded { Color.clear.floatingBar() } }
        }.accessibilityHint(expanded ? "Свернуть быстрый профиль" : "Раскрыть быстрый профиль")
    }

    private func expandProfile(_ expanded: Bool) {
        let motion: Animation = reduceMotion ? .easeOut(duration:0.12)
            : expanded ? .spring(response:0.34,dampingFraction:0.79) : .easeOut(duration:0.17)
        withAnimation(motion) {
            if expanded { chatExpanded = false }
            profileExpanded = expanded
        }
    }

    private func refreshSkin() {
        selection = SkinSelection.load()
        let preset = SkinPreset(rawValue:selection.preset) ?? .steve
        slim = selection.slim
        skin = SkinSelection.pixels(preset,slim:slim)
    }

    private func rotatableSkin(_ image: CGImage, width: CGFloat, height: CGFloat) -> some View {
        PixelSkinPreview(pixels:image,slim:slim,yaw:skinYaw+skinYawPreview)
            .frame(width:width,height:height)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance:6)
                    .updating($skinYawPreview) { drag, preview, _ in
                        preview = Self.horizontalSkinYaw(drag.translation,width:width)
                    }
                    .onEnded { drag in
                        rotateSkin(by:Self.horizontalSkinYaw(drag.translation,width:width))
                    }
            )
            .shadow(color:.black.opacity(0.45),radius:10,y:6)
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Предпросмотр скина")
            .accessibilityHint("Проведи влево или вправо, чтобы повернуть")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: rotateSkin(by:30)
                case .decrement: rotateSkin(by:-30)
                @unknown default: break
                }
            }
    }

    private static func horizontalSkinYaw(_ translation: CGSize, width: CGFloat) -> Double {
        guard width > 0, abs(translation.width) >= 6,
              abs(translation.width) >= abs(translation.height)*1.25 else { return 0 }
        return Double(translation.width/width)*220
    }

    private func rotateSkin(by degrees: Double) {
        guard degrees.isFinite else { return }
        skinYaw = (skinYaw+degrees).truncatingRemainder(dividingBy:360)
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
                }
                .padding(.horizontal,12)
                .frame(minHeight:44)
                .contentShape(Capsule())
                .background { Color.clear.floatingBar() }
            }
            .padding(.top,5)
            .accessibilityIdentifier("resources")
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
                        .overlay {
                            if ready && !opaqueGlass {
                                Capsule().fill(LinearGradient(
                                    stops:[.init(color:.white.opacity(0.26),location:0),
                                           .init(color:.white.opacity(0.07),location:0.43),
                                           .init(color:.clear,location:0.72)],
                                    startPoint:.topLeading,endPoint:.bottomTrailing))
                            }
                        }
                        .overlay {
                            Capsule().strokeBorder(.white.opacity(ready ? 0.48 : 0.22),lineWidth:1.2)
                        }
                        .allowsHitTesting(false)
                }
                .opacity(ready ? 1 : 0.76)
                .shadow(color:.black.opacity(0.25),radius:10,y:4)
        }.disabled(!ready || starting).accessibilityIdentifier("play")
    }

    @ViewBuilder private func homeActions(_ layout: LauncherLayout) -> some View {
        if layout.split {
            HStack(spacing:0) {
                dock(layout).frame(width:layout.dockWidth)
                Spacer(minLength:16)
                playButton(layout).frame(width:layout.playWidth)
            }
        } else {
            VStack(spacing:0) {
                playButton(layout)
                dock(layout).padding(.top,12)
            }
        }
    }

    private func dock(_ layout: LauncherLayout) -> some View {
        let row = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:6)) : AnyLayout(HStackLayout(spacing:2))
        return row {
            destination(.catalog)
            destination(.controls)
            destination(.settings)
            chatButton
        }
        .padding(.horizontal,9).padding(.vertical,4)
        .frame(minHeight:layout.buttonHeight)
        .background {
            if type.isAccessibilitySize { Frost() }
            else { Color.clear.floatingBar() }
        }
        .overlay {
            let shape = RoundedRectangle(cornerRadius:type.isAccessibilitySize ? 22 : 32)
            if !opaqueGlass {
                shape.strokeBorder(LinearGradient(
                    colors:[.white.opacity(0.24),.clear,.white.opacity(0.10)],
                    startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.7)
                .allowsHitTesting(false)
            }
        }
    }

    private var chatButton: some View {
        Button(action:toggleChat) {
            VStack(spacing:3) {
                Image(systemName:chatExpanded ? "chevron.up" : "bubble.left.and.bubble.right")
                    .font(.headline)
                Text("Чат").font(.caption.weight(.semibold))
            }
            .foregroundStyle(chatExpanded ? Lagoon.ice : .white)
            .frame(maxWidth:.infinity,minHeight:48)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(chatExpanded ? "Свернуть чат" : "Открыть общий чат")
        .accessibilityIdentifier("launcher-chat-toggle")
    }

    private func toggleChat() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration:0.22)) {
            if !chatExpanded { profileExpanded = false }
            chatExpanded.toggle()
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
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height
            let maxWidth: CGFloat = type.isAccessibilitySize ? 440 : 308
            HStack(spacing:12) {
                if reduced {
                    Image(systemName:"gamecontroller")
                        .foregroundStyle(Lagoon.ice)
                        .accessibilityHidden(true)
                } else {
                    ProgressView().tint(Lagoon.ice).accessibilityHidden(true)
                }
                VStack(alignment:.leading,spacing:3) {
                    Text("Запуск игры…").font(.headline)
                    Text("Horizon PE  ·  Java 26.3")
                        .font(.caption).foregroundStyle(.white.opacity(0.82))
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                .fixedSize(horizontal:false,vertical:true)
            }
            .padding(.horizontal,16).padding(.vertical,10)
            .frame(width:max(0,min(maxWidth,proxy.size.width-32)))
            .modifier(LaunchGlass(opaque:opaque))
            .padding(.bottom,wide ? 8 : 13)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
            .accessibilityElement(children:.combine)
            .accessibilityIdentifier("panorama.launch-status")
        }
        .foregroundStyle(.white)
    }
}

private struct LaunchGlass: ViewModifier {
    let opaque: Bool
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius:23,style:.continuous) }

    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content.background(Lagoon.night,in:shape)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular.tint(Lagoon.night.opacity(0.48)),in:shape)
            } else {
                content.background { Frost(radius:23) }
            }
            #else
            content.background { Frost(radius:23) }
            #endif
        }
    }
}
