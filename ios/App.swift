import SwiftUI
import UniformTypeIdentifiers
import SceneKit

@_silgen_name("voxel_transform")
func transform(_ p: UnsafePointer<CChar>, _ op:Int32, _ a:Int32, _ b:Int32, _ c:Int32) -> UnsafeMutablePointer<CChar>?
@_silgen_name("voxel_free")
func releaseText(_ p:UnsafeMutablePointer<CChar>)

func rust(_ s:String,_ op:Int32 = 0,_ a:Int = 0,_ b:Int = 0,_ c:Int = 0) -> String? {
    guard !s.utf8.contains(0), let p = s.withCString({transform($0, op, Int32(a), Int32(b), Int32(c))}) else {return nil}
    defer {releaseText(p)}
    return String(validatingUTF8:p)
}
let green = Color(red:0.604,green:0.525,blue:1.0)
let panel = Color(red:0.094,green:0.102,blue:0.133)
struct Card<Content:View>:View {
    @ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:15){content}
            .frame(maxWidth:.infinity,alignment:.leading).padding(17)
            .background(panel,in:RoundedRectangle(cornerRadius:22))
    }
}
struct Snow:View {
    var body:some View {
        TimelineView(.animation(minimumInterval:1/30)){time in
            Canvas {ctx,size in
                for i in 1...58 {
                    let t = time.date.timeIntervalSinceReferenceDate
                    let x = size.width * CGFloat(i*37%101)/101 + CGFloat(sin(t+Double(i))*9)
                    let y = CGFloat(t * Double(i%18+8)+Double(i*133)).truncatingRemainder(dividingBy:max(1,size.height))
                    let d = CGFloat(2+i%5)
                    ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:d,height:d)),with:.color(.cyan.opacity(0.24)))
                }
            }
        }.allowsHitTesting(false)
    }
}
struct Launcher:View {
    private static let canvas = Color(red:0.051,green:0.055,blue:0.075)
    @ObservedObject var feedback = Feedback.shared
    @Environment(\.accessibilityReduceMotion) var reduce
    @AppStorage("snow") var winter = false
    @AppStorage("nick") var nick = "Player67023"
    @AppStorage("hz") var fast = false
    @State var tap = true
    @AppStorage("opacity") var opacity = 80.0
    @AppStorage("button") var button = 100.0
    @AppStorage("stick") var stick = 100.0
    @AppStorage("touchDirty") var touchDirty = false
    @AppStorage("slim") var slim = false
    @State var page: Page?
    @State var available = false
    @State var message = ""
    @State var report = ""
    @AppStorage("landscapeGame") var landscape = true
    @AppStorage("hold") var hold = true
    @AppStorage("delay") var delay = 420.0
    enum Page: String, Identifiable {
        case controls = "Управление", catalog = "Дополнения", profile = "Профиль"
        case settings = "Настройки", resources = "Ресурсы игры"
        var id: String { rawValue }
    }
    func refresh() {
        if let text = try? String(contentsOf:Resources.docs.appendingPathComponent("options.txt"), encoding:.utf8),
           let setting = text.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("toggleCrouch:") }) {
            tap = setting == "toggleCrouch:true"
        }
        do {
            if FileManager.default.fileExists(atPath:PersonalResources.root.appendingPathComponent("horizon-resources.json").path) || FileManager.default.fileExists(atPath:PersonalResources.backup.appendingPathComponent("horizon-resources.json").path) {
                report = "Java 26.3  •  Личный пакет"
            } else {
                try Resources.installBundledLab()
                try Resources.verify(Resources.root)
                report = "Java 26.3  •  Тестовый пакет"
            }
            available = true
        } catch { available=false; report=error.localizedDescription }
    }
    func save(_ op:Int) throws {
        let file=Resources.docs.appendingPathComponent(op==3 ? "options.txt":"touch-controls.txt")
        let fm=FileManager.default
        let exists=fm.fileExists(atPath:file.path)
        let old=exists ? try String(contentsOf:file,encoding:.utf8) : ""
        let new=op==3 ? rust(old,3,tap ? 1:0) : rust(old,2,Int(button),Int(opacity),Int(stick))
        guard let new else {throw Resources.Problem(detail:"Проверь параметры управления и графики")}
        guard new != old else{return}
        if exists {
            let backup=file.appendingPathExtension("bak")
            if !fm.fileExists(atPath:backup.path) {try fm.copyItem(at:file,to:backup)}
        }
        try new.write(to:file,atomically:true,encoding:.utf8)
    }
    func launch(){
        refresh()
        guard available else {message=report;return}
        guard rust(nick) != nil else {message="Проверь ник в разделе «Профиль»";return}
        do {
            // Preserve individual in-game edits unless these sliders changed.
            if touchDirty || !FileManager.default.fileExists(atPath:Resources.docs.appendingPathComponent("touch-controls.txt").path) {
                try save(2)
                touchDirty = false
            }
            let marker=Resources.docs.appendingPathComponent("voxel-frame.txt")
            if FileManager.default.fileExists(atPath:marker.path){try FileManager.default.removeItem(at:marker)}
            feedback.start(nick,delay:hold ? Int32(delay):0,landscape:landscape,highRefresh:fast)
        } catch {message=error.localizedDescription}
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            VStack(spacing: 10) {
                header
                    .frame(maxWidth: 850)
                    .padding(.horizontal, wide ? 25 : 18)
                    .padding(.top, 7)
                home(wide)
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(Self.canvas.ignoresSafeArea())
            .overlay { if feedback.splash { splash(wide) } }
        }
        .font(.system(.body,design:.rounded,weight:.semibold)).tint(green)
        .onAppear {refresh()}
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)){_ in
            if !feedback.starting { refresh() }
        }
        .onReceive(feedback.$problem){error in if !error.isEmpty {message=error}}
        .onChange(of:button){ _,_ in touchDirty = true }
        .onChange(of:stick){ _,_ in touchDirty = true }
        .onChange(of:opacity){ _,_ in touchDirty = true }
        .disabled(feedback.starting)
        .sheet(item:$page) { item in
            if item == .resources {
                GameResourcesView(didInstall:refresh)
            } else {
                NavigationStack {
                    ScrollView {
                        VStack(spacing:16) {
                            switch item {
                            case .controls: controls
                            case .profile: profile
                            case .catalog: Catalog()
                            case .settings: settings
                            case .resources: EmptyView()
                            }
                        }.padding()
                    }
                    .navigationTitle(item.rawValue)
                    .toolbar {
                        ToolbarItem(placement:.confirmationAction){Button("Готово"){page=nil}}
                    }
                }.tint(green)
            }
        }
        .alert("Horizon PE",isPresented:Binding(get:{!message.isEmpty},set:{if !$0 {message="";feedback.problem=""}})){
            Button("OK"){message="";feedback.problem=""}
        } message:{Text(message)}
    }

    // A compact iPhone adaptation of Horizon's dark, violet-accented launcher.
    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(panel)
                if let icon = Artwork.image("Icon") {
                    Image(uiImage: icon).resizable().scaledToFill()
                }
            }.frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 10))
            Text("Horizon PE").font(.system(size: 19, weight: .semibold))
            Spacer()
            Image(systemName: "paperplane.fill")
                .frame(width: 44, height: 44)
                .foregroundStyle(.white.opacity(0.6))
                .accessibilityLabel("Telegram, канал пока недоступен")
            Button { page = .settings } label: {
                Image(systemName: "gearshape").frame(width: 44, height: 44)
                    .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
            }.accessibilityLabel("Настройки")
        }.foregroundStyle(.white)
    }

    private func home(_ wide: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero(wide)
                if wide {
                    HStack(alignment: .top, spacing: 14) {
                        playPanel
                        libraryPanel
                    }
                } else {
                    playPanel
                    libraryPanel
                }
                HStack {
                    Text("HORIZON PE")
                    Spacer()
                    Text("0.20.1")
                }
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.44))
                .padding(.horizontal, 2)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: 850)
            .padding(.horizontal, wide ? 25 : 18)
            .padding(.top, 4)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func hero(_ wide: Bool) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color(red: 0.22, green: 0.17, blue: 0.36), Self.canvas],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                if let art = Artwork.image("Valley") {
                    Image(uiImage: art).resizable().interpolation(.none).scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                if winter && !reduce { Snow() }
                LinearGradient(stops: [.init(color: .clear, location: 0.10),
                    .init(color: .black.opacity(0.18), location: 0.36),
                    .init(color: Self.canvas.opacity(0.96), location: 1)],
                    startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 8) {
                    Text("JAVA EDITION   /   26.3")
                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                        .tracking(1.3)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(.black.opacity(0.56), in: RoundedRectangle(cornerRadius: 5))
                    Text("Horizon")
                        .font(.system(size: wide ? 38 : 52, weight: .semibold))
                        .tracking(-2)
                        .accessibilityAddTraits(.isHeader)
                    Text("Миры Java Edition на iPhone")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                }.padding(wide ? 20 : 23)
            }
        }
        .frame(height: wide ? 162 : 262)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.13)))
    }

    private var playPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "square.3.layers.3d")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(green)
                    .frame(width: 42, height: 42)
                    .background(green.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Java 26.3").font(.headline)
                    Text(!available ? "Проверь ресурсы игры" :
                           report.contains("Личный") ? "Личный пакет подключён" : "Встроенный тестовый пакет")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if available {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                        .accessibilityLabel("Ресурсы готовы")
                }
            }
            Button(action: launch) {
                HStack {
                    Label(feedback.starting ? "Запуск…" : "Играть", systemImage: "play.fill")
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold))
                }
                .font(.system(.headline, weight: .bold))
                .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 56)
                .background(green, in: RoundedRectangle(cornerRadius: 9))
                .foregroundStyle(Self.canvas)
            }.buttonStyle(.plain).accessibilityIdentifier("play")
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .background(panel, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.08)))
    }

    private var libraryPanel: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("БИБЛИОТЕКА")
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .tracking(1.45).foregroundStyle(.secondary)
                .padding(.horizontal, 4).padding(.bottom, 4)
            Button { page = .resources } label: {
                utilityRow("Ресурсы игры", "Импорт или загрузка ZIP", "shippingbox")
            }.buttonStyle(.plain).accessibilityIdentifier("resources")
            HStack(spacing: 8) {
                utilityTile(.profile, "person.crop.circle")
                utilityTile(.controls, "gamecontroller")
                utilityTile(.catalog, "square.grid.2x2")
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func utilityRow(_ title: String, _ detail: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(green)
                .frame(width: 38, height: 38)
                .background(green.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).frame(minHeight: 62)
        .background(panel, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
    }

    private func utilityTile(_ item: Page, _ icon: String) -> some View {
        Button { page = item } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20, weight: .regular)).foregroundStyle(green)
                Text(item.rawValue).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 67)
            .background(panel, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func splash(_ wide:Bool) -> some View {
        ZStack(alignment:.bottomLeading) {
            Color(red:0.014,green:0.034,blue:0.113).ignoresSafeArea()
            if let backdrop = Artwork.image(wide ? "SplashLandscape" : "SplashPortrait") {
                Image(uiImage: backdrop)
                    .resizable().interpolation(.none).scaledToFit()
                    .frame(maxWidth:.infinity,maxHeight:.infinity).ignoresSafeArea()
            } else {
                VStack(spacing: 8) {
                    Text("HORIZON PE").font(.system(.largeTitle, design: .monospaced).weight(.heavy))
                    Text("Запуск игры…").font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            VStack(alignment:.leading,spacing:3) {
                ForEach(Array(feedback.lines.suffix(wide ? 3 : 5).enumerated()),id:\.offset) { _,line in
                    Text(verbatim:line).lineLimit(1).truncationMode(.middle)
                }
            }.font(.system(size:wide ? 12 : 13,design:.monospaced))
                .foregroundStyle(.white).padding(10).frame(maxWidth:.infinity,alignment:.leading)
                .background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:10))
                .padding(.horizontal,16).padding(.bottom,5)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    func slider(_ label:String,_ value:Binding<Double>,_ range:ClosedRange<Double>)->some View {
        VStack{HStack{Text(label);Spacer();Text("\(Int(value.wrappedValue)) %").foregroundStyle(green)}
            Slider(value:value,in:range,step:5)}
    }
    @ViewBuilder var controls:some View {
        Card {
            Label("Сенсорное управление",systemImage:"hand.tap.fill")
            slider("Размер кнопок",$button,50...250)
            slider("Джойстик",$stick,50...250)
            slider("Непрозрачность",$opacity,20...100)
            Toggle("Ломание удержанием",isOn:$hold)
            if hold {
                Text("Задержка • \(Int(delay)) мс")
                Slider(value:$delay,in:150...1200,step:10)
            }
        }
        Card {
            Text("Режим Sneak (Shift)")
            Picker("Sneak",selection:Binding(get:{ tap },set:{ value in
                let old = tap
                tap = value
                do { try save(3) } catch { tap = old; message = error.localizedDescription }
            })) { Text("Удержание").tag(false); Text("Нажатие").tag(true) }.pickerStyle(.segmented)
            Text("Другие параметры графики меняются в меню игры.").font(.footnote).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder var settings:some View {
        Card {
            Text("Ориентация игры")
            Picker("Ориентация игры",selection:$landscape) {
                Text("Горизонтальная").tag(true)
                Text("Как на iPhone").tag(false)
            }.pickerStyle(.segmented)
            Toggle("Снег в лаунчере",isOn:$winter).disabled(reduce)
            Link("Horizon PE  •  0.20.1",destination:URL(string:"https://github.com/MEDA898/voxel-ios-rust/tree/horizon-pe-021")!)
        }
        Card {
            Toggle("ProMotion 120 Hz",isOn:$fast)
            Text("Лимит \(fast ? 120:60) FPS. Фактическая частота зависит от устройства и мира.").font(.footnote).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder var profile:some View {
        Card {
            Text("ОФЛАЙН-ПРОФИЛЬ")
            TextField("Player67023",text:$nick).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder).foregroundStyle(green)
            Text(rust(nick) ?? "3–24 символа • A–Z, a–z, 0–9 и _").font(.caption.monospaced()).textSelection(.enabled)
            Text("Ник передаётся в Horizon при запуске. Офлайн-UUID зависит от имени.").font(.footnote).foregroundStyle(.secondary)
        }
        Card {
            Text("3D ПРЕДПРОСМОТР")
            Picker("Руки",selection:$slim){Text("4 px").tag(false);Text("3 px").tag(true)}.pickerStyle(.segmented)
            SceneView(scene:avatar(slim,reduce),options:[.autoenablesDefaultLighting,.allowsCameraControl]).frame(height:265).clipShape(RoundedRectangle(cornerRadius:16))
        }
    }
}
func avatar(_ slim:Bool,_ reduce:Bool)->SCNScene {
    let scene = SCNScene()
    scene.background.contents = UIColor(red:0.07,green:0.09,blue:0.12,alpha:1)
    let model = SCNNode()
    scene.rootNode.addChildNode(model)
    func box(_ x:Float,_ y:Float,_ z:Float,_ w:CGFloat,_ h:CGFloat,_ d:CGFloat,_ color:UIColor){
        let shape=SCNBox(width:w,height:h,length:d,chamferRadius:0.06)
        shape.firstMaterial?.diffuse.contents=color
        let n=SCNNode(geometry:shape)
        n.position=SCNVector3(x,y,z)
        model.addChildNode(n)
    }
    box(0,12,0,8,8,8,.systemMint)
    box(0,12,4,7,3,1,.black)
    box(0,2,0,8,12,4,.systemTeal)
    for i:Float in [-1,1] {
        box(i*2,12,4.6,1,1,0.3,.cyan)
        box(i*2,-10,0,3.95,12,4,.darkGray)
        box(i*(slim ? 5.5:6),2,0,slim ? 3:4,12,4,.systemIndigo)
    }
    if !reduce { model.runAction(.repeatForever(.rotateBy(x:0,y:6.283185,z:0,duration:12))) }
    let camera=SCNNode()
    camera.camera=SCNCamera()
    camera.position=SCNVector3(0,0,37)
    scene.rootNode.addChildNode(camera)
    return scene
}
