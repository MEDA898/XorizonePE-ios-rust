import SwiftUI
import UIKit
import UniformTypeIdentifiers

#if HPE_LEGACY_LAB_APP
  @main struct LegacyLabApp: App {
    var body: some Scene {
      WindowGroup { LabMenu(route: LegacyPlayRoute(root: .applicationSupportDirectory, pack: nil)) }
    }
  }
#endif

private struct LabDestination: Identifiable {
  let game: LabSession
  var id: UInt64 { game.id }
}

private struct LabCanvas: UIViewControllerRepresentable {
  let game: LabSession
  let pack: LabResourcePack?
  let exit: () -> Void
  func makeUIViewController(context: Context) -> LabWorldController {
    let settings = LabSettings(
      defaults: .standard, documents: .documentsDirectory,
      maximumFPS: UIScreen.main.maximumFramesPerSecond)
    return LabWorldController(game: game, settings: settings, pack: pack, exit: exit)
  }
  func updateUIViewController(_ controller: LabWorldController, context: Context) {}
}

struct LabMenu: View {
  let route: LegacyPlayRoute
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ZStack {
        Group {
          if let pack = route.pack, pack.completeSky {
            HorizonTitleSky(pack: pack).overlay(Color.black.opacity(0.28))
          } else { LabTitleBackdrop() }
        }
        .ignoresSafeArea().accessibilityHidden(true).allowsHitTesting(false)
        GeometryReader { viewport in
          ScrollView {
            VStack(spacing: 0) {
              VStack(spacing: 3) {
                Group {
                  if let image = route.pack?.titleArt[7]?.cg {
                    Image(decorative: image, scale: 1).interpolation(.none).resizable()
                      .scaledToFit().frame(maxWidth: 380, maxHeight: 82)
                  } else {
                    Text("HORIZON PE")
                      .font(.system(size:44,weight:.black,design:.monospaced))
                      .tracking(3).lineLimit(1).minimumScaleFactor(0.58)
                  }
                }
                .shadow(color:.black,radius:0,x:3,y:3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Horizon PE")
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("legacy.logo")
                HorizonBitmapLabel(caption: "Horizon 1.12.2", pack: route.pack)
                  .font(.system(.headline,design:.monospaced).bold())
                  .shadow(color:.black,radius:0,x:2,y:2)
                  .accessibilityIdentifier("legacy.title")
              }
              .padding(.top,min(68,max(20,viewport.size.height*0.13)))
              .padding(.bottom,20)

              Spacer(minLength:12)

              VStack(spacing: 9) {
                NavigationLink {
                  #if HPE_NATIVE_LEGACY
                    HorizonWorldList(route:route)
                  #else
                    LabWorldList(route:route)
                  #endif
                } label: { titleButton("Одиночная игра") }
                .buttonStyle(HorizonTitleAction(pack: route.pack))
                .accessibilityIdentifier("legacy.singleplayer")

                HStack(spacing: 8) {
                  NavigationLink {
                    LabTitleSettings(pack: route.pack)
                  } label: { titleButton("Настройки…") }
                  .buttonStyle(HorizonTitleAction(pack: route.pack))
                  .accessibilityIdentifier("legacy.settings")
                  #if HPE_NATIVE_LEGACY
                    Button { dismiss() } label: { titleButton("В лаунчер") }
                      .buttonStyle(HorizonTitleAction(pack: route.pack))
                      .accessibilityIdentifier("legacy.exit")
                  #endif
                }
                .padding(.top,13)
              }
              .frame(maxWidth:365)



              Spacer(minLength:28)
            }
            .foregroundStyle(.white)
            .padding(.horizontal,22)
            .frame(maxWidth:.infinity,minHeight:viewport.size.height)
          }
          .scrollBounceBehavior(.basedOnSize)
        }
      }
      .safeAreaInset(edge:.bottom,spacing:0) {
        HStack {
          Text("Horizon 1.12.2")
            .accessibilityIdentifier("legacy.version")
          Spacer(minLength:12)
          Text("Тестовая версия")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.white.opacity(0.92))
        .shadow(color:.black,radius:0,x:1,y:1)
        .padding(.horizontal,12).padding(.vertical,6)
      }
      .toolbar(.hidden,for:.navigationBar)
    }
  }

  private func titleButton(_ label: String) -> some View { HorizonBitmapLabel(caption: label, pack: route.pack) }
}

/// Original low-resolution silhouettes, not a copied Minecraft panorama.
private struct LabTitleBackdrop: View {
  var body: some View {
    Canvas { context,size in
      let bounds=CGRect(origin:.zero,size:size)
      context.fill(Path(bounds),with:.linearGradient(
        Gradient(colors:[Color(red:0.16,green:0.29,blue:0.48),
                         Color(red:0.53,green:0.64,blue:0.65)]),
        startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
      for layer in 0..<3 {
        let steps=29
        let band=size.width/CGFloat(steps)
        let crest=size.height*(0.41+CGFloat(layer)*0.13)
        let tint:[Color]=[Color(red:0.24,green:0.38,blue:0.43),
                          Color(red:0.15,green:0.28,blue:0.31),
                          Color(red:0.09,green:0.19,blue:0.21)]
        for col in 0..<steps {
          let wave=(col*(layer*4+7)+((col+layer)%7)*3)%11
          let top=crest+size.height*CGFloat(wave-5)*0.013
          let rect=CGRect(x:CGFloat(col)*band,y:top,width:band+0.5,height:max(0,size.height-top))
          context.fill(Path(rect),with:.color(tint[layer]))
        }
      }
    }
    .overlay(Color.black.opacity(0.28))
  }
}

private struct LabTitleSettings: View {
  let pack: LabResourcePack?
  @Environment(\.dismiss) private var dismiss
  @AppStorage("gameRenderScale") private var scale = 75
  @AppStorage("hz") private var highRefresh = false
  @AppStorage("touchHUD") private var hud = true
  @AppStorage("peTouchProfile") private var profile = "Horizon"
  @AppStorage("peSwipeSpeed") private var sensitivity = 100.0
  @AppStorage("gyroEnabled") private var gyro = false
  @AppStorage("gyroInvertHorizontal") private var invertX = false
  @AppStorage("gyroInvertVertical") private var invertY = false
  @AppStorage("gyroSensitivityHorizontal") private var horizontal = 100.0
  @AppStorage("gyroSensitivityVertical") private var vertical = 100.0
  @AppStorage("gyroDeadzone") private var deadzone = 0.012
  @AppStorage("gyroSmoothing") private var smoothing = 0.0
  @AppStorage("hpe.solo.view") private var localView = false
  @AppStorage("hpe.solo.fov") private var fov = 70.0
  @AppStorage("hpe.solo.light") private var light = 50.0
  @AppStorage("hpe.solo.sky") private var sky = true
  @AppStorage("hpe.solo.fog") private var fog = true
  @AppStorage("hpe.solo.effects") private var effects = 100.0
  @AppStorage("hpe.solo.steps") private var steps = 100.0
  @State private var editing = false

  var body: some View {
    Form {
      Section("Horizon 1.12.2") {
        NavigationLink("Графика и частота кадров") { graphics }
        NavigationLink("Управление и HUD") { controls }
        NavigationLink("Гироскоп") { motion }
        NavigationLink("Звук") { sound }
        NavigationLink("Ресурсы меню") { resources }
      }
    }
    .navigationTitle("Настройки")
    .toolbar(.visible, for: .navigationBar)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
  }

  private var graphics: some View {
    Form {
      Section("Общие настройки Horizon PE") {
        Picker("Масштаб рендера", selection: $scale) {
          ForEach([50,65,75,100],id:\.self) { value in Text("\(value)%").tag(value) }
        }
        Toggle("До 120 кадров/с", isOn: $highRefresh)
        Text("Частота зависит от экрана, режима батареи и ограничения FPS.")
          .font(.footnote).foregroundStyle(.secondary)
      }
      Section("Только для миров Horizon 1.12.2") {
        Toggle("Свой вид мира", isOn: $localView)
        if localView {
          Text("Поле зрения \(fov, specifier: "%.0f")°")
          Slider(value: $fov, in: 30...110, step: 1)
          Text("Яркость \(light, specifier: "%.0f")%")
          Slider(value: $light, in: 0...100, step: 1)
          Toggle("Небо", isOn: $sky)
          Toggle("Туман", isOn: $fog)
        } else {
          Text("Используются параметры графики лаунчера.").font(.footnote)
        }
      }
    }.navigationTitle("Графика")
  }

  private var controls: some View {
    Form {
      Section("Общие настройки Horizon PE") {
        Toggle("Сенсорный HUD", isOn: $hud)
        Picker("Профиль", selection: $profile) {
          ForEach(TouchProfile.allCases, id: \.rawValue) { p in Text(p.rawValue).tag(p.rawValue) }
        }
        Text("Чувствительность \(sensitivity, specifier: "%.0f")%")
        Slider(value: $sensitivity, in: 25...300, step: 5)
        #if HPE_NATIVE_LEGACY
        Button("Редактор HUD") { editing = true }
          .fullScreenCover(isPresented: $editing) { TouchEditor(finish: { _ in editing = false }) }
        #endif
      }
      Text("Коснитесь ячейки и выберите материал в «Блоки». Клавиши 1–9 меняют ячейку. F3 показывает координаты и FPS.")
    }.navigationTitle("Управление")
  }

  private var motion: some View {
    Form {
      Toggle("Гироскоп Horizon PE", isOn: $gyro)
      Section("Чувствительность") {
        Text("По горизонтали \(horizontal, specifier: "%.0f")%")
        Slider(value: $horizontal, in: 25...300, step: 5)
        Text("По вертикали \(vertical, specifier: "%.0f")%")
        Slider(value: $vertical, in: 25...300, step: 5)
        Toggle("Инверсия по горизонтали", isOn: $invertX)
        Toggle("Инверсия по вертикали", isOn: $invertY)
        Text("Мёртвая зона \(deadzone, specifier: "%.3f")°")
        Slider(value: $deadzone, in: 0...0.08, step: 0.001)
        Text("Сглаживание \(smoothing, specifier: "%.0f")%")
        Slider(value: $smoothing, in: 0...80, step: 1)
      }.disabled(!gyro)
    }.navigationTitle("Гироскоп")
  }

  private var sound: some View {
    Form {
      Section("Громкость Horizon 1.12.2") {
        Text("Блоки \(effects, specifier: "%.0f")%")
        Slider(value: $effects, in: 0...100, step: 1)
        Text("Шаги \(steps, specifier: "%.0f")%")
        Slider(value: $steps, in: 0...100, step: 1)
        Text("Звуков из пакета загружено \(pack?.audio.count ?? 0). При отсутствии записи шаги беззвучны.")
          .font(.footnote)
      }
    }.navigationTitle("Звук")
  }

  private var resources: some View {
    Form {
      if let pack {
        Section("Прочитано из ZIP") {
          Text("Изображений меню \(pack.titleArt.count) из 11")
          Text(pack.completeSky ? "Шесть граней панорамы готовы" : "Для панорамы нужны шесть одинаковых по размеру граней")
          Text("Состояний блоков \(pack.availableStates.count)")
        }
        if !pack.unavailableArt.isEmpty {
          Section("Отсутствуют или не поддерживаются") {
            ForEach(pack.unavailableArt, id: \.self) { path in Text(path).font(.caption.monospaced()) }
          }
        }
      } else { Text("Пакет не выбран") }
    }.navigationTitle("Ресурсы меню")
  }
}

private struct LabWorldList: View {
  let route: LegacyPlayRoute
  @State private var destination: LabDestination?
  @State private var worlds = [UInt64]()
  @State private var issue: String?
  @State private var seed = ""
  @State private var title = ""
  @State private var names = [UInt64: String]()
  @State private var selectingRegion = false

  var body: some View {
    List {
      Section("Новый мир") {
        TextField("Название мира", text: $title).accessibilityIdentifier("lab.title")
        TextField("Число для генерации", text: $seed)
          .keyboardType(.numbersAndPunctuation)
        Button("Создать мир") {
          let value = seed.trimmingCharacters(in: .whitespacesAndNewlines)
          if let n = Int64(value) {
            start { try route.create(seed: n, title: title) }
          } else if value.isEmpty {
            start { try route.create(seed: .random(in: Int64.min...Int64.max), title: title) }
          } else {
            issue = "Введите целое число или оставьте поле пустым."
          }
        }.accessibilityIdentifier("lab.create")
      }
      Section("Сохранённые миры") {
        if worlds.isEmpty { Text("Пока нет сохранённых миров").foregroundStyle(.secondary) }
        ForEach(worlds, id: \.self) { id in
          Button { start { try route.reopen(id) } } label: {
            VStack(alignment: .leading) {
              Text(names[id] ?? "Мир")
              Text(String(format: "%016llx", id)).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
          }.accessibilityIdentifier("lab.open." + String(id))
        }
      }
      Section("Только просмотр") {
        Button("Выбрать копию региона .mca") { selectingRegion = true }
          .accessibilityIdentifier("legacy.region")
        Text("Откроется участок 4 × 4 чанка версии 1343. Неизвестные блоки показаны серо-лиловыми кубами. Изменения и сохранение отключены.")
          .foregroundStyle(.secondary).font(.footnote)
      }
      if let issue { Text(issue).foregroundStyle(.red) }
      Text("Параметры графики и управления берутся из Horizon PE.")
        .foregroundStyle(.secondary).font(.footnote)
    }
    .navigationTitle("Одиночная игра")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { reload() }
    .fileImporter(isPresented: $selectingRegion, allowedContentTypes: [.data]) { result in
      start {
        let url = try result.get()
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try route.preview(url)
      }
    }
    .fullScreenCover(item: $destination, onDismiss: reload) { game in
      LabCanvas(game: game.game, pack: route.pack, exit: { destination = nil })
        .ignoresSafeArea().interactiveDismissDisabled()
    }
  }

  private func reload() {
    do {
      worlds = try route.worldIDs()
      names = Dictionary(uniqueKeysWithValues: worlds.map { ($0, route.title($0)) })
      issue = nil
    } catch { issue = error.localizedDescription }
  }

  private func start(_ operation: () throws -> LabSession) {
    guard destination == nil else { return }
    do {
      destination = LabDestination(game: try operation())
      title = ""
      seed = ""
      issue = nil
    } catch { issue = error.localizedDescription }
  }
}
