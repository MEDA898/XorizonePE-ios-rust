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
        LabTitleBackdrop().ignoresSafeArea().accessibilityHidden(true)
        GeometryReader { viewport in
          ScrollView {
            VStack(spacing: 0) {
              VStack(spacing: 3) {
                Text("HORIZON PE")
                  .font(.system(size:44,weight:.black,design:.monospaced))
                  .tracking(3)
                  .lineLimit(1).minimumScaleFactor(0.58)
                  .shadow(color:.black,radius:0,x:3,y:3)
                  .accessibilityAddTraits(.isHeader)
                  .accessibilityIdentifier("legacy.logo")
                Text("Horizon 1.12.2")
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
                .buttonStyle(.plain)
                .accessibilityIdentifier("legacy.singleplayer")

                HStack(spacing: 8) {
                  NavigationLink {
                    LabTitleSettings(pack: route.pack)
                  } label: { titleButton("Настройки…") }
                  .buttonStyle(.plain)
                  .accessibilityIdentifier("legacy.settings")
                  #if HPE_NATIVE_LEGACY
                    Button { dismiss() } label: { titleButton("В лаунчер") }
                      .buttonStyle(.plain)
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

  private func titleButton(_ label: String) -> some View {
    Text(label)
      .font(.system(.body,design:.monospaced).weight(.bold))
      .multilineTextAlignment(.center)
      .frame(maxWidth:.infinity,minHeight:44)
      .padding(.horizontal,8)
      .foregroundStyle(.white)
      .background {
        Rectangle().fill(Color(red:0.31,green:0.33,blue:0.37))
          .overlay(alignment:.top) {
            Rectangle().fill(.white.opacity(0.30)).frame(height:2)
          }
          .overlay(alignment:.bottom) {
            Rectangle().fill(.black.opacity(0.42)).frame(height:3)
          }
          .overlay { Rectangle().strokeBorder(.black,lineWidth:2) }
      }
      .contentShape(Rectangle())
  }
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
  @AppStorage("gameRenderScale") private var scale=75
  @AppStorage("hz") private var highRefresh=false
  @AppStorage("peSwipeSpeed") private var sensitivity=100.0
  @AppStorage("gyroEnabled") private var gyro=false

  var body: some View {
    Form {
      Section("Графика") {
        Picker("Масштаб рендера",selection:$scale) {
          ForEach([50,65,75,100],id:\.self) { value in Text("\(value)%").tag(value) }
        }
        Toggle("До 120 кадров/с",isOn:$highRefresh)
        Text("Настройки общие с Horizon PE. Частота зависит от экрана и ограничений игры.")
          .font(.footnote).foregroundStyle(.secondary)
      }
      Section("Управление Horizon") {
        Toggle("Гироскоп", isOn: $gyro)
        Text("Чувствительность \(Int(sensitivity))%")
        Slider(value: $sensitivity, in: 25...300, step: 5)
      }
      #if HPE_LEGACY_NATIVE_COPY
      Section("Дополнительно") {
        NavigationLink("Открыть отдельную копию мира") { LabNativeCopyEntry(pack: pack) }
      }
      #endif
    }
    .navigationTitle("Настройки")
    .navigationBarTitleDisplayMode(.inline)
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

#if HPE_NATIVE_LEGACY
private struct HorizonWorldList: View {
  let route: LegacyPlayRoute
  private struct Destination: Identifiable {
    let id = UUID()
    let session: HorizonNativeSession
  }
  @State private var destination: Destination?
  @State private var worlds = [HorizonSoloLibrary.Record]()
  @State private var name = ""
  @State private var seed = ""
  @State private var issue: String?
  @State private var opening = false

  var body: some View {
    List {
      Section("Новый мир") {
        TextField("Название мира", text: $name)
          .accessibilityIdentifier("solo.name")
        TextField("Сид — число или текст", text: $seed)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
          .accessibilityIdentifier("solo.seed")
        Text("Оставьте сид пустым для случайной генерации.")
          .font(.caption).foregroundStyle(.secondary)
        Button("Создать мир") {
          let title = name
          let input = seed
          open { try route.createSolo(title: title, seed: input) }
        }.accessibilityIdentifier("solo.create")
      }
      Section("Миры Horizon 1.12.2") {
        if worlds.isEmpty { Text("Пока нет сохранённых миров").foregroundStyle(.secondary) }
        ForEach(worlds) { item in
          Button { open { try route.openSolo(item.id) } } label: {
            VStack(alignment: .leading) {
              Text(item.name)
              Text("Сид \(String(item.seed))").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
          }.accessibilityIdentifier("solo.open." + String(item.id))
        }
      }
      if let issue { Text(issue).foregroundStyle(.red) }
    }
    .disabled(opening)
    .overlay {
      if opening { ProgressView("Загрузка чанков…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) }
    }
    .navigationTitle("Одиночная игра")
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(opening)
    .onAppear { reload() }
    .fullScreenCover(item: $destination, onDismiss: reload) { active in
      LabNativeCopyCanvas(copy: active.session, pack: route.pack, exit: { destination = nil })
        .ignoresSafeArea().interactiveDismissDisabled()
    }
  }

  private func reload() {
    do {
      let index = try route.solo.listing()
      worlds = index.records
      issue = index.unreadable == 0 ? nil : "Не удалось прочитать \(index.unreadable) сохранений. Файлы оставлены без изменений."
    } catch { issue = error.localizedDescription }
  }

  @MainActor private func open(_ work: @escaping @Sendable () throws -> HorizonNativeSession) {
    guard !opening, destination == nil else { return }
    opening = true
    issue = nil
    Task {
      defer { opening = false }
      do {
        let session = try await Task.detached(priority: .userInitiated, operation: work).value
        destination = Destination(session: session)
        name = ""
        seed = ""
      } catch { issue = error.localizedDescription }
    }
  }
}
#endif