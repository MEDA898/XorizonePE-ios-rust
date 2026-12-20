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
        LinearGradient(
          colors: [Color(red: 0.06, green: 0.10, blue: 0.22), Color(red: 0.05, green: 0.31, blue: 0.32)],
          startPoint: .topLeading, endPoint: .bottomTrailing
        ).ignoresSafeArea()
        ScrollView {
          VStack(spacing: 12) {
            Label("HORIZON PE", systemImage: "mountain.2.fill")
              .font(.headline.bold()).tracking(3).foregroundStyle(.mint)
            Text("1.12.2 Rust").font(.system(size: 42, weight: .bold, design: .rounded))
              .accessibilityIdentifier("legacy.title")
            Text("Экспериментальный режим • Отдельные миры 64 × 64")
              .font(.subheadline).multilineTextAlignment(.center)
            NavigationLink {
              LabWorldList(route: route)
            } label: {
              Label("Одиночная игра", systemImage: "play.fill")
                .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
            .padding(.top, 10).accessibilityIdentifier("legacy.singleplayer")
            #if HPE_NATIVE_LEGACY
              Button("В лаунчер") { dismiss() }
                .buttonStyle(.bordered).controlSize(.large)
            #endif
          }
          .foregroundStyle(.white).frame(maxWidth: 380)
          .padding(24).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center)
      }
      .toolbar(.hidden, for: .navigationBar)
    }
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
