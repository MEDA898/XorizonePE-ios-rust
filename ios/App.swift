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
let green = Color(red:0.31,green:0.94,blue:0.88)
let panel = Color(red:0.075,green:0.10,blue:0.21)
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
    @ObservedObject var feedback = Feedback.shared
    @Environment(\.accessibilityReduceMotion) var reduce
    @AppStorage("snow") var winter = false
    @AppStorage("nick") var nick = "Player67023"
    @AppStorage("hz") var fast = false
    @AppStorage("distance") var distance = 6
    @AppStorage("tap") var tap = true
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
        let file=Resources.docs.appendingPathComponent(op==1 ? "options.txt":"touch-controls.txt")
        let fm=FileManager.default
        let exists=fm.fileExists(atPath:file.path)
        let old=exists ? try String(contentsOf:file,encoding:.utf8) : ""
        let new=op==1 ? rust(old,1,fast ? 120:60,distance,tap ? 1:0) : rust(old,2,Int(button),Int(opacity),Int(stick))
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
            try save(1)
            // Preserve individual in-game edits unless these sliders changed.
            if touchDirty || !FileManager.default.fileExists(atPath:Resources.docs.appendingPathComponent("touch-controls.txt").path) {
                try save(2)
                touchDirty = false
            }
            let marker=Resources.docs.appendingPathComponent("voxel-frame.txt")
            if FileManager.default.fileExists(atPath:marker.path){try FileManager.default.removeItem(at:marker)}
            feedback.start(nick,delay:hold ? Int32(delay):0,landscape:landscape)
        } catch {message=error.localizedDescription}
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            VStack(spacing: 10) {
                header
                Spacer(minLength: 0)
                if wide {
                    HStack(alignment: .bottom, spacing: 24) {
                        shortcuts
                        actions.frame(maxWidth: 350)
                    }
                } else {
                    actions
                    shortcuts.padding(.top, 6)
                }
            }
            .padding(.horizontal, wide ? 26 : 20)
            .padding(.vertical, 12)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background {
                GeometryReader { canvas in
                    Image(wide ? "Icon" : "Valley")
                        .resizable().interpolation(.none).scaledToFill()
                        .frame(width:canvas.size.width,height:canvas.size.height)
                        .clipped()
                }.ignoresSafeArea()
                LinearGradient(colors:[.black.opacity(0.38),.clear,.clear,panel.opacity(0.94)],
                               startPoint:.top,endPoint:.bottom).ignoresSafeArea()
                if winter && !reduce { Snow() }
            }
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

    private var header: some View {
        HStack(spacing:10) {
            (Text("HORIZON ")+Text("PE").foregroundColor(green))
                .font(.system(size:24,weight:.black,design:.rounded))
                .tracking(1).minimumScaleFactor(0.65).lineLimit(1)
            Spacer()
            Image(systemName:"paperplane.fill")
                .rotationEffect(.degrees(9)).font(.title3)
                .frame(width:38,height:38).background(Color(red:0.12,green:0.62,blue:0.87),in:Circle())
                .accessibilityLabel("Telegram, канал пока недоступен")
            Button {page = .settings} label:{
                Image(systemName:"gearshape.fill").frame(width:44,height:44)
                    .background(.white.opacity(0.13),in:Circle())
            }.accessibilityLabel("Настройки")
        }.foregroundStyle(.white)
    }

    private var actions: some View {
        VStack(spacing:10) {
            HStack(spacing:7) {
                Circle().fill(available ? green : .orange).frame(width:7,height:7)
                Text(available ? report : "Проверь ресурсы игры").font(.footnote.bold()).lineLimit(1)
            }.padding(.horizontal,12).padding(.vertical,7).background(panel.opacity(0.82),in:Capsule())
            Button(action:launch) {
                Label(feedback.starting ? "Запуск…" : "Играть",systemImage:"play.fill")
                    .font(.title2.bold()).frame(maxWidth:.infinity,minHeight:56)
                    .background(LinearGradient(colors:[green,.init(red:0.1,green:0.82,blue:0.85)],
                                               startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:19))
                    .foregroundStyle(panel)
            }.accessibilityIdentifier("play")
            Button {page = .resources} label:{
                Label("Ресурсы игры",systemImage:"shippingbox.fill")
                    .frame(maxWidth:.infinity,minHeight:48).foregroundStyle(.white)
                    .background(panel.opacity(0.95),in:RoundedRectangle(cornerRadius:17))
                    .overlay(RoundedRectangle(cornerRadius:17).stroke(.white.opacity(0.2)))
            }.accessibilityIdentifier("resources")
        }.lineLimit(1).minimumScaleFactor(0.7)
    }

    private var shortcuts: some View {
        HStack(spacing:0) {
            shortcut(.profile,"person.crop.circle")
            shortcut(.controls,"gamecontroller")
            shortcut(.catalog,"square.grid.2x2")
        }.padding(.vertical,9).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:22))
    }
    private func shortcut(_ item:Page,_ symbol:String) -> some View {
        Button {page=item} label:{
            VStack(spacing:5) {
                Image(systemName:symbol).font(.title3)
                Text(item.rawValue).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.65)
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.foregroundStyle(.white)
    }

    private func splash(_ wide:Bool) -> some View {
        ZStack(alignment:.bottomLeading) {
            Color(red:0.014,green:0.034,blue:0.113).ignoresSafeArea()
            Image(wide ? "SplashLandscape":"SplashPortrait")
                .resizable().interpolation(.none).scaledToFit()
                .frame(maxWidth:.infinity,maxHeight:.infinity).ignoresSafeArea()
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
            Picker("Sneak",selection:$tap){Text("Удержание").tag(false);Text("Нажатие").tag(true)}.pickerStyle(.segmented)
            Text("Изменения применятся при запуске.").font(.footnote).foregroundStyle(.secondary)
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
            Link("Horizon PE  •  0.20.0",destination:URL(string:"https://github.com/MEDA898/voxel-ios-rust/tree/horizon-pe-next")!)
        }
        Card {
            Toggle("ProMotion 120 Hz",isOn:$fast)
            Stepper("Дальность • \(distance) чанков",value:$distance,in:2...32)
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
