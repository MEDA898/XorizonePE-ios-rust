import SwiftUI

private struct HUDItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let x, y: Double
    let side: Double

    init(_ id: String, _ title: String, _ symbol: String, _ x: Double, _ y: Double, _ side: Double = 30) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.x = x
        self.y = y
        self.side = side
    }

    // Preview of the engine defaults on a 550 x 290 safe area. Automatic
    // anchors stay automatic in the file until the user actually drags.
    static let standard: [HUDItem] = [
        .init("jump","Прыжок","↑",0.965,0.935), .init("sneak","Присесть","↓",0.904,0.935),
        .init("attack","Удар","⚔",0.965,0.817), .init("use","Использовать","✛",0.904,0.817),
        .init("drop","Выбросить","◇",0.965,0.70), .init("pause","Пауза","Ⅱ",0.973,0.052,22),
        .init("chat","Чат","…",0.925,0.052,22), .init("perspective","Камера","◎",0.878,0.052,22),
        .init("edit","Редактор","✎",0.831,0.052,22), .init("debug","Отладка","F3",0.784,0.052,22),
        .init("orbital_wheel","Orbital · R","R",0.737,0.052,22),
        .init("inventory","Инвентарь","▦",0.693,0.962,22),
        .init("hotbar","Хотбар","▢ ▢ ▢ ▢ ▢ ▢ ▢ ▢ ▢",0.5,0.962,22),
        .init("stick","Джойстик","■",0.083,0.842,52)
    ]
}

struct TouchEditor: View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @Environment(\.assistantInLauncher) private var editingInLauncher
    let previewSpeed: (Double) -> Void
    let finish: (Bool) -> Void
    @State private var drafts: [TouchProfile: HUDDraft] = [:]
    @State private var profile: TouchProfile = .horizon
    @State private var speed = 100.0
    @State private var selected = "jump"
    @State private var editing: HUDKey?
    @State private var failure: String?
    @State private var confirmingRemoval = false

    init(previewSpeed: @escaping (Double) -> Void = { _ in }, finish: @escaping (Bool) -> Void) {
        self.previewSpeed = previewSpeed
        self.finish = finish
    }

    private var items: [HUDItem] {
        HUDItem.standard + (drafts[profile]?.keys ?? []).map {
            HUDItem($0.id, "\($0.display) · \($0.key)", $0.display, 0.5, 0.5)
        }
    }
    private var placement: Binding<TouchPlacement> {
        Binding(get: { drafts[profile]?[selected] ?? TouchPlacement(selected, in: "") },
                set: { drafts[profile]?[selected] = $0 })
    }
    private var selectedKey: HUDKey? { drafts[profile]?.keys.first { $0.id == selected } }

    var body: some View {
        VStack(spacing: 6) {
            editorHeader
                .background { if look == .panorama { Frost(radius:18) } }
            profileSelector
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Button("+ Новая кнопка") { editing = HUDKey() }
                    Button("− Сенса") { adjust(false) }
                    Text(speed.formatted(.number.precision(.significantDigits(1...8))) + " %").monospacedDigit()
                    Button("+ Сенса") { adjust(true) }
                }.launcherAction(look)
            }
            GeometryReader { geo in
                // Give the editor all remaining safe-area space. Keep the
                // inspector beside the canvas on wide screens so it doesn't
                // consume the height available for editing.
                let wide = geo.size.width >= 590 && geo.size.width > geo.size.height * 1.35
                if wide {
                    HStack(alignment: .top, spacing: 8) {
                        canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                        ScrollView { inspector(stacked: true) }
                            .frame(width: min(215, geo.size.width * 0.30))
                    }
                } else {
                    VStack(spacing: 6) {
                        canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                        inspector(stacked: geo.size.width < 345)
                    }
                }
            }
        }
        .padding(8).font(.subheadline.weight(.semibold))
        .background {
            if look == .panorama { ScenicPanel() }
            else { PanelLook.canvas.ignoresSafeArea() }
        }.preferredColorScheme(.dark).tint(look == .panorama ? Lagoon.ice : green)
        .interactiveDismissDisabled()
        .onAppear { if drafts.isEmpty { load() } }
        .sheet(item: $editing) { button in
            KeyPicker(button: button) { value in
                drafts[profile]?.put(value)
                selected = value.id
                editing = nil
            }.modifier(LauncherAssistantLayer(visible:editingInLauncher))
        }
        .alert("Не удалось сохранить или прочитать HUD", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        .confirmationDialog("Удалить кнопку?", isPresented: $confirmingRemoval) {
            Button("Удалить", role:.destructive) {
                drafts[profile]?.keys.removeAll { $0.id == selected }
                drafts[profile]?.keysChanged = true
                selected = "jump"
            }
        }
    }

    private var editorHeader: some View {
        HStack(spacing: 8) {
            Button("Отмена") { finish(false) }
                .frame(minHeight: 44)
            Spacer(minLength: 0)
            Text("Редактор")
                .font(.headline)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button("Применить", action: apply)
                .launcherAction(look,primary:true)
                .frame(minHeight: 44)
                .disabled(drafts.count != TouchProfile.allCases.count)
        }
    }

    private var profileSelector: some View {
        HStack(spacing: 6) {
            ForEach(TouchProfile.allCases, id: \.self) { option in
                profileButton(option)
            }
        }
        .background { if look == .panorama { Frost(radius:18) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Раскладка управления")
    }

    private func profileButton(_ option: TouchProfile) -> some View {
        let active = profile == option
        let fill: Color = active ? green : panel
        let ink: Color = active ? PanelLook.canvas : .white
        return Button {
            guard profile != option else { return }
            profile = option
            selected = "jump"
        } label: {
            Text(option.rawValue)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(look == .panorama ? Color.white : ink)
                .modifier(ThemeTile(selected:active, fill:fill, edge:.clear, radius:8))
                .contentShape(Rectangle())
        }
        .buttonStyle(ChoicePress())
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var canvas: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                if look == .panorama {
                    HUDGlassGrid()
                } else { Color(red:0.10, green:0.19, blue:0.22) }
                Text("+").foregroundStyle(.white.opacity(0.6))
                    .accessibilityHidden(true)
                if size.width > 0 && size.height > 0 {
                    ForEach(items) { item in tile(item, size) }
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "hud")
            .clipped()
            .overlay(Rectangle().strokeBorder(look == .panorama ? Lagoon.edge : PanelLook.stroke).allowsHitTesting(false))
        }
    }

    private func inspector(stacked: Bool) -> some View {
        VStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Picker("Кнопка", selection: $selected) {
                        ForEach(items) { item in
                            Text(item.title + ((drafts[profile]?[item.id].hidden ?? false) ? " · скрыта" : "")).tag(item.id)
                        }
                    }.pickerStyle(.menu)
                    if selected != "edit" && selected != "hotbar" {
                        Button(placement.wrappedValue.hidden ? "Показать" : "Скрыть") {
                            placement.wrappedValue.hidden.toggle()
                        }
                    }
                    if let key = selectedKey {
                        Button("Изменить") { editing = key }
                        Button("Удалить", role:.destructive) { confirmingRemoval = true }
                    } else {
                        Button("Автопозиция") { placement.wrappedValue.custom = false }
                    }
                }.launcherAction(look)
            }
            if selected != "hotbar" {
                let layout = stacked ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    HStack {
                        Label("\(Int((placement.wrappedValue.size * 100).rounded()))%",systemImage:"arrow.up.left.and.arrow.down.right")
                        Slider(value: placement.size, in: 0.5...2.5, step:0.05).accessibilityLabel("Размер")
                    }
                    HStack {
                        Label("\(Int((placement.wrappedValue.opacity * 100).rounded()))%",systemImage:"circle.lefthalf.filled")
                        Slider(value: placement.opacity, in: 0.2...1, step:0.05).accessibilityLabel("Непрозрачность")
                    }
                }.font(.caption.monospacedDigit())
            }
        }
        .background { if look == .panorama { Frost(radius:16) } }
    }

    private func moveTile(_ id: String, from placement: TouchPlacement, to point: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0, var draft = drafts[profile] else { return }
        var moved = placement
        moved.custom = true
        let normalizedX = Double(point.x / size.width)
        let normalizedY = Double(point.y / size.height)
        moved.x = min(1.0, max(0.0, normalizedX))
        moved.y = min(1.0, max(0.0, normalizedY))
        draft[id] = moved
        drafts[profile] = draft
        selected = id
    }

    private func tileDrag(_ id: String, placement: TouchPlacement, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("hud"))
            .onChanged { event in
                moveTile(id, from: placement, to: event.location, in: size)
            }
    }

    private func tile(_ item: HUDItem, _ size: CGSize) -> some View {
        let p = drafts[profile]?[item.id] ?? TouchPlacement(item.id, in: "")
        // A portrait canvas can be taller than the original game viewport.
        // Scale icons by both axes so the compact top row stays usable;
        // positions and drag coordinates still use the full canvas.
        let iconScale = min(size.width / 550, size.height / 290)
        let h = min(size.height, max(1, CGFloat(item.side * p.size) * iconScale))
        let w = item.id == "hotbar" ? size.width * 182 / 550 : min(size.width, h)
        let x: CGFloat = CGFloat(p.custom ? p.x : item.x) * size.width
        let y: CGFloat = CGFloat(p.custom ? p.y : item.y) * size.height
        let centerX: CGFloat = min(size.width - w / 2.0, max(w / 2.0, x))
        let centerY: CGFloat = min(size.height - h / 2.0, max(h / 2.0, y))
        let light = profile == .bedrock
        let active = selected == item.id
        let foreground: Color = light ? .black : .white
        let background: Color = light ? Color.white.opacity(0.75) : Color.black.opacity(0.7)
        let border: Color = active ? .yellow : .gray
        let borderWidth: CGFloat = active ? 2 : 1
        let depth: Double = active ? 2 : (item.id == "stick" ? 0.1 : 1)
        let label = Text(item.symbol)
            .font(.system(size: h * 0.58, weight: .bold, design: .monospaced))
            .lineLimit(1)
            .minimumScaleFactor(0.2)
            .foregroundStyle(foreground)
        let face = label.frame(width: w, height: h)
            .background(background)
            .opacity(p.hidden ? 0.22 : p.opacity)
            .overlay(Rectangle().stroke(border, lineWidth: borderWidth))
            .contentShape(Rectangle())
        return face.accessibilityLabel(item.title)
            .onTapGesture { selected = item.id }
            .gesture(tileDrag(item.id, placement: p, size: size))
            .position(x: centerX, y: centerY)
            .zIndex(depth)
    }

    private func load() {
        let defaults = UserDefaults.standard
        profile = TouchProfile(rawValue: defaults.string(forKey:"peTouchProfile") ?? "") ?? .horizon
        let saved = defaults.double(forKey:"peSwipeSpeed")
        speed = TouchProfile.validSpeed(saved) ? saved : 100
        do {
            for preset in TouchProfile.allCases { drafts[preset] = try HUDDraft(preset, in: Resources.docs) }
        } catch { failure = error.localizedDescription }
    }

    private func adjust(_ up: Bool) {
        let step = max(5, (speed * 0.05).rounded())
        let next = up ? speed + step : speed > step ? speed - step : speed / 2
        guard TouchProfile.validSpeed(next) else { return }
        speed = next
        previewSpeed(next)
    }

    private func apply() {
        do {
            try HUDDraft.apply(drafts, selected: profile, speed: speed, in: Resources.docs)
            UserDefaults.standard.set(profile.rawValue, forKey: "peTouchProfile")
            UserDefaults.standard.set(speed, forKey: "peSwipeSpeed")
            finish(true)
        } catch { failure = error.localizedDescription }
    }
}

private struct KeyPicker: View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo:.body) private var keyWidth: CGFloat = 46
    @State var button: HUDKey
    let done: (HUDKey) -> Void
    init(button: HUDKey, done: @escaping (HUDKey) -> Void) {
        _button = State(initialValue: button)
        self.done = done
    }

    @Environment(\.dynamicTypeSize) private var type
    @FocusState private var naming: Bool

    var body: some View {
        if look == .panorama {
            GeometryReader { geo in
                let sizes = LauncherLayout(size:geo.size,accessible:type.isAccessibilitySize)
                let layout = sizes.split ? AnyLayout(HStackLayout(alignment:.top,spacing:14))
                                         : AnyLayout(VStackLayout(alignment:.leading,spacing:12))
                ScrollView {
                    layout {
                        keyDetails.frame(width:sizes.split ? sizes.railWidth : nil)
                        VStack(spacing:6) {
                            ForEach(HUDKey.rows.indices,id:\.self) { index in
                                LazyVGrid(columns:[GridItem(.adaptive(minimum:max(44,keyWidth)),spacing:5)],spacing:5) {
                                    ForEach(HUDKey.rows[index],id:\.self) { key in
                                        Button { button.key = key } label: {
                                            Text(key).font(.body.monospaced().bold())
                                                .lineLimit(1).minimumScaleFactor(0.7)
                                                .frame(maxWidth:.infinity,minHeight:44)
                                                .modifier(ThemeTile(selected:key == button.key,fill:panel,edge:.clear,radius:10))
                                        }.buttonStyle(FloatPress())
                                            .accessibilityAddTraits(key == button.key ? .isSelected : [])
                                    }
                                }
                            }
                        }
                    }.padding(12)
                }
                .scrollDismissesKeyboard(.immediately)
            }
            .background { ScenicPanel() }
            .preferredColorScheme(.dark).tint(Lagoon.ice)
            .presentationCompactAdaptation(.fullScreenCover)
        } else {
            classic
        }
    }

    private var keyDetails: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Клавиша и подпись").font(.headline)
            Text(button.key).font(.largeTitle.bold().monospaced())
                .foregroundStyle(Lagoon.ice).frame(maxWidth:.infinity,minHeight:54)
                .background(Frost(radius:14))
            TextField("Значок или надпись", text:$button.label)
                .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                .focused($naming).submitLabel(.done).onSubmit { naming = false }
                .onChange(of:button.label) { _, text in
                    button.label = String(text.filter { !$0.isWhitespace && !$0.isNewline }.prefix(5))
                }
            Text("До 5 знаков").font(.caption).foregroundStyle(PanelLook.dim)
            Button { done(button) } label: {
                Text("Готово").frame(maxWidth:.infinity,minHeight:34)
            }.launcherAction(.panorama,primary:true)
            Button { dismiss() } label: {
                Text("Отмена").frame(maxWidth:.infinity,minHeight:44)
            }
        }.padding(12).background(Frost())
    }

    private var classic: some View {
        VStack {
            HStack {
                Button("Отмена") { dismiss() }
                Spacer()
                Text(button.key).font(.title.monospaced())
                Spacer()
                Button("Готово") { done(button) }.buttonStyle(.borderedProminent)
            }
            TextField("Значок или надпись до 5 знаков", text: $button.label)
                .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                .onChange(of:button.label) { _, text in
                    button.label = String(text.filter { !$0.isWhitespace && !$0.isNewline }.prefix(5))
                }
            ScrollView {
                ForEach(HUDKey.rows.indices, id:\.self) { index in
                    HStack(spacing: 3) {
                        ForEach(HUDKey.rows[index], id:\.self) { key in
                            Button { button.key = key } label: {
                                Text(key).frame(maxWidth:.infinity, minHeight:44)
                                    .background(key == button.key ? green : panel)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }.padding(12).preferredColorScheme(.dark)
    }
}

private struct HUDGlassGrid: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: CGFloat(0), through: size.width, by: 24) {
                lines.move(to: CGPoint(x:x,y:0))
                lines.addLine(to: CGPoint(x:x,y:size.height))
            }
            for y in stride(from: CGFloat(0), through: size.height, by: 24) {
                lines.move(to: CGPoint(x:0,y:y))
                lines.addLine(to: CGPoint(x:size.width,y:y))
            }
            context.stroke(lines, with:.color(.white.opacity(0.085)), lineWidth:0.6)
        }
        .background(Lagoon.night.opacity(0.56))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
