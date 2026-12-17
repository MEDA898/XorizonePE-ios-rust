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
let green = Color(red:0.28,green:0.9,blue:0.63)
let panel = Color(red:0.115,green:0.14,blue:0.18)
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
    @AppStorage("snow") var winter = true
    @AppStorage("nick") var nick = "Player67023"
    @AppStorage("hz") var fast = false
    @AppStorage("distance") var distance = 6
    @AppStorage("tap") var tap = true
    @AppStorage("opacity") var opacity = 80.0
    @AppStorage("button") var button = 100.0
    @AppStorage("stick") var stick = 100.0
    @AppStorage("slim") var slim = false
    @State var tab = 0
    @State var available = false
    @State var message = ""
    @State var picking = false
    @State var report = ""
    @State var importing = false
    @AppStorage("mode") var mode = 0
    @AppStorage("hold") var hold = true
    @AppStorage("delay") var delay = 420.0
    let titles = ["Главная","Управление","Дополнения","Профиль","Настройки"]
    let icons = ["play.circle.fill","gamecontroller.fill","puzzlepiece.fill","person.crop.circle.fill","gearshape.fill"]
    func refresh() {
        do {
            try Resources.verify(Resources.root)
            report = "Horizon 26.3 • основные файлы найдены"
            available = true
        } catch { available=false; report=error.localizedDescription }
    }
    func inspect(_ result:Result<[URL],Error>) {
        do {
            guard let folder = try result.get().first else{return}
            importing=true
            Task {
                defer { importing=false; refresh() }
                do {try await Task.detached(priority:.userInitiated){try Resources.install(folder)}.value}
                catch {message=error.localizedDescription}
            }
        } catch {message=error.localizedDescription}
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
        guard rust(nick) != nil else {message="Исправь ник на вкладке «Профиль»";return}
        do {
            try save(1)
            try save(2)
            let marker=Resources.docs.appendingPathComponent("voxel-frame.txt")
            if FileManager.default.fileExists(atPath:marker.path){try FileManager.default.removeItem(at:marker)}
            feedback.starting=true
            if nick.withCString({playWorld($0,Int32(mode),hold ? Int32(delay):0)}) == 0 {
                feedback.starting=false
                message="Не удалось передать запрос Horizon. Перезапусти VOXEL."
            }
        } catch {message=error.localizedDescription}
    }
    var body:some View {
        VStack(spacing:12){
            HStack {
                Image("Icon").resizable().frame(width:46,height:46).clipShape(RoundedRectangle(cornerRadius:13))
                VStack(alignment:.leading){
                    Text("VOXEL  ⁱᴼˢ ❄").font(.title2.bold())
                    Text("Minecraft Java • Metal & Rust").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Link(destination:URL(string:"https://github.com/MEDA898/voxel-ios-rust")!){Image(systemName:"chevron.left.forwardslash.chevron.right").padding(12).background(.blue.opacity(0.15),in:Capsule())}
            }
            ScrollView {
                VStack(spacing:16){
                    switch tab {
                    case 0: home
                    case 1: controls
                    case 2: Catalog()
                    case 3: profile
                    default: settings
                    }
                }.padding(.vertical,4)
            }.id(tab)
            HStack(spacing:0){
                ForEach(0..<5){i in
                    Button {tab=i} label:{
                        VStack(spacing:5){Image(systemName:icons[i]).font(.title3)
                            Text(titles[i]).font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.65)}
                        .frame(maxWidth:.infinity).padding(.vertical,10)
                        .background(green.opacity(tab==i ? 0.14:0),in:RoundedRectangle(cornerRadius:15))
                    }.foregroundStyle(tab==i ? green:Color.gray)
                }
            }.padding(5).background(panel,in:RoundedRectangle(cornerRadius:22))
        }.padding(.horizontal,13).padding(.top,10)
        .font(.system(.body,design:.rounded,weight:.bold)).tint(green)
        .background(Color(red:0.052,green:0.072,blue:0.103).ignoresSafeArea())
        .overlay {if winter && !reduce {Snow()}}
        .onAppear {refresh()}
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)){_ in refresh()}
        .onReceive(feedback.$problem){error in if !error.isEmpty {message=error}}
        .disabled(importing || feedback.starting)
        .fileImporter(isPresented:$picking,allowedContentTypes:[.folder],allowsMultipleSelection:false,onCompletion:inspect)
        .alert("VOXEL",isPresented:Binding(get:{!message.isEmpty},set:{if !$0 {message=""}})){Button("OK"){message=""}} message:{Text(message)}
    }
    @ViewBuilder var home:some View {
        Card {
            HStack {
                Circle().fill(available ? green:Color.orange).frame(width:11,height:11)
                Text(available ? "Ресурсы найдены":"Нужны ресурсы")
                Spacer()
                Text("AArch64").font(.caption.monospaced()).foregroundStyle(green)
            }
            Text(report).font(.footnote).foregroundStyle(.secondary)
            if importing { ProgressView("Копирование ресурсов…") }
            else if !available {
                Button("Выбрать папку resources"){picking=true}
                Button("Проверить снова"){refresh()}
            }
            Picker("Запуск",selection:$mode){
                Text("Выживание").tag(0)
                Text("Творчество").tag(1)
                Text("Меню").tag(2)
            }.pickerStyle(.segmented)
            Text("Режим задаётся при создании мира VOXEL. Для выбора другого мира открой меню.").font(.caption).foregroundStyle(.secondary)
        }
        Button(action:launch) {
            VStack{Label(feedback.starting ? "ЗАПУСК…" : "ИГРАТЬ",systemImage:"play.fill").font(.title2.bold())
                Text(mode==2 ? "Horizon • Меню" : "Мир VOXEL • Java 26.3").font(.caption)}
            .foregroundStyle(.white).frame(maxWidth:.infinity).padding()
            .background(LinearGradient(colors:[.init(red:0.05,green:0.74,blue:0.45),.init(red:0,green:0.55,blue:0.39)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:22))
        }
        Card {
            HStack {Text("›  ТЕКУЩИЙ РЕЛИЗ  v0.18.0");Spacer();Text("ALPHA")}.font(.footnote).foregroundStyle(.yellow)
            Text("• Встроенный Horizon для iPhone\n• Запуск и сохранение мира VOXEL\n• Поиск дополнений на Modrinth").font(.footnote).lineSpacing(6)
            Link("Инструкция для iPhone",destination:URL(string:"https://github.com/MEDA898/voxel-ios-rust#resources")!)
        }
        Card {Text("Офлайн-профиль").foregroundStyle(.secondary);Text(nick);Button("Открыть профиль"){tab=3}}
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
        Card {Text("ИНТЕРФЕЙС И СОБЫТИЯ").foregroundStyle(.secondary)
            Text("Язык лаунчера • Русский")
            Toggle("❄ Зимний ивент",isOn:$winter)}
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
            SceneView(scene:avatar(slim),options:[.autoenablesDefaultLighting,.allowsCameraControl]).frame(height:265).clipShape(RoundedRectangle(cornerRadius:16))
        }
    }
}
func avatar(_ slim:Bool)->SCNScene {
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
    model.runAction(.repeatForever(.rotateBy(x:0,y:6.283185,z:0,duration:12)))
    let camera=SCNNode()
    camera.camera=SCNCamera()
    camera.position=SCNVector3(0,0,37)
    scene.rootNode.addChildNode(camera)
    return scene
}
