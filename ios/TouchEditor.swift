import SwiftUI

struct TouchEditor: View {
    let profile: TouchProfile
    let text: String
    @Environment(\.dismiss) private var dismiss
    @State private var key = "jump"
    @State private var draft: TouchPlacement
    @State private var error = ""

    init(profile: TouchProfile, text: String) {
        self.profile = profile
        self.text = text
        _draft = State(initialValue: TouchPlacement("jump", in: text))
    }

    private let actions = [
        ("jump","Прыжок"), ("sneak","Приседание"), ("attack","Удар"),
        ("use","Использование"), ("drop","Выбросить"), ("inventory","Инвентарь"),
        ("pause","Пауза"), ("chat","Чат"), ("perspective","Вид камеры"),
        ("edit","Редактор"), ("debug","Отладка"), ("stick","Джойстик"), ("hotbar","Хотбар")
    ]

    var body: some View {
        HorizonPanel(title: profile.rawValue, subtitle: "", icon: "hand.tap",
                     section: "РАСКЛАДКА", showsBanner: false, close: { dismiss() }) {
            Card {
                PanelHeading(title: profile.rawValue, icon: "gamecontroller")
                Picker("Кнопка", selection: $key) {
                    ForEach(actions, id: \.0) { action in
                        Text(action.1 + (TouchPlacement(action.0, in: text).hidden ? " · скрыта" : "")).tag(action.0)
                    }
                }.pickerStyle(.menu)
                .onChange(of: key) { _, value in draft = TouchPlacement(value, in: text) }
                if key != "edit" && key != "hotbar" {
                    Toggle("На экране", isOn: Binding(get: { !draft.hidden }, set: { draft.hidden = !$0 }))
                }
                if key != "hotbar" { scale("Размер", $draft.size, 0.5...2.5) }
                if key != "hotbar" { scale("Непрозрачность", $draft.opacity, 0.2...1) }
                Toggle("Своя позиция", isOn: $draft.custom)
                if draft.custom {
                    scale("От левого края", $draft.x, 0...1)
                    scale("От верхнего края", $draft.y, 0...1)
                }
                Text("Сохрани кнопку перед выбором другой. В игре можно перетащить её через редактор HUD.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
                Button("Сохранить кнопку") {
                    do {
                        try draft.save(key, profile: profile, in: Resources.docs)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.buttonStyle(.borderedProminent)
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
        }
    }

    private func scale(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack {
            HStack {
                Text(label)
                Spacer()
                Text("\(Int((value.wrappedValue * 100).rounded())) %").monospacedDigit()
            }
            Slider(value: value, in: range, step: 0.01).accessibilityLabel(label)
        }
    }
}
