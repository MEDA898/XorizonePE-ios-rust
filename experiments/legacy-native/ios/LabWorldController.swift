import AVFoundation
import CoreMotion
import MetalKit
import UIKit

final class LabWorldController: UIViewController {
  static let versionLabel = "Horizon 1.12.2"
  private let game: LabSession
  private let settings: LabSettings
  private let exit: () -> Void
  private let canvas = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
  private var renderer: LabRenderer?
  private let motion = CMMotionManager()
  private var gyro: LabGyroInput
  private var motionGeneration: UInt64 = 0
  private var material: UInt8 = 5
  private var buttons = [(UIView, TouchPlacement, CGPoint, CGFloat)]()
  private let thumb = UIView()
  private let save = UIButton(type: .system)
  private let palette = UIButton(type: .system)
  private let debug = UIButton(type: .system)
  private let diagnostics = UILabel()
  private var diagnosticsTimer: Timer?
  private let pack: LabResourcePack?
  private var players = [Int: AVAudioPlayer]()
  private var startupFailure: Error?

  init(game: LabSession, settings: LabSettings, pack: LabResourcePack?, exit: @escaping () -> Void) {
    self.pack = pack
    self.game = game
    self.settings = settings
    self.gyro = settings.gyro
    self.exit = exit
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    canvas.colorPixelFormat = .bgra8Unorm
    canvas.depthStencilPixelFormat = .depth32Float
    canvas.clearColor =
      settings.sky
      ? MTLClearColor(red: 0.55, green: 0.78, blue: 0.94, alpha: 1)
      : MTLClearColor(red: 0.14, green: 0.16, blue: 0.2, alpha: 1)
    canvas.autoResizeDrawable = false
    canvas.preferredFramesPerSecond = settings.fps
    canvas.isMultipleTouchEnabled = true
    canvas.frame = view.bounds
    canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(canvas)
    do {
      let engine = try LabRenderer(canvas: canvas, game: game, settings: settings, pack: pack)
      if let pack, !pack.audio.isEmpty {
        engine.footstep = { [weak self] id in self?.play(.step, material: id) }
      }
      renderer = engine
      canvas.delegate = engine
    } catch {
      startupFailure = error
      return
    }
    let lookGesture = UIPanGestureRecognizer(target: self, action: #selector(look(_:)))
    lookGesture.maximumNumberOfTouches = 1
    canvas.addGestureRecognizer(lookGesture)
    let crosshair = UIImageView(image: UIImage(systemName: "plus"))
    crosshair.tintColor = .white
    crosshair.frame = CGRect(
      x: view.bounds.midX - 10, y: view.bounds.midY - 10, width: 20, height: 20)
    crosshair.autoresizingMask = [
      .flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin,
    ]
    crosshair.layer.shadowOpacity = 0.7
    crosshair.layer.shadowRadius = 2
    crosshair.layer.shadowOffset = .zero
    view.addSubview(crosshair)

    let stick = UIView()
    stick.accessibilityLabel = "Движение"
    let stickGesture = UIPanGestureRecognizer(target: self, action: #selector(drive(_:)))
    stickGesture.maximumNumberOfTouches = 1
    stick.addGestureRecognizer(stickGesture)
    thumb.backgroundColor = .white
    thumb.isUserInteractionEnabled = false
    stick.addSubview(thumb)
    place(stick, name: "stick", x: 0.15, y: 0.70, side: 100)
    control("jump", "arrow.up", "Прыжок", 0.92, 0.40) { [weak self] in self?.renderer?.jump = true }
    if let region = game.preview {
      style(palette, title: "Участок")
      palette.addAction(UIAction { [weak self] _ in
        let text = "Первый чанк (\(region.x), \(region.z)). Заменено блоков \(region.substitutions). Редактирование и запись отключены."
        let alert = UIAlertController(title: "Только просмотр", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "ОК", style: .default))
        self?.present(alert, animated: true)
      }, for: .touchUpInside)
    } else {
      control("attack", "minus", "Убрать блок", 0.80, 0.71) { [weak self] in self?.edit(0) }
      control("use", "plus", "Поставить блок", 0.92, 0.71) { [weak self] in
        guard let self else { return }
        self.edit(self.material)
      }
      style(palette, title: "Доски")
      palette.showsMenuAsPrimaryAction = true
      let kinds: [(UInt8, String)] = [
        (1, "Камень"), (2, "Трава"), (3, "Земля"), (4, "Кладка"),
        (5, "Доски"), (12, "Песок"), (17, "Бревно"), (18, "Листва"),
      ]
      palette.menu = UIMenu(
        children: kinds.map { id, title in
          UIAction(title: title) { [weak self] _ in
            self?.material = id
            self?.palette.configuration?.title = title
          }
        })
    }
    style(save, title: game.preview == nil ? "Сохранить и выйти" : "Закрыть просмотр")
    save.accessibilityIdentifier = "lab.save-exit"
    save.addAction(UIAction { [weak self] _ in self?.persist(leave: true) }, for: .touchUpInside)
    setupDiagnostics()
    // Material zero is reserved for locally synthesized fallback effects.
    players[0] = try? AVAudioPlayer(data: LabTone.wave(frequency: 120))
    players[1] = try? AVAudioPlayer(data: LabTone.wave(frequency: 330))
    for (key, wav) in pack?.audio ?? [:] {
      players[key] = try? AVAudioPlayer(data: wav)
    }
    for player in players.values { player.prepareToPlay() }
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(pause), name: UIApplication.willResignActiveNotification,
      object: nil)
    center.addObserver(
      self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification,
      object: nil)
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    if let error = startupFailure {
      report(error, leave: true)
      startupFailure = nil
    } else if renderer != nil {
      becomeFirstResponder()
      startMotion()
    }
  }

  override var canBecomeFirstResponder: Bool { renderer != nil }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    stopMotion()
    renderer?.resetInput()
    hideDiagnostics()
    resignFirstResponder()
  }

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    // Only consume the hardware function key while the game owns focus.
    // Alert, popover and text-input responders keep their own key paths.
    guard canToggleDiagnostics, isFirstResponder,
          presses.contains(where: { $0.key?.keyCode == .keyboardF3 }) else {
      super.pressesBegan(presses,with:event)
      return
    }
    toggleDiagnostics()
    let unhandled=presses.filter { $0.key?.keyCode != .keyboardF3 }
    if !unhandled.isEmpty { super.pressesBegan(Set(unhandled),with:event) }
  }

  private var canToggleDiagnostics: Bool {
    renderer != nil && viewIfLoaded?.window != nil && !canvas.isPaused
      && presentedViewController == nil && !palette.isHighlighted
  }

  private func setupDiagnostics() {
    style(debug,title:"F3")
    debug.accessibilityIdentifier="lab.debug-toggle"
    debug.accessibilityLabel="Диагностика F3"
    debug.accessibilityValue="Выключена"
    debug.addAction(UIAction { [weak self] _ in self?.toggleDiagnostics() },for:.touchUpInside)

    diagnostics.font = .monospacedSystemFont(ofSize:12,weight:.medium)
    diagnostics.textColor = .white
    diagnostics.backgroundColor=UIColor.black.withAlphaComponent(0.74)
    diagnostics.layer.cornerRadius=6
    diagnostics.clipsToBounds=true
    diagnostics.numberOfLines=0
    diagnostics.isUserInteractionEnabled=false
    diagnostics.isHidden=true
    diagnostics.accessibilityIdentifier="lab.debug-overlay"
    view.addSubview(diagnostics)
    view.bringSubviewToFront(debug)
  }

  private func toggleDiagnostics() {
    guard canToggleDiagnostics else { return }
    if !diagnostics.isHidden { hideDiagnostics(); return }
    diagnostics.isHidden=false
    debug.accessibilityValue="Включена"
    updateDiagnostics()
    let timer=Timer(timeInterval:0.25,repeats:true) { [weak self] timer in
      guard let self else { timer.invalidate(); return }
      // This timer is installed only on the main run loop.
      MainActor.assumeIsolated { self.updateDiagnostics() }
    }
    diagnosticsTimer=timer
    RunLoop.main.add(timer,forMode:.common)
  }

  private func hideDiagnostics() {
    diagnosticsTimer?.invalidate()
    diagnosticsTimer=nil
    diagnostics.isHidden=true
    debug.accessibilityValue="Выключена"
  }

  private func updateDiagnostics() {
    guard !diagnostics.isHidden,canToggleDiagnostics else { return }
    let camera=game.camera().eye
    let position: String
    if camera.x.isFinite && camera.y.isFinite && camera.z.isFinite {
      position=String(format:"Камера (сцена): %.1f / %.1f / %.1f",camera.x,camera.y,camera.z)
    } else { position="Камера: координаты недоступны" }
    let mode=game.preview == nil ? "Одиночный мир" : "Просмотр региона"
    diagnostics.text=Self.versionLabel+"\n"+mode+"\n"+position
    view.setNeedsLayout()
  }

  private func style(_ button: UIButton, title: String) {
    var config = UIButton.Configuration.filled()
    config.title = title
    config.baseBackgroundColor = UIColor.black.withAlphaComponent(0.58)
    config.baseForegroundColor = .white
    button.configuration = config
    view.addSubview(button)
  }
  private func place(_ control: UIView, name: String, x: CGFloat, y: CGFloat, side: CGFloat) {
    let p = TouchPlacement(name, in: settings.controls)
    control.backgroundColor = UIColor.black.withAlphaComponent(0.58)
    control.alpha = p.opacity
    control.isHidden = !settings.showTouchHUD || p.hidden
    control.accessibilityIdentifier = "lab." + name
    buttons.append((control, p, CGPoint(x: x, y: y), side))
    view.addSubview(control)
  }
  private func control(
    _ name: String, _ symbol: String, _ label: String, _ x: CGFloat, _ y: CGFloat,
    _ handler: @escaping () -> Void
  ) {
    let b = UIButton(type: .system)
    b.setImage(UIImage(systemName: symbol), for: .normal)
    b.tintColor = .white
    b.accessibilityLabel = label
    b.addAction(UIAction { _ in handler() }, for: .touchDown)
    place(b, name: name, x: x, y: y, side: 54)
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let drawableSize = settings.drawableSize(
      points: canvas.bounds.size, displayScale: view.traitCollection.displayScale)
    if canvas.drawableSize != drawableSize { canvas.drawableSize = drawableSize }
    let safe = view.safeAreaLayoutGuide.layoutFrame
    for (v, p, point, side) in buttons {
      let d = max(44, min(side * CGFloat(p.size), safe.width / 2, safe.height / 2))
      let x = p.custom ? CGFloat(p.x) : point.x
      let y = p.custom ? CGFloat(p.y) : point.y
      v.frame = CGRect(
        x: safe.minX + min(safe.width - d, max(0, safe.width * x - d / 2)),
        y: safe.minY + min(safe.height - d, max(0, safe.height * y - d / 2)), width: d, height: d)
      v.layer.cornerRadius = d / 2
      if thumb.superview === v {
        thumb.frame = CGRect(x: d * 0.32, y: d * 0.32, width: d * 0.36, height: d * 0.36)
        thumb.layer.cornerRadius = d * 0.18
      }
    }
    save.frame = CGRect(
      x: safe.minX + 6, y: safe.minY + 6, width: min(210, safe.width * 0.61), height: 44)
    palette.frame = CGRect(x: safe.maxX - 110, y: safe.minY + 6, width: 104, height: 44)
    let debugCandidates=[
      CGPoint(x:safe.midX-22,y:safe.minY+6),
      CGPoint(x:safe.maxX-50,y:safe.minY+54),
      CGPoint(x:safe.midX-22,y:safe.minY+54),
      CGPoint(x:safe.midX-22,y:safe.maxY-50)
    ]
    let occupied=[save.frame,palette.frame]+buttons.compactMap { $0.0.isHidden ? nil : $0.0.frame }
    let slot=debugCandidates.map { CGRect(origin:$0,size:CGSize(width:44,height:44)) }
      .first { candidate in safe.contains(candidate) && !occupied.contains { $0.intersects(candidate) } }
    debug.isHidden=slot == nil
    if let slot { debug.frame=slot }
    let diagnosticsWidth=max(0,min(290,safe.width-64))
    let diagnosticsHeight=diagnostics.sizeThatFits(CGSize(width:diagnosticsWidth,
                                                          height:.greatestFiniteMagnitude)).height
    diagnostics.frame=CGRect(x:safe.minX+6,y:safe.minY+54,width:diagnosticsWidth,
                             height:min(max(0,safe.height-54),diagnosticsHeight+8))
  }

  private func startMotion() {
    guard gyro.enabled, motion.isGyroAvailable, !motion.isGyroActive,
          viewIfLoaded?.window != nil, renderer != nil, !canvas.isPaused,
          UIApplication.shared.applicationState == .active else { return }
    gyro.reset()
    motionGeneration &+= 1
    let generation = motionGeneration
    motion.gyroUpdateInterval = 1 / 60
    motion.startGyroUpdates(to: .main) { [weak self] data, _ in
      guard let data else { return }
      let x = data.rotationRate.x, y = data.rotationRate.y, at = data.timestamp
      DispatchQueue.main.async { self?.sampleMotion(x: x, y: y, at: at, generation: generation) }
    }
  }

  private func stopMotion() {
    motionGeneration &+= 1
    motion.stopGyroUpdates()
    gyro.reset()
  }

  private func sampleMotion(x: Double, y: Double, at: Double, generation: UInt64) {
    guard generation == motionGeneration else { return }
    guard !canvas.isPaused, UIApplication.shared.applicationState == .active,
          presentedViewController == nil,
          let direction = viewIfLoaded?.window?.windowScene?.interfaceOrientation else {
      gyro.reset()
      return
    }
    let axis: LabGyroInput.Orientation
    switch direction {
    case .landscapeLeft: axis = .left
    case .landscapeRight: axis = .right
    case .portrait: axis = .portrait
    case .portraitUpsideDown: axis = .upsideDown
    default: gyro.reset(); return
    }
    let delta = gyro.sample(x: x, y: y, at: at, orientation: axis)
    renderer?.look += delta
  }

  @objc private func look(_ pan: UIPanGestureRecognizer) {
    guard pan.state == .began || pan.state == .changed || pan.state == .ended,
          let renderer, !canvas.isPaused, presentedViewController == nil else { return }
    let d = pan.translation(in: canvas)
    pan.setTranslation(.zero, in: canvas)
    renderer.look += SIMD2<Float>(Float(d.x), -Float(d.y)) * (0.004 * settings.sensitivity)
  }
  @objc private func drive(_ pan: UIPanGestureRecognizer) {
    guard let stick = pan.view, let renderer else { return }
    let radius = max(1, stick.bounds.width / 3)
    let d = pan.translation(in: stick)
    let magnitude = max(radius, hypot(d.x, d.y))
    let down = pan.state == .began || pan.state == .changed
    let x = down ? d.x / magnitude : 0
    let y = down ? d.y / magnitude : 0
    renderer.move = SIMD2<Float>(Float(x), -Float(y))
    thumb.center = CGPoint(x: stick.bounds.midX + x * radius, y: stick.bounds.midY + y * radius)
  }
  private func play(_ cue: LabResourcePack.Cue, material: UInt8) {
    guard let player = players[cue.key(material)] ?? players[cue.key(0)] else { return }
    player.currentTime = 0
    player.play()
  }
  private func edit(_ id: UInt8) {
    guard game.edit(material: id) else { return }
    do {
      try renderer?.rebuild()
      play(id == 0 ? .destroy : .place, material: game.editedMaterial)
    } catch { report(error, leave: false) }
  }
  @objc private func pause() {
    stopMotion()
    hideDiagnostics()
    canvas.isPaused = true
    renderer?.resetInput()
    persist(leave: false)
  }
  @objc private func resume() {
    canvas.isPaused = false
    startMotion()
  }
  private func persist(leave: Bool) {
    do {
      if game.preview == nil { try game.save() }
      if leave {
        stopMotion()
        hideDiagnostics()
        canvas.isPaused = true
        exit()
      }
    } catch { report(error, leave: false) }
  }
  private func report(_ error: Error, leave: Bool) {
    guard presentedViewController == nil else { return }
    hideDiagnostics()
    let alert = UIAlertController(
      title: "Horizon Lab", message: error.localizedDescription, preferredStyle: .alert)
    alert.addAction(
      UIAlertAction(title: "ОК", style: .default) { [weak self] _ in
        if leave { self?.exit() }
      })
    present(alert, animated: true)
  }
}
