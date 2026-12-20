#if HPE_NATIVE_LEGACY || HPE_LEGACY_NATIVE_COPY
import AVFoundation
import CoreMotion
import MetalKit
import SwiftUI
import UniformTypeIdentifiers
import simd

#if HPE_LEGACY_NATIVE_COPY
/// Opt-in proof: explicit folder + real metadata, never "Create World".
struct LabNativeCopyEntry: View {
  let pack: LabResourcePack?
  @State private var choosing=false
  @State private var selected: URL?
  @State private var seed=""
  @State private var x=""
  @State private var y=""
  @State private var z=""
  @State private var issue: String?
  @State private var listIssue: String?
  @State private var working: Task<Void,Never>?
  @State private var entries=[LabNativeCopyLibrary.Entry]()
  @State private var destination: Destination?

  private struct Destination: Identifiable {
    let id=UUID()
    let copy: LabNativeCopy
  }

  var body: some View {
    Form {
      Section("Импорт копии Java 1.12.2") {
        Button("Выбрать папку копии") { choosing=true }.disabled(working != nil)
        if let selected { Text(selected.lastPathComponent).foregroundStyle(.secondary) }
        Text("Импорт сохраняет в приложении level.dat и до четырёх нужных файлов региона вокруг старта, не более 64 МБ. Остальной мир не копируется. Исходная папка не меняется.")
          .font(.footnote)
      }
      Section("Данные из выбранного мира") {
        TextField("Сид",text:$seed).keyboardType(.numbersAndPunctuation)
        TextField("Стартовая координата X",text:$x).keyboardType(.numbersAndPunctuation)
        TextField("Стартовая координата Y",text:$y).keyboardType(.numbersAndPunctuation)
        TextField("Стартовая координата Z",text:$z).keyboardType(.numbersAndPunctuation)
        Button("Импортировать участок и открыть",action:stage)
          .disabled(selected == nil || working != nil || destination != nil)
          .accessibilityIdentifier("lab.native-open")
      }
      .disabled(working != nil)
      Section("Локальные копии") {
        if let listIssue { Text(listIssue).foregroundStyle(.orange) }
        if entries.isEmpty && listIssue == nil {
          Text("Пока нет локальных копий.").foregroundStyle(.secondary)
        }
        ForEach(entries) { entry in
          Button(entry.name) { reopen(entry.id) }
            .disabled(working != nil || destination != nil)
            .accessibilityIdentifier("lab.native-reopen."+entry.id.uuidString)
        }
        Text("Открывается тот же участок с сохранёнными изменениями блоков. Точка входа берётся из импорта; позиция выхода пока не сохраняется.")
          .font(.footnote)
      }
      if working != nil { ProgressView("Подготовка копии…") }
      if let issue { Text(issue).foregroundStyle(.orange) }
    }
    .navigationTitle("Внутренний запуск копии")
    .navigationBarTitleDisplayMode(.inline)
    .task { await reload() }
    .onDisappear { working?.cancel() }
    .fileImporter(isPresented:$choosing,allowedContentTypes:[.folder]) { result in
      do { selected=try result.get();issue=nil }
      catch { issue=error.localizedDescription }
    }
    .fullScreenCover(item:$destination) { entry in
      LabNativeCopyCanvas(copy:entry.copy,pack:pack) { destination=nil }
        .ignoresSafeArea().interactiveDismissDisabled()
    }
  }

  @MainActor private func reload() async {
    do { entries=try await LabNativeCopyLibrary.shared.entries();listIssue=nil }
    catch { listIssue=error.localizedDescription }
  }

  @MainActor private func stage() {
    guard let selected,working == nil,destination == nil else { return }
    func trim(_ value:String) -> String { value.trimmingCharacters(in:.whitespacesAndNewlines) }
    guard let parsed=Int64(trim(seed)),let px=Double(trim(x)),let py=Double(trim(y)),
          let pz=Double(trim(z)),px.isFinite,py.isFinite,pz.isFinite else {
      issue="Введи целочисленный сид и три числовые координаты."
      return
    }
    perform {
      let entry=try await LabNativeCopyLibrary.shared.stage(selected:selected,seed:parsed,
                                                           spawn:.init(x:px,y:py,z:pz))
      return try await LabNativeCopyLibrary.shared.reopen(entry.id)
    }
  }

  @MainActor private func reopen(_ id:UUID) {
    guard working == nil,destination == nil else { return }
    perform { try await LabNativeCopyLibrary.shared.reopen(id) }
  }

  @MainActor private func perform(_ operation:@escaping () async throws -> LabNativeCopy) {
    issue=nil
    working=Task { @MainActor in
      defer { working=nil }
      do {
        let copy=try await operation()
        await reload()
        if Task.isCancelled { copy.close();return }
        destination=Destination(copy:copy)
      } catch is CancellationError {
        // If a fully staged snapshot already committed, keep it in the library.
      } catch {
        await reload()
        if !Task.isCancelled { issue=error.localizedDescription }
      }
    }
  }
}

#endif

struct LabNativeCopyCanvas: UIViewControllerRepresentable {
  let copy: LabNativeCopy
  let pack: LabResourcePack?
  let exit: () -> Void
  func makeUIViewController(context: Context) -> LabNativeCopyController {
    LabNativeCopyController(copy:copy,pack:pack,exit:exit)
  }
  func updateUIViewController(_ controller: LabNativeCopyController,context:Context) {}
}

final class LabNativeCopyController: UIViewController {
  private let copy: LabNativeCopy
  private let pack: LabResourcePack?
  private let exit: () -> Void
  private var renderer: LabNativeCopyRenderer?
  private weak var canvas: MTKView?
  private let settings=LabSettings(defaults:.standard,documents:.documentsDirectory,
                                   maximumFPS:UIScreen.main.maximumFramesPerSecond)
  private var status: UILabel?
  private let debugLabel = UILabel()
  private var debugTimer: Timer?
  private let blockButton = UIButton(type: .system)
  private let hotbar = UIStackView()
  private var hotkeys = [UIButton]()
  private var icons = [UInt16: UIImage]()
  private var left=false
  private var controls: [(UIView,TouchPlacement,CGPoint,CGFloat)] = []
  private let thumb = UIView()
  private let crosshair = UIImageView(image:UIImage(systemName:"plus"))
  private var movement = SIMD2<Double>.zero
  private let motion = CMMotionManager()
  private lazy var gyro = settings.gyro
  private var motionGeneration: UInt64 = 0

  init(copy:LabNativeCopy,pack:LabResourcePack?,exit:@escaping () -> Void) {
    self.copy=copy;self.pack=pack;self.exit=exit
    super.init(nibName:nil,bundle:nil)
  }
  required init?(coder:NSCoder){ nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    if let device=MTLCreateSystemDefaultDevice() {
      let canvas=MTKView(frame:view.bounds,device:device)
      canvas.autoresizingMask=[.flexibleWidth,.flexibleHeight]
      canvas.colorPixelFormat = .bgra8Unorm
      canvas.depthStencilPixelFormat = .depth32Float
      canvas.clearColor=settings.sky
        ? MTLClearColor(red:0.55,green:0.78,blue:0.94,alpha:1)
        : MTLClearColor(red:0.14,green:0.16,blue:0.2,alpha:1)
      canvas.preferredFramesPerSecond=settings.fps
      canvas.autoResizeDrawable=false
      self.canvas=canvas
      view.addSubview(canvas)
      do {
        let renderer=try LabNativeCopyRenderer(view:canvas,copy:copy,pack:pack,settings:settings) { [weak self] text in
          DispatchQueue.main.async { self?.show(text) }
        }
        renderer.edited = { [weak self] in
          DispatchQueue.main.async { self?.refreshHotbar() }
        }
        self.renderer=renderer
        canvas.delegate=renderer
        installInputs(on:canvas)
      } catch { show(error.localizedDescription) }
    } else { show("Metal на этом устройстве недоступен.") }

    let save=UIButton(type:.system)
    save.setTitle("Сохранить",for:.normal)
    save.addAction(UIAction { [weak self] _ in self?.save() },for:.touchUpInside)
    let back=UIButton(type:.system)
    back.setTitle(copy.worldSeed == nil ? "Закрыть" : "Сохранить и выйти",for:.normal)
    back.addAction(UIAction { [weak self] _ in self?.leave() },for:.touchUpInside)
    let debug = UIButton(type: .system)
    debug.setTitle("F3", for: .normal)
    debug.addAction(UIAction { [weak self] _ in self?.toggleDebug() }, for: .touchUpInside)
    configurePalette()
    let bar=UIStackView(arrangedSubviews:[back,save,debug,blockButton])
    debugLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
    debugLabel.numberOfLines = 0
    debugLabel.isHidden = true
    debugLabel.textColor = .white
    debugLabel.backgroundColor = UIColor.black.withAlphaComponent(0.65)
    debugLabel.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(debugLabel)
    bar.spacing=9
    bar.backgroundColor=UIColor.black.withAlphaComponent(0.82)
    bar.translatesAutoresizingMaskIntoConstraints=false
    view.addSubview(bar)
    NSLayoutConstraint.activate([
      bar.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor),
      bar.leadingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.leadingAnchor),
      bar.heightAnchor.constraint(greaterThanOrEqualToConstant:44),
      bar.trailingAnchor.constraint(lessThanOrEqualTo:view.safeAreaLayoutGuide.trailingAnchor),
      debugLabel.topAnchor.constraint(equalTo:bar.bottomAnchor,constant:4),
      debugLabel.leadingAnchor.constraint(equalTo:bar.leadingAnchor),
      debugLabel.trailingAnchor.constraint(lessThanOrEqualTo:view.safeAreaLayoutGuide.trailingAnchor)
    ])
  }

  private func inventoryChoices() -> [UIMenuElement] {
    let bag = copy.inventory
    var choices = [UIMenuElement]()
    let labels = Dictionary(uniqueKeysWithValues: (pack?.availableStates ?? []).map { ($0.wire, $0.title) })
    for wire in bag.keys.sorted() {
      let title = labels[wire] ?? "Блок \(wire >> 4) / \(wire & 15)"
      let row = UIAction(title: "\(title) × \(bag[wire] ?? 0)", image: icon(for: wire),
                         attributes: labels[wire] == nil ? .disabled : [],
                         state: copy.held == wire ? .on : .off) { [weak self] _ in
        self?.copy.held = wire
        self?.refreshHotbar()
      }
      choices.append(row)
    }
    if choices.isEmpty {
      choices.append(UIAction(title: "Пока нет материалов", attributes: .disabled) { _ in })
    }
    let recipes: [(UInt16,Int,UInt16,String)] = [
      (17 << 4, 1, 5 << 4, "4 доски из бревна"),
      (12 << 4, 4, 24 << 4, "Песчаник из 4 блоков песка"),
      (5 << 4, 4, 58 << 4, "Верстак из 4 досок")
    ]
    for (source, count, target, label) in recipes where labels[target] != nil {
      let canCraft = bag[source, default: 0] >= count
      choices.append(UIAction(title: label, attributes: canCraft ? [] : .disabled) { [weak self] _ in
        guard let self else { return }
        if self.copy.craft(target) { self.refreshHotbar() }
      })
    }
    if copy.commands {
      choices.append(UIAction(title: "Выдать 16 выбранных блоков") { [weak self] _ in
        guard let self else { return }
        if self.copy.grantSelected() { self.refreshHotbar() }
      })
    }
    return choices
  }

  private func configurePalette() {
    let options = pack?.availableStates ?? [(wire: UInt16(5 << 4), title: "Доски")]
    if !options.contains(where: { $0.wire == copy.held }), let first = options.first { copy.held = first.wire }
    blockButton.setTitle("Блоки",for:.normal)
    blockButton.showsMenuAsPrimaryAction = true
    let groups = Dictionary(grouping: options, by: { $0.wire >> 4 })
    let rows = groups.keys.sorted().compactMap { key -> UIMenuElement? in
      guard let entries = groups[key], let first = entries.first else { return nil }
      let actions = entries.map { entry in
        UIAction(title: entry.title) { [weak self] _ in
          self?.copy.held = entry.wire
          self?.refreshHotbar()
        }
      }
      if actions.count == 1 { return actions[0] }
      return UIMenu(title: first.title.components(separatedBy: " [")[0], children: actions)
    }
    if copy.limited {
      let bag = UIDeferredMenuElement.uncached { [weak self] completion in
        completion(self?.inventoryChoices() ?? [])
      }
      var entries: [UIMenuElement] = [bag]
      if copy.commands { entries.append(UIMenu(title: "Выбор для выдачи", children: rows)) }
      blockButton.menu = UIMenu(children: entries)
    } else {
      blockButton.menu = UIMenu(children: rows)
    }
    blockButton.accessibilityHint = "Назначить блок выбранной ячейке"
    let placement = TouchPlacement("hotbar", in: settings.controls)
    hotbar.axis = .horizontal
    hotbar.distribution = .fillEqually
    hotbar.spacing = 2
    hotbar.isHidden = !settings.showTouchHUD
    hotbar.alpha = CGFloat(placement.opacity)
    for index in 0..<9 {
      let key = UIButton(type: .custom)
      key.accessibilityIdentifier = "solo.slot.\(index + 1)"
      key.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
      key.backgroundColor = UIColor.black.withAlphaComponent(0.65)
      key.layer.cornerRadius = 5
      key.clipsToBounds = true
      key.imageView?.layer.magnificationFilter = .nearest
      key.imageView?.contentMode = .scaleAspectFit
      key.addAction(UIAction { [weak self] _ in
        self?.copy.selectSlot(index)
        self?.refreshHotbar()
      }, for: .touchUpInside)
      hotkeys.append(key)
      hotbar.addArrangedSubview(key)
    }
    view.addSubview(hotbar)
    refreshHotbar()
  }

  private func icon(for wire: UInt16) -> UIImage? {
    if let hit = icons[wire] { return hit }
    guard let pack else { return nil }
    let slice: Int
    if let entry = pack.states.first(where: { $0.wire == wire }) {
      slice = Int(entry.record[3]) // +Y
    } else {
      slice = 1 + 6 * Int(wire >> 4) + 2
    }
    guard slice > 0, slice < pack.layers else { return nil }
    let bytes = pack.side * pack.side * 4
    let rgba = pack.pixels.subdata(in: (slice * bytes)..<((slice + 1) * bytes))
    guard let source = CGDataProvider(data: rgba as CFData),
          let cg = CGImage(width: pack.side, height: pack.side, bitsPerComponent: 8,
                           bitsPerPixel: 32, bytesPerRow: pack.side * 4,
                           space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                           provider: source, decode: nil, shouldInterpolate: false,
                           intent: .defaultIntent) else { return nil }
    let image = UIImage(cgImage: cg).withRenderingMode(.alwaysOriginal)
    if icons.count >= 36 { icons.removeAll(keepingCapacity: true) }
    icons[wire] = image
    return image
  }

  private func refreshHotbar() {
    let bar = copy.quickbar
    let bag = copy.inventory
    if copy.limited {
      let count = bag[bar.slots[bar.selected], default: 0]
      blockButton.setTitle("Рюкзак · \(count)", for: .normal)
    }
    let options = pack?.availableStates ?? []
    for (i, key) in hotkeys.enumerated() {
      let wire = bar.slots[i]
      let title = options.first(where: { $0.wire == wire })?.title ?? "Блок \(wire >> 4)"
      let selected = i == bar.selected
      let image = icon(for: wire)
      key.setImage(image, for: .normal)
      key.setTitle(image == nil ? "\(wire >> 4)" : nil, for: .normal)
      key.alpha = copy.limited && bag[wire, default: 0] == 0 ? 0.55 : 1
      key.layer.borderWidth = selected ? 3 : 1
      key.layer.borderColor = (selected ? UIColor.systemYellow : UIColor.lightGray).cgColor
      key.accessibilityLabel = "\(i + 1). \(title)"
      key.accessibilityTraits = selected ? [.button, .selected] : [.button]
      if selected { blockButton.accessibilityValue = title }
    }
  }

  private func toggleDebug() {
    debugLabel.isHidden.toggle()
    debugTimer?.invalidate()
    if !debugLabel.isHidden {
      updateDebug()
      debugTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
        DispatchQueue.main.async { self?.updateDebug() }
      }
    }
  }

  private func updateDebug() {
    guard let p = try? copy.camera().position else { return }
    let x = Int(floor(p.x / 16)), z = Int(floor(p.z / 16))
    let xyz = String(format: "XYZ %.2f  %.2f  %.2f", p.x,p.y,p.z)
    debugLabel.text = " Horizon 1.12.2  •  \(renderer?.fps ?? 0) FPS \n \(xyz) \n Чанк \(x), \(z)  •  \(copy.residentCount) загружено \n Блок \(copy.held >> 4) / \(copy.held & 15) "
  }

  private func installInputs(on canvas:MTKView) {
    canvas.isMultipleTouchEnabled=true
    let pan=UIPanGestureRecognizer(target:self,action:#selector(look(_:)))
    pan.maximumNumberOfTouches=1
    canvas.addGestureRecognizer(pan)
    crosshair.tintColor = .white
    crosshair.isUserInteractionEnabled=false
    crosshair.accessibilityElementsHidden=true
    view.addSubview(crosshair)

    let stick=UIView()
    stick.accessibilityLabel="Движение"
    let drive=UIPanGestureRecognizer(target:self,action:#selector(drive(_:)))
    drive.maximumNumberOfTouches=1
    stick.addGestureRecognizer(drive)
    thumb.backgroundColor = .white
    thumb.isUserInteractionEnabled=false
    stick.addSubview(thumb)
    addControl(stick,name:"stick",x:0.15,y:0.70,side:100)
    addButton("jump","arrow.up","Прыжок",0.92,0.40) { [weak self] in
      guard let self else { return }
      self.submitInput(movement:self.movement,look:.zero,jump:true)
    }
    addButton("attack","minus","Сломать блок",0.80,0.71) { [weak self] in
      guard let self else { return }
      self.submitInput(movement:self.movement,look:.zero,jump:false,edit:.mine)
    }
    addButton("use","plus","Поставить выбранный блок",0.92,0.71) { [weak self] in
      guard let self else { return }
      self.submitInput(movement:self.movement,look:.zero,jump:false,edit:.place(id:self.copy.held >> 4,metadata:UInt8(self.copy.held & 15)))
    }
  }

  private func addControl(_ control:UIView,name:String,x:CGFloat,y:CGFloat,side:CGFloat) {
    let placement=TouchPlacement(name,in:settings.controls)
    control.backgroundColor=UIColor.black.withAlphaComponent(0.58)
    control.alpha=placement.opacity
    control.isHidden = !settings.showTouchHUD || placement.hidden
    control.accessibilityIdentifier="lab.native." + name
    controls.append((control,placement,CGPoint(x:x,y:y),side))
    view.addSubview(control)
  }

  private func addButton(_ name:String,_ symbol:String,_ title:String,_ x:CGFloat,_ y:CGFloat,
                         action:@escaping () -> Void) {
    let button=UIButton(type:.system)
    button.tintColor = .white
    button.setImage(UIImage(systemName:symbol),for:.normal)
    button.accessibilityLabel=title
    button.addAction(UIAction { _ in action() },for:.touchDown)
    addControl(button,name:name,x:x,y:y,side:54)
  }

  @objc private func look(_ pan:UIPanGestureRecognizer) {
    guard let canvas else { return }
    let raw=pan.translation(in:canvas)
    pan.setTranslation(.zero,in:canvas)
    guard pan.state == .began || pan.state == .changed || pan.state == .ended else { return }
    let delta=SIMD2<Double>(Double(raw.x),-Double(raw.y)) * (0.004 * Double(settings.sensitivity))
    submitInput(movement:movement,look:delta,jump:false)
  }

  @objc private func drive(_ pan:UIPanGestureRecognizer) {
    guard let stick=pan.view else { return }
    let radius=max(1,stick.bounds.width/3)
    let delta=pan.translation(in:stick)
    let down=pan.state == .began || pan.state == .changed
    let length=max(radius,hypot(delta.x,delta.y))
    let x=down ? delta.x/length : 0
    let y=down ? delta.y/length : 0
    movement = .init(Double(x),-Double(y))
    thumb.center=CGPoint(x:stick.bounds.midX+x*radius,y:stick.bounds.midY+y*radius)
    submitInput(movement:movement,look:.zero,jump:false)
  }

  func submitInput(movement:SIMD2<Double>,look:SIMD2<Double>,jump:Bool,
                   edit:LabNativeCopy.Edit = .none) {
    guard !left,canvas?.isPaused == false,
          UIApplication.shared.applicationState == .active else { return }
    renderer?.enqueue(movement:movement,look:look,jump:jump,edit:edit)
  }

  override var canBecomeFirstResponder: Bool { !left && renderer != nil }

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    guard presentedViewController == nil, isFirstResponder, canvas?.isPaused == false else {
      super.pressesBegan(presses, with: event)
      return
    }
    for press in presses {
      guard let key = press.key else { continue }
      if key.keyCode == .keyboardF3 {
        toggleDebug()
        return
      }
      if let number = Int(key.charactersIgnoringModifiers), (1...9).contains(number) {
        copy.selectSlot(number - 1)
        refreshHotbar()
        return
      }
    }
    super.pressesBegan(presses, with: event)
  }

  override func viewDidAppear(_ animated:Bool) {
    super.viewDidAppear(animated)
    becomeFirstResponder()
    let center=NotificationCenter.default
    center.addObserver(self,selector:#selector(pauseInput),
                       name:UIApplication.willResignActiveNotification,object:nil)
    center.addObserver(self,selector:#selector(resumeInput),
                       name:UIApplication.didBecomeActiveNotification,object:nil)
    resumeInput()
  }

  @objc private func pauseInput() {
    motionGeneration &+= 1
    motion.stopGyroUpdates()
    gyro.reset()
    canvas?.isPaused=true
    movement = .zero
    if let stick=thumb.superview { thumb.center=CGPoint(x:stick.bounds.midX,y:stick.bounds.midY) }
    renderer?.resetInput()
    if !left, copy.worldSeed != nil {
      do { try copy.save() } catch { show(error.localizedDescription) }
    }
  }

  @objc private func resumeInput() {
    guard !left,viewIfLoaded?.window != nil,canvas?.delegate != nil,
          UIApplication.shared.applicationState == .active else { return }
    canvas?.isPaused=false
    guard gyro.enabled,motion.isGyroAvailable,!motion.isGyroActive else { return }
    gyro.reset()
    motionGeneration &+= 1
    let generation=motionGeneration
    motion.gyroUpdateInterval=1/60
    motion.startGyroUpdates(to:.main) { [weak self] data,_ in
      guard let data else { return }
      let x=data.rotationRate.x,y=data.rotationRate.y,at=data.timestamp
      DispatchQueue.main.async { self?.receiveGyro(x:x,y:y,at:at,generation:generation) }
    }
  }

  private func receiveGyro(x:Double,y:Double,at:Double,generation:UInt64) {
    guard generation == motionGeneration else { return }
    guard !left,canvas?.isPaused == false,UIApplication.shared.applicationState == .active,
          let orientation=viewIfLoaded?.window?.windowScene?.interfaceOrientation else {
      gyro.reset()
      return
    }
    let axes: LabGyroInput.Orientation
    switch orientation {
    case .landscapeLeft: axes = .left
    case .landscapeRight: axes = .right
    case .portrait: axes = .portrait
    case .portraitUpsideDown: axes = .upsideDown
    default: gyro.reset();return
    }
    let delta=gyro.sample(x:x,y:y,at:at,orientation:axes)
    submitInput(movement:movement,look:.init(Double(delta.x),Double(delta.y)),jump:false)
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    guard let canvas else { return }
    let size=settings.drawableSize(points:canvas.bounds.size,
                                   displayScale:view.traitCollection.displayScale)
    if canvas.drawableSize != size { canvas.drawableSize=size }
    crosshair.frame=CGRect(x:view.bounds.midX-10,y:view.bounds.midY-10,width:20,height:20)
    let safe=view.safeAreaLayoutGuide.layoutFrame
    let placement = TouchPlacement("hotbar", in: settings.controls)
    let width = min(safe.width, max(270, 396 * CGFloat(placement.size)))
    let height = min(safe.height, min(60, width / 9))
    let cx = safe.minX + safe.width * CGFloat(placement.custom ? placement.x : 0.5)
    let cy = safe.minY + safe.height * CGFloat(placement.custom ? placement.y : 0.962)
    hotbar.frame = CGRect(x: min(safe.maxX - width, max(safe.minX, cx - width / 2)),
                          y: min(safe.maxY - height, max(safe.minY, cy - height / 2)),
                          width: width, height: height)
    for (control,p,home,side) in controls {
      let d=max(0,min(max(44,side*CGFloat(p.size)),safe.width,safe.height))
      let x=p.custom ? CGFloat(p.x) : home.x
      let y=p.custom ? CGFloat(p.y) : home.y
      control.frame=CGRect(
        x:safe.minX+min(max(0,safe.width-d),max(0,safe.width*x-d/2)),
        y:safe.minY+min(max(0,safe.height-d),max(0,safe.height*y-d/2)),width:d,height:d)
      control.layer.cornerRadius=d/2
      if thumb.superview === control {
        thumb.bounds=CGRect(x:0,y:0,width:d*0.36,height:d*0.36)
        thumb.center=CGPoint(x:control.bounds.midX+CGFloat(movement.x)*d/3,
                             y:control.bounds.midY-CGFloat(movement.y)*d/3)
        thumb.layer.cornerRadius=d*0.18
      }
    }
  }

  override func viewWillDisappear(_ animated:Bool) {
    super.viewWillDisappear(animated)
    close()
  }
  private func save() {
    do { try copy.save();show("Мир сохранён.") }
    catch { show(error.localizedDescription) }
  }
  private func show(_ message:String) {
    let label=status ?? UILabel()
    if status == nil {
      label.translatesAutoresizingMaskIntoConstraints=false
      label.numberOfLines=0
      label.textColor = .white
      label.backgroundColor=UIColor.black.withAlphaComponent(0.85)
      view.addSubview(label)
      NSLayoutConstraint.activate([
        label.leadingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.leadingAnchor,constant:12),
        label.trailingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.trailingAnchor,constant:-12),
        label.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor,constant:-10)
      ])
      status=label
    }
    label.text=message
  }
  private func close() {
    guard !left else { return }
    left=true
    resignFirstResponder()
    debugTimer?.invalidate()
    NotificationCenter.default.removeObserver(self)
    pauseInput()
    renderer?.stop()
    copy.close()
  }
  private func leave() {
    if copy.worldSeed != nil {
      do { try copy.save() } catch { show(error.localizedDescription); return }
    }
    close()
    exit()
  }
}

private final class LabNativeCopyRenderer: NSObject,MTKViewDelegate {
  private weak var view: MTKView?
  private let copy: LabNativeCopy
  private let queue: MTLCommandQueue
  private let pipeline: MTLRenderPipelineState
  private let actorPipeline: MTLRenderPipelineState
  private let depth: MTLDepthStencilState
  private let tiles: MTLTexture
  private let settings: LabSettings
  private let fail: (String) -> Void
  private var players = [Int: AVAudioPlayer]()
  private var lastFoot: LabNativeCopy.Position?
  private var strideDistance = 0.0
  private var geometry: [LabNativeCopy.MetalChunk]
  // FFI uses a fixed radius; the resident coordinate set is exactly a square
  // around the absolute player chunk. Different center means a different set.
  private var residentCenter: SIMD2<Int64>
  var edited: (() -> Void)?
  private(set) var fps = 0
  private var sampleTime = CACurrentMediaTime()
  private var frames = 0
  private let inputLock=NSLock()
  private var lastTime: CFTimeInterval?
  private var movement = SIMD2<Double>.zero
  private var pendingLook = SIMD2<Double>.zero
  private var pendingJump=false
  private var pendingEdits: [LabNativeCopy.Edit] = []

  init(view:MTKView,copy:LabNativeCopy,pack:LabResourcePack?,settings:LabSettings,
       fail:@escaping (String)->Void) throws {
    guard let device=view.device,let queue=device.makeCommandQueue() else { throw LabFailure.metal }
    self.view=view;self.copy=copy;self.queue=queue;self.fail=fail;self.settings=settings
    try copy.configureMaterials(pack)
    let library=try device.makeLibrary(source:LabRenderer.shaders,options:nil)
    let pipeline=MTLRenderPipelineDescriptor()
    pipeline.vertexFunction=library.makeFunction(name:"labVertex")
    pipeline.fragmentFunction=library.makeFunction(name:"labFragment")
    pipeline.colorAttachments[0].pixelFormat=view.colorPixelFormat
    pipeline.depthAttachmentPixelFormat=view.depthStencilPixelFormat
    self.pipeline=try device.makeRenderPipelineState(descriptor:pipeline)
    pipeline.vertexFunction=library.makeFunction(name:"labActor")
    self.actorPipeline=try device.makeRenderPipelineState(descriptor:pipeline)
    let depth=MTLDepthStencilDescriptor()
    depth.depthCompareFunction = .less
    depth.isDepthWriteEnabled=true
    guard let test=device.makeDepthStencilState(descriptor:depth) else { throw LabFailure.metal }
    self.depth=test
    self.tiles=try LabRenderer.texture(device,pack)
    geometry=try copy.metalGeometry(device:device)
    residentCenter=try Self.center(copy.camera().position)
    super.init()
    players[0] = try? AVAudioPlayer(data: LabTone.wave(frequency: 120))
    players[1] = try? AVAudioPlayer(data: LabTone.wave(frequency: 330))
    for (key, wave) in pack?.audio ?? [:] {
      players[key] = try? AVAudioPlayer(data: wave)
    }
    for player in players.values { player.prepareToPlay() }
  }

  func mtkView(_ view:MTKView,drawableSizeWillChange size:CGSize) {}
  func stop() { view?.isPaused=true;view?.delegate=nil;resetInput() }

  func enqueue(movement:SIMD2<Double>,look:SIMD2<Double>,jump:Bool,edit:LabNativeCopy.Edit) {
    inputLock.lock()
    defer { inputLock.unlock() }
    self.movement=movement
    pendingLook += look
    pendingJump = pendingJump || jump
    if case .none = edit {} else if pendingEdits.count < 4 { pendingEdits.append(edit) }
  }

  func resetInput() {
    inputLock.lock()
    defer { inputLock.unlock() }
    lastTime=nil
    movement = .zero
    pendingLook = .zero
    pendingJump=false
    pendingEdits.removeAll()
  }

  private func consumeInput(now:CFTimeInterval) -> (Double,SIMD2<Double>,SIMD2<Double>,Bool,LabNativeCopy.Edit) {
    inputLock.lock()
    defer { inputLock.unlock() }
    let dt=min(0.1,max(0,now-(lastTime ?? now)))
    lastTime=now
    let edit:LabNativeCopy.Edit = pendingEdits.isEmpty ? .none : pendingEdits.removeFirst()
    let result=(dt,movement,pendingLook,pendingJump,edit)
    pendingLook = .zero
    pendingJump=false
    return result
  }

  private func sound(_ cue: LabResourcePack.Cue, _ block: UInt16) {
    let material = UInt8(exactly: block) ?? 0
    guard let player = players[cue.key(material)] ?? players[cue.key(0)] else { return }
    player.volume = cue == .step ? settings.stepVolume : settings.effectVolume
    guard player.volume > 0 else { return }
    player.currentTime = 0
    player.play()
  }

  private func footsteps(_ p: LabNativeCopy.Position) throws {
    defer { lastFoot = p }
    guard let prior = lastFoot else { return }
    let moved = hypot(p.x - prior.x, p.z - prior.z)
    guard moved > 0 else { return }
    guard let ground = try copy.block(Int32(floor(p.x)), Int32(floor(p.y - 0.035)), Int32(floor(p.z))),
          ground >> 4 != 0 else { return }
    strideDistance += moved
    if strideDistance >= 1.65 {
      strideDistance.formTruncatingRemainder(dividingBy: 1.65)
      sound(.step, ground >> 4)
    }
  }

  func draw(in view:MTKView) {
    let now = CACurrentMediaTime()
    frames += 1
    if now - sampleTime >= 0.5 {
      fps = Int((Double(frames)/(now - sampleTime)).rounded())
      sampleTime = now
      frames = 0
    }
    let (dt,move,look,jump,edit)=consumeInput(now:now)
    do {
      let changed=try copy.step(seconds:dt,movement:move,look:look,jump:jump,edit:edit)
      let camera=try copy.camera()
      let center=try Self.center(camera.position)
      if changed || center != residentCenter {
        guard let device=view.device else { throw LabFailure.metal }
        geometry=try copy.metalGeometry(device:device,reusing:geometry)
        residentCenter=center
      }
      if changed {
        if copy.limited { edited?() }
        switch edit {
        case .mine: sound(.destroy, copy.changedID)
        case .place: sound(.place, copy.changedID)
        case .none: break
        }
      }
      try footsteps(camera.position)
      try render(view,camera:camera,animals:copy.animals())
    } catch {
      stop()
      fail(error.localizedDescription)
    }
  }

  private static func center(_ p:LabNativeCopy.Position) throws -> SIMD2<Int64> {
    guard let x=Int64(exactly:floor(p.x/16)),let z=Int64(exactly:floor(p.z/16)) else {
      throw LabNativeCopy.Failure.camera
    }
    return SIMD2(x,z)
  }

  private func render(_ view:MTKView,camera:LabNativeCopy.Camera,animals:[Float]) {
    let size=view.drawableSize
    guard size.width>0,size.height>0,let pass=view.currentRenderPassDescriptor,
          let drawable=view.currentDrawable,let cmd=queue.makeCommandBuffer(),
          let encoder=cmd.makeRenderCommandEncoder(descriptor:pass) else { return }

    let ax=Double(residentCenter.x)*16,az=Double(residentCenter.y)*16
    let eye=SIMD3<Float>(Float(camera.position.x-ax),Float(camera.position.y+1.6),
                        Float(camera.position.z-az))
    let c=cos(camera.pitch)
    let direction=SIMD3<Float>(Float(sin(camera.yaw)*c),Float(sin(camera.pitch)),
                               Float(-cos(camera.yaw)*c))
    let near:Float=0.09,far=max(64,settings.drawDistance)
    let f:Float=1/tan(settings.verticalFOV/2)
    let z=far/(near-far)
    let projection=simd_float4x4(columns:(.init(f/Float(size.width/size.height),0,0,0),
                                        .init(0,f,0,0),.init(0,0,z,-1),.init(0,0,z*near,0)))
    var matrix=projection*LabRenderer.look(eye:eye,direction:direction)
    var light=SIMD4<Float>(settings.brightness,settings.drawDistance,
                           settings.fog ? 1 : 0,settings.sky ? 1 : 0)
    encoder.setRenderPipelineState(pipeline)
    encoder.setDepthStencilState(depth)
    encoder.setVertexBytes(&matrix,length:MemoryLayout<simd_float4x4>.stride,index:1)
    encoder.setFragmentBytes(&light,length:MemoryLayout<SIMD4<Float>>.stride,index:0)
    encoder.setFragmentTexture(tiles,index:0)
    for mesh in geometry {
      var origin=SIMD2<Float>(Float(Double(mesh.origin.x)-ax),Float(Double(mesh.origin.y)-az))
      encoder.setVertexBuffer(mesh.buffer,offset:0,index:0)
      encoder.setVertexBytes(&origin,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
      encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:mesh.vertexCount)
    }
    if !animals.isEmpty {
      encoder.setRenderPipelineState(actorPipeline)
      animals.withUnsafeBytes { bytes in
        guard let source = bytes.baseAddress else { return }
        encoder.setVertexBytes(source, length: bytes.count, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36,
                               instanceCount: animals.count / 12)
      }
    }
    encoder.endEncoding()
    cmd.present(drawable)
    cmd.commit()
  }
}
#endif
