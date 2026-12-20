#if HPE_NATIVE_LEGACY
import SwiftUI

private struct ActiveWorld: Identifiable {
  let id = UUID()
  let game: HorizonNativeSession
}

private struct WorldDraft: Identifiable {
  let id = UUID()
  var name = "Новый мир"
  var input = ""
  var rules = HorizonRules()
}

struct HorizonWorldList: View {
  let route: LegacyPlayRoute
  @Environment(\.dismiss) private var dismiss
  @State private var records = [HorizonSoloLibrary.Record]()
  @State private var selection: UInt64?
  @State private var active: ActiveWorld?
  @State private var opening = false
  @State private var problem: String?
  @State private var creating = false
  @State private var draft = WorldDraft()
  @State private var editing = false
  @State private var editName = ""
  @State private var confirming = false

  private var selected: HorizonSoloLibrary.Record? {
    records.first { $0.id == selection && $0.archived != true }
  }

  var body: some View {
    VStack(spacing: 8) {
      List {
        if !records.contains(where: { $0.archived != true }) {
          Text("Нет сохранённых миров").foregroundStyle(.secondary)
        }
        ForEach(records.filter { $0.archived != true }) { item in
          HStack {
            VStack(alignment: .leading, spacing: 3) {
              Text(item.name).font(.headline)
              if let date = item.modified { Text(date.formatted()).font(.caption) }
              Text("\(item.mode.title) · Horizon \(item.generator) · Сид \(String(item.seed))")
                .font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Spacer()
            if selection == item.id { Image(systemName: "checkmark") }
          }
          .contentShape(Rectangle())
          .listRowBackground(selection == item.id ? Color.accentColor.opacity(0.23) : Color.clear)
          .onTapGesture(count: 2) { selection = item.id; play(item.id) }
          .onTapGesture { selection = item.id }
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(selection == item.id ? [.isSelected, .isButton] : [.isButton])
          .accessibilityAction { selection = item.id }
          .accessibilityIdentifier("solo.world." + String(item.id))
        }
        if records.contains(where: { $0.archived == true }) {
          DisclosureGroup("Удалённые миры") {
            ForEach(records.filter { $0.archived == true }) { item in
              Button("Восстановить «\(item.name)»") { update(item.id, archived: false) }
            }
          }
        }
      }.listStyle(.plain)
      if let problem { Text(problem).foregroundStyle(.orange).font(.caption) }
      VStack(spacing: 5) {
        HStack {
          Button("Играть в выбранном мире") { if let selected { play(selected.id) } }
            .disabled(selected == nil).accessibilityIdentifier("solo.play")
          Button("Создать новый мир") {
            draft = WorldDraft()
            creating = true
          }.accessibilityIdentifier("solo.new")
        }
        HStack {
          Group {
            Button("Изменить") { editName = selected?.name ?? ""; editing = true }
            Button("Удалить") { confirming = true }
            Button("Воссоздать") {
              guard let selected else { return }
              draft = WorldDraft(name: selected.name, input: String(selected.seed),
                                 rules: selected.rules ?? HorizonRules())
              creating = true
            }
          }.disabled(selected == nil)
          Button("Отмена") { dismiss() }
        }
      }.buttonStyle(HorizonTitleAction(pack: route.pack)).padding(.horizontal)
    }
    .navigationTitle("Выбор мира").navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar).navigationBarBackButtonHidden(true)
    .disabled(opening)
    .overlay { if opening { ProgressView() } }
    .onAppear(perform: reload)
    .navigationDestination(isPresented: $creating) {
      HorizonNewWorld(route: route, draft: $draft)
    }
    .alert("Переименовать мир", isPresented: $editing) {
      TextField("Название мира", text: $editName)
      Button("Сохранить") { if let selected { update(selected.id, title: editName) } }
      Button("Отмена", role: .cancel) {}
    }
    .alert("Переместить мир в удалённые?", isPresented: $confirming) {
      Button("Удалить", role: .destructive) { if let selected { update(selected.id, archived: true) } }
      Button("Отмена", role: .cancel) {}
    } message: { Text("«\(selected?.name ?? "")» можно будет восстановить из списка.") }
    .fullScreenCover(item: $active, onDismiss: reload) { world in
      LabNativeCopyCanvas(copy: world.game, pack: route.pack, exit: { active = nil })
        .ignoresSafeArea().interactiveDismissDisabled()
    }
  }

  private func reload() {
    do {
      let index = try route.solo.listing()
      records = index.records
      if selected == nil { selection = nil }
      problem = index.unreadable > 0 ? "Не удалось прочитать \(index.unreadable) сохранений. Файлы оставлены без изменений." : nil
    } catch { problem = error.localizedDescription }
  }
  private func update(_ id: UInt64, title: String? = nil, archived: Bool? = nil) {
    do {
      try route.solo.update(id, title: title, archived: archived)
      reload()
    } catch { problem = error.localizedDescription }
  }
  @MainActor private func play(_ id: UInt64) {
    guard !opening, active == nil else { return }
    opening = true
    let input = route
    Task {
      defer { opening = false }
      do {
        let session = try await Task.detached(priority: .userInitiated) { try input.openSolo(id) }.value
        active = ActiveWorld(game: session)
      } catch { problem = error.localizedDescription }
    }
  }
}

private struct HorizonNewWorld: View {
  let route: LegacyPlayRoute
  @Binding var draft: WorldDraft
  @Environment(\.dismiss) private var dismiss
  @State private var options = false
  @State private var opening = false
  @State private var active: ActiveWorld?
  @State private var problem: String?

  var body: some View {
    VStack {
      ScrollView {
        VStack(spacing: 12) {
          if options { advanced } else { basic }
          if let problem { Text(problem).foregroundStyle(.orange) }
        }.frame(maxWidth: 560).padding()
      }
      HStack {
        Button("Создать новый мир", action: create)
          .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    draft.name.unicodeScalars.count > 48 || draft.input.utf8.count > 4096)
          .accessibilityIdentifier("solo.create")
        Button("Отмена") { dismiss() }
      }.frame(maxWidth: 560).padding(.horizontal)
    }
    .textFieldStyle(.roundedBorder)
    .buttonStyle(HorizonTitleAction(pack: route.pack))
    .navigationTitle(options ? "Дополнительные настройки мира" : "Создание нового мира")
    .navigationBarTitleDisplayMode(.inline).navigationBarBackButtonHidden(true)
    .disabled(opening)
    .overlay { if opening { ProgressView() } }
    .fullScreenCover(item: $active, onDismiss: { dismiss() }) { world in
      LabNativeCopyCanvas(copy: world.game, pack: route.pack, exit: { active = nil })
        .ignoresSafeArea().interactiveDismissDisabled()
    }
  }

  private var basic: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Название мира")
      TextField("Название мира", text: $draft.name).accessibilityIdentifier("solo.name")
      if draft.name.unicodeScalars.count > 48 { Text("Не более 48 символов").foregroundStyle(.orange) }
      Button("Режим игры · \(draft.rules.mode.title)") {
        draft.rules.mode = draft.rules.mode == .building ? .gathering : .building
        if draft.rules.mode == .building { draft.rules.commands = false; draft.rules.bonus = false }
      }
      Text(draft.rules.mode == .building
           ? "Все доступные блоки можно ставить без ограничений."
           : "Разбивайте блоки, собирайте материалы и делайте доски из брёвен.")
        .font(.footnote).foregroundStyle(.secondary)
      Button("Дополнительные настройки мира…") { options = true }
        .accessibilityIdentifier("solo.options")
    }
  }

  private var advanced: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Сид для генерации мира")
      TextField("Число или текст", text: $draft.input)
        .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("solo.seed")
      Text("Оставьте пустым для случайного сида. Используется генератор Horizon 2.")
        .font(.footnote).foregroundStyle(.secondary)
      if draft.input.utf8.count > 4096 { Text("Слишком длинный сид").foregroundStyle(.orange) }
      Toggle("Генерировать строения", isOn: $draft.rules.structures)
      Button("Тип мира · \(draft.rules.flat ? "Плоский" : "Обычный")") { draft.rules.flat.toggle() }
      if !draft.rules.flat { Toggle("Пещеры", isOn: $draft.rules.caves) }
      Group {
        Toggle("Разрешить читы", isOn: $draft.rules.commands)
        Toggle("Бонусный сундук", isOn: $draft.rules.bonus)
      }.disabled(draft.rules.mode == .building)
      Text("В режиме сбора можно разрешить выдачу блоков. Разбейте бонусный сундук перед точкой появления, чтобы забрать материалы.")
        .font(.footnote).foregroundStyle(.secondary)
      Button("Готово") { options = false }
    }
  }

  @MainActor private func create() {
    guard !opening, active == nil else { return }
    opening = true
    let input = route, setup = draft
    Task {
      defer { opening = false }
      do {
        let session = try await Task.detached(priority: .userInitiated) {
          try input.createSolo(title: setup.name, seed: setup.input, rules: setup.rules)
        }.value
        active = ActiveWorld(game: session)
      } catch { problem = error.localizedDescription }
    }
  }
}
#endif
