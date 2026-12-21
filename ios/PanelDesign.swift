import SwiftUI

enum PanelLook {
    static let canvas = Color(red:0.051,green:0.055,blue:0.075)
    static let stroke = Color.white.opacity(0.10)
    static let dim = Color(red:0.69,green:0.70,blue:0.76)
    static let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.24.14"
    private static let releaseChannel = (Bundle.main.object(forInfoDictionaryKey:"HorizonReleaseChannel") as? String)?.lowercased()
    static let isAlpha = releaseChannel == "alpha"
    static let isRelease = releaseChannel == "release"
    static let approvedReleaseNotes = Bundle.main.object(forInfoDictionaryKey:"HorizonReleaseNotesApproved") as? Bool ?? false
}

struct HorizonPanel<Content: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    let section: String
    var showsBanner: Bool
    var chapters: [PanelChapter]
    var switchesChapters: Bool
    var closeEnabled = true
    let assistantRequest: LauncherAssistantControlRequest?
    let assistantDidReveal: (LauncherAssistantControlRequest, Bool) -> Void
    let close: () -> Void
    @ViewBuilder var content: Content
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    @AppStorage("ambientStyle") private var ambientStyle: AmbientStyle = .fireflies
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.launcherEffectsActive) private var effectsActive

    init(title:String, subtitle:String, icon:String, section:String,
         closeEnabled:Bool = true, showsBanner:Bool = true, chapters:[PanelChapter] = [],
         switchesChapters:Bool = false,
         assistantRequest:LauncherAssistantControlRequest? = nil,
         assistantDidReveal:@escaping (LauncherAssistantControlRequest, Bool) -> Void = { _,_ in },
         close:@escaping () -> Void,
         @ViewBuilder content:() -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.section = section
        self.closeEnabled = closeEnabled
        self.showsBanner = showsBanner
        self.chapters = chapters
        self.switchesChapters = switchesChapters
        self.assistantRequest = assistantRequest
        self.assistantDidReveal = assistantDidReveal
        self.close = close
        self.content = content()
    }

    var body: some View {
        if look == .panorama {
            PanoramaWorkspace(title:title,subtitle:subtitle,chapters:chapters,
                              switchesChapters:switchesChapters,closeEnabled:closeEnabled,
                              assistantRequest:assistantRequest,assistantDidReveal:assistantDidReveal,close:close) {
                EmptyView()
            } content: {
                content
            }
        } else {
            classicPanel
        }
    }

    private var classicPanel: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                PixelTrack()
                Text(section)
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .tracking(1.7)
                    .foregroundStyle(PanelLook.dim)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(panel,in:RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(PixelPress())
                .accessibilityLabel("Закрыть")
                .disabled(!closeEnabled).assistantTarget(.close)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if showsBanner { header }
                        content
                    }
                    .frame(maxWidth: 650)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .modifier(LauncherAssistantRevealScroll(request:assistantRequest,reader:reader,onRevealed:assistantDidReveal))
            }
        }
        .background(PanelLook.canvas.ignoresSafeArea())
        .foregroundStyle(.white)
        .tint(green)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
                panel
                if let banner=Artwork.image("Valley") {
                    MovingPanorama(artwork: banner,strength:0.7)
                        .opacity(0.54)
                }
                AmbientParticles(style:ambientStyle,animate:effectsActive && !reduced,soft:true)
                LinearGradient(colors:[PanelLook.canvas.opacity(0.02),PanelLook.canvas.opacity(0.94)],
                               startPoint:.topTrailing,endPoint:.bottomLeading)
                VStack(alignment:.leading,spacing:7) {
                    Label("HORIZON PE",systemImage:icon)
                        .font(.system(.caption2,design:.monospaced).weight(.semibold))
                        .tracking(1.5).foregroundStyle(green)
                    Text(title).font(.system(.title,weight:.semibold)).accessibilityAddTraits(.isHeader)
                    Text(subtitle).font(.subheadline).foregroundStyle(PanelLook.dim)
                        .fixedSize(horizontal:false,vertical:true)
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
        }
        .frame(minHeight: 128)
        .pixelFrame(edge: green.opacity(0.34))
        .accessibilityElement(children: .combine)
    }
}

struct PanelHeading: View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    let title: String
    let icon: String
    var body: some View {
        Label(title, systemImage: icon)
            .font(look == .panorama ? .headline : .system(.headline, design: .monospaced).weight(.bold))
            .symbolRenderingMode(.hierarchical)
            .accessibilityAddTraits(.isHeader)
    }
}

struct PanelOption: View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    private var accent: Color { look == .panorama ? Lagoon.ice : green }
    let title: String
    let subtitle: String
    let icon: String
    let selected: Bool
    var compact = false
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:9) {
                Image(systemName:icon).foregroundStyle(accent)
                if !compact { Spacer(minLength:0) }
                if selected { Image(systemName:"checkmark.circle.fill").foregroundStyle(accent) }
            }.font(.subheadline.weight(.semibold))
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            if !subtitle.isEmpty {
                Text(subtitle).font(.caption).foregroundStyle(PanelLook.dim)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
        }
        .frame(maxWidth:.infinity,minHeight:compact ? 50 : 108,alignment:.topLeading)
        .padding(11)
        .modifier(ThemeTile(selected:selected,fill:selected ? green.opacity(0.13) : PanelLook.canvas.opacity(0.6),
                            edge:selected ? green.opacity(0.8) : PanelLook.stroke,radius:10))
        .contentShape(RoundedRectangle(cornerRadius:10))
        .accessibilityElement(children:.combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ReleaseNotesCard: View {
    @AppStorage(LauncherLook.key) private var look: LauncherLook = .panorama
    private var accent: Color { look == .panorama ? Lagoon.ice : green }
    var announcement: ReleaseAnnouncement? = nil
    @State private var expanded: Bool
    init(announcement: ReleaseAnnouncement? = nil, initiallyExpanded: Bool = false) {
        self.announcement = announcement
        _expanded = State(initialValue:initiallyExpanded)
    }
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var lines: [(String, String)] {
        if PanelLook.isRelease && PanelLook.approvedReleaseNotes {
            return [
                ("arrow.down.circle","При просмотре старых сообщений стрелка внизу справа возвращает к последним."),
                ("person.2","Приглашения в мир запускают общий доступ без ручного кода, если в сборке настроено подключение между сетями."),
                ("sparkles","Помощник понимает больше вариантов названий разделов и некоторые опечатки. Например, «Зайди в дополнение» открывает «Дополнения»."),
                ("list.number","В цепочках команд можно сказать «а затем» или «а потом». Запуск игры по-прежнему нужно подтвердить."),
                ("person.crop.circle","Если в цепочке команд вы говорите «мой ник», помощник уточнит, какой ник изменить — в игре или в чате."),
                ("bubble.left","Если Gemma вернула некорректный ответ, помощник предложит уточнить просьбу или выбрать локальный режим.")
            ]
        }
        switch PanelLook.version {
        case "0.24.14":
            return [
                ("arrow.up.left.and.arrow.down.right", "Чат раскрывается из центра. Полноэкранный режим скрывает лаунчер, размер окна меняется за нижний угол."),
                ("gyroscope", "Исправлено направление камеры при наклоне iPhone; добавлена инверсия по двум осям."),
                ("bubble.left.and.bubble.right", "Форма, цвет и админский перелив принадлежат автору сообщения. Для общего оформления нужно обновление сервера."),
                ("person.crop.square", "Загруженные аватарки в чате стали чётче."),
                ("shield", "Вкладки админ-панели всегда сверху; обновлено переключение обоев. Выдача префиксов из лаунчера требует обновления сервера."),
                ("shippingbox", "Доработаны установка из Modrinth, импорт модов из «Файлов» и обложки каталога Horizon."),
                ("keyboard.chevron.compact.down", "Клавиатуру при добавлении сервера можно убрать, не отправляя форму."),
                ("app.dashed", "Новая иконка Horizon PE."),
            ]
        case "0.22.2":
            return [
                ("square.grid.3x1.below.line.grid.1x2", "Новая витрина текстур, шейдеров и модов"),
                ("photo.on.rectangle.angled", "Обложки авторов в карточках, когда они доступны"),
                ("tray.and.arrow.down", "Компактный импорт и отдельная библиотека пакетов"),
            ]
        case "0.24.1" where PanelLook.approvedReleaseNotes:
            return [
                ("mountain.2", "Горизонтальная «Панорама» с классическим вертикальным видом на выбор."),
                ("person.crop.square", "Предпросмотр выбранного скина на главной."),
                ("photo.on.rectangle.angled", "Новые пейзажи, миниатюры и импорт своего фона."),
                ("hand.tap", "Карандаш снова запускает редактирование кнопок прямо в мире."),
                ("slider.horizontal.3", "Встроенные и свои кнопки можно двигать; чувствительность меняется в игровом редакторе."),
            ]
        case "0.24.0" where PanelLook.approvedReleaseNotes:
            return [
                ("mountain.2", "«Панорама»: полноэкранный фон и плавающая стеклянная навигация."),
                ("photo.on.rectangle.angled", "Выбор фона по превью и импорт своих картинок из «Файлов»."),
                ("hand.tap", "Настройки, каталог и редактор управления оформлены в одном стиле."),
                ("rectangle.2.swap", "Классический вид можно вернуть в настройках без потери данных."),
            ]
        case "0.23.3" where PanelLook.approvedReleaseNotes:
            return [
                ("square.grid.3x1.below.line.grid.1x2", "Возвращено оформление лаунчера 0.23.1."),
                ("hand.tap", "Доработано открытие редактора управления из игры."),
                ("arrow.up.left.and.arrow.down.right", "Увеличен предпросмотр раскладки в редакторе."),
            ]
        case "0.23.2" where PanelLook.approvedReleaseNotes:
            return [
                ("hand.tap", "Визуальный редактор кнопок доступен из лаунчера и меню паузы."),
                ("keyboard", "Добавляйте свои кнопки и назначайте им клавиши."),
                ("gamecontroller", "Отдельный пресет Bedrock и настройка сенсы прямо в игре."),
                ("square.grid.3x1.below.line.grid.1x2", "Улучшено расположение элементов лаунчера."),
                ("arrow.down.circle", "«Позже» скрывает окно обновления до следующего запуска."),
            ]
        case "0.23.1" where PanelLook.approvedReleaseNotes:
            return [
                ("square.grid.3x1.below.line.grid.1x2", "Обновлены меню и анимации лаунчера."),
                ("gamecontroller", "Чувствительность камеры, редактор кнопок и отдельный пресет «Блоки»."),
                ("tray.and.arrow.down", "Для запуска нужны проверенные ресурсы; посторонние файлы сохраняются при удалении пакета."),
                ("puzzlepiece", "Orbital Laser отображается в общем списке установленных дополнений."),
                ("arrow.down.circle", "Лаунчер сообщает об опубликованном обновлении и открывает пост в Telegram."),
            ]
        case "0.23.0" where PanelLook.approvedReleaseNotes:
            return [
                ("smallcircle.filled.circle", "Orbital Laser устанавливается из «Популярного» одним нажатием; пакет мода скачивается отдельно."),
                ("puzzlepiece", "Несовместимые пакеты больше не блокируют установку поддерживаемых модов."),
                ("tray.and.arrow.down", "В «Ресурсах» есть прогресс, отмена и удаление пакета без удаления миров."),
                ("memorychip", "Масштаб рендера, кэш звуков и бюджет памяти атласа текстур настраиваются отдельно."),
                ("speedometer", "Бенчмарк показывает FPS и время кадра во время пролёта в отдельном мире."),
                ("bubble.left", "Служебные ответы Orbital скрыты; обычный чат остаётся."),
            ]
        default:
            return [("hammer", "Список изменений появится после проверки сборки.")]
        }
    }
    private var summary: String {
        if PanelLook.isRelease && PanelLook.approvedReleaseNotes { return "Стрелка к последним сообщениям и правки помощника" }
        if PanelLook.version == "0.24.14" { return "Чат, админ-панель и дополнения" }
        if PanelLook.version == "0.22.2" { return "Новая витрина дополнений" }
        if PanelLook.version == "0.24.1" && PanelLook.approvedReleaseNotes { return "Горизонтальная Панорама и редактор в мире" }
        if PanelLook.version == "0.24.0" && PanelLook.approvedReleaseNotes { return "Панорама и свои фоны" }
        if PanelLook.version == "0.23.3" && PanelLook.approvedReleaseNotes { return "Доработка редактора управления" }
        if PanelLook.version == "0.23.2" && PanelLook.approvedReleaseNotes { return "Визуальный редактор и свои кнопки" }
        if PanelLook.version == "0.23.1" && PanelLook.approvedReleaseNotes { return "Новое меню и управление" }
        if PanelLook.version == "0.23.0" && PanelLook.approvedReleaseNotes {
            return "Orbital Laser, ресурсы и настройки"
        }
        return PanelLook.isAlpha ? "Предварительная сборка" : "Список изменений"
    }

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Button {
                withAnimation(reduced ? nil : .easeInOut(duration:0.22)) { expanded.toggle() }
            } label: {
                HStack(spacing:10) {
                    Image(systemName:"square.stack.3d.up.fill")
                        .foregroundStyle(accent)
                        .frame(width:34,height:34)
                        .background(accent.opacity(0.13),in:RoundedRectangle(cornerRadius:8))
                    VStack(alignment:.leading,spacing:3) {
                        ViewThatFits(in:.horizontal) {
                            HStack(spacing:6) { label; if PanelLook.isAlpha || PanelLook.isRelease { badge } }
                            VStack(alignment:.leading,spacing:4) { label; if PanelLook.isAlpha || PanelLook.isRelease { badge } }
                        }
                        Text(summary)
                            .font(.caption).foregroundStyle(PanelLook.dim)
                    }
                    Spacer(minLength:4)
                    Image(systemName:expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(PanelLook.dim)
                }
                .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PixelPress())
            .accessibilityIdentifier("release-notes")
            .accessibilityHint(expanded ? "Свернуть список изменений" : "Показать список изменений")
            if expanded {
                Divider()
                ForEach(lines.indices,id:\.self) { index in
                    Label(lines[index].1,systemImage:lines[index].0)
                        .font(.caption).foregroundStyle(PanelLook.dim)
                        .fixedSize(horizontal:false,vertical:true)
                }
                if let announcement {
                    Link(destination: announcement.postURL) {
                        Label("Обновление \(announcement.version) в Telegram", systemImage: "arrow.up.right.square")
                    }.font(.caption.weight(.semibold)).foregroundStyle(accent)
                }
            }
        }
        .padding(.horizontal,12).padding(.vertical,7)
        .pixelFrame(panel, edge: expanded ? green.opacity(0.52) : PanelLook.stroke)
        .accessibilityElement(children:.contain)
    }
    private var label: some View {
        Text("Что нового · \(PanelLook.version)").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
    }
    private var badge: some View {
        Text(PanelLook.isRelease ? "Релиз" : "Альфа-релиз")
            .font(.caption2.weight(.semibold)).lineLimit(1)
            .padding(.horizontal,6).padding(.vertical,3).foregroundStyle(accent)
            .background(accent.opacity(0.13),in:Capsule())
    }
}
