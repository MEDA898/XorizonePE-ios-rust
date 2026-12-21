import SwiftUI
import UIKit
import QuartzCore
import CoreMotion

@_silgen_name("voxel_play")
func playWorld(_ name:UnsafePointer<CChar>, _ mode:Int32, _ delay:Int32) -> Int32

@_silgen_name("horizon_prepare")
private func prepareGame(_ language: UnsafePointer<CChar>, _ landscape: Int32, _ fps: Int32)

@_silgen_name("horizon_benchmark_cancel")
private func cancelHorizonBenchmark()

@_silgen_name("horizon_display_tick")
private func pulseHorizon()

@_silgen_name("horizon_game_preferences")
private func gamePreferences(_ renderPercent: Int32, _ screenScale: Double, _ cacheMiB: Int32, _ atlasMiB: Int32)

/// Budget for the largest mip level of the block texture atlas.
enum GameAtlasBudget: Int, CaseIterable {
    case gameDefault = 0, compact = 64, balanced = 128, roomy = 256

    var title: String { self == .gameDefault ? "Как в игре" : "\(rawValue) МБ" }
    var detail: String {
        self == .gameDefault
            ? "Бюджет атласа блоков берётся из настроек игры (обычно 256 МБ)."
            : "Бюджет для основного уровня атласа блоков: \(rawValue) МБ."
    }
}

/// Stored presets; the percentages apply to both drawable dimensions.
enum GameRenderScale: Int, CaseIterable {
    case half = 50, balanced = 65, standard = 75, native = 100

    var title: String { "\(rawValue)%" }
}

/// The audio sample cache is only one part of the game's memory usage.
enum GameMemoryProfile: Int, CaseIterable {
    case automatic = 0, small = 16, medium = 32, large = 64

    var title: String { self == .automatic ? "Авто" : "\(rawValue) МБ" }

    func audioCacheMiB(physicalBytes: UInt64) -> Int32 {
        if self != .automatic { return Int32(rawValue) }
        // Allow for the system's reserved memory on 4 GB and 6 GB devices.
        if physicalBytes < 7 * (1 << 29) { return 16 }
        if physicalBytes < 11 * (1 << 29) { return 32 }
        return 64
    }
}


/// The original images are standalone PNGs in the signed bundle, not SwiftUI
/// asset catalog names. Decode by URL and cache the result for each rotation.
@MainActor enum Artwork {
    private static var cache: [String: UIImage] = [:]
    static func image(_ name: String) -> UIImage? {
        if let value = cache[name] { return value }
        guard let base = Bundle.main.resourceURL else { return nil }
        let path = base.appendingPathComponent(name).appendingPathExtension("png")
        guard let decoded = UIImage(contentsOfFile: path.path) else {
            NSLog("Horizon PE could not decode artwork: %@", name)
            return nil
        }
        cache[name] = decoded
        return decoded
    }
}

@_silgen_name("horizon_input_preferences")
private func inputPreferences(_ mode: Int32, _ hud: Int32)

@_silgen_name("horizon_gyro_motion")
private func gyroMotion(_ yaw: Double, _ pitch: Double)

struct GyroTuning {
    static let horizontalKey = "gyroSensitivityHorizontal"
    static let verticalKey = "gyroSensitivityVertical"
    static let deadzoneKey = "gyroDeadzone"
    static let smoothingKey = "gyroSmoothing"
    static let defaultDeadzone = 0.012
    static let sensitivityRange: ClosedRange<Double> = 25...400

    let horizontal: Double
    let vertical: Double
    let deadzone: Double
    let smoothing: Double
    private var x = 0.0
    private var y = 0.0

    init(defaults: UserDefaults = .standard) {
        func read(_ key: String, _ fallback: Double, _ range: ClosedRange<Double>) -> Double {
            let value = defaults.object(forKey:key) == nil ? fallback : defaults.double(forKey:key)
            return value.isFinite ? min(range.upperBound,max(range.lowerBound,value)) : fallback
        }
        horizontal = read(Self.horizontalKey,100,Self.sensitivityRange) / 100
        vertical = read(Self.verticalKey,100,Self.sensitivityRange) / 100
        deadzone = read(Self.deadzoneKey,Self.defaultDeadzone,0...0.08)
        smoothing = read(Self.smoothingKey,0,0...80) / 100
    }

    mutating func reset() { x = 0; y = 0 }

    mutating func filter(yaw: Double, pitch: Double, dt: Double) -> (Double,Double) {
        guard yaw.isFinite,pitch.isFinite,dt.isFinite,dt>0 else { reset(); return (0,0) }
        // Compare standardised 60 Hz deltas so the threshold is not sample-rate dependent.
        let threshold=deadzone*dt*60
        let retain=pow(smoothing,dt*60)
        x=abs(yaw)<threshold ? 0 : x*retain + yaw*horizontal*(1-retain)
        y=abs(pitch)<threshold ? 0 : y*retain + pitch*vertical*(1-retain)
        return (x,y)
    }
}

@MainActor final class MotionInput {
    static let shared = MotionInput()
    private let motion = CMMotionManager()
    private var previous: TimeInterval?
    private var previousOrientation: UIInterfaceOrientation?
    private var tuning = GyroTuning()
    var available: Bool { motion.isGyroAvailable }

    func start(_ enabled: Bool, invertHorizontal: Bool, invertVertical: Bool) {
        stop()
        guard enabled, available else { return }
        tuning = GyroTuning()
        motion.gyroUpdateInterval = 1.0 / 60.0
        motion.startGyroUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            // Core Motion dispatches this callback on .main.
            DispatchQueue.main.async { self?.sample(data,invertHorizontal:invertHorizontal,invertVertical:invertVertical) }
        }
    }

    private func sample(_ data: CMGyroData, invertHorizontal: Bool, invertVertical: Bool) {
        guard motion.isGyroActive, UIApplication.shared.applicationState == .active else {
            previous = nil
            previousOrientation = nil
            tuning.reset()
            return
        }
        let older = previous
        previous = data.timestamp
        guard let older else { return }
        let dt = min(0.04, max(0, data.timestamp - older))
        let degrees = dt * 180 / Double.pi
        let rates = data.rotationRate
        let scene = UIApplication.shared.windows.first(where:{ $0.isKeyWindow })?.windowScene
        // UIKit landscapeLeft has the home button on the left. Device +X
        // points down and +Y points right. The engine adds positive yaw
        // to turn right and positive pitch to look down.
        let yaw: Double, pitch: Double
        let orientation = scene?.interfaceOrientation ?? UIApplication.shared.statusBarOrientation
        if orientation != previousOrientation { tuning.reset(); previousOrientation=orientation }
        switch orientation {
        case .landscapeLeft: (yaw,pitch) = (rates.x,-rates.y)
        case .landscapeRight: (yaw,pitch) = (-rates.x,rates.y)
        case .portraitUpsideDown: (yaw,pitch) = (rates.y,rates.x)
        case .portrait: (yaw,pitch) = (-rates.y,-rates.x)
        default: return
        }
        let (x,y) = tuning.filter(yaw:yaw*degrees,pitch:pitch*degrees,dt:dt)
        gyroMotion(x * (invertHorizontal ? -1 : 1),y * (invertVertical ? -1 : 1))
    }

    func stop() { motion.stopGyroUpdates(); previous = nil; previousOrientation = nil; tuning.reset() }
}

@MainActor private final class FramePulse: NSObject {
    static let shared = FramePulse()
    private var link: CADisplayLink?

    func start(fps: Int32) {
        stop()
        guard fps > 60 else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        let maximum = Float(fps)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() { pulseHorizon() }
    func stop() { link?.invalidate(); link = nil }
}

@MainActor private var launcherWindow: UIWindow?
@MainActor private var benchmarkWindow: UIWindow?
@MainActor private var benchmarkSuspendObserver: NSObjectProtocol?

struct GameBenchmarkLive: Decodable {
    let stage: String
    let elapsed: Double
    let duration: Double
    let fps: Double?
    let latest_ms: Double?
    let worst_ms: Double?
    let chunks_in_memory: Int
}

private struct BenchmarkLivePanel: View {
    @ObservedObject var feedback: Feedback

    var body: some View {
        let run = feedback.benchmarkLive
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(run.map { $0.stage == "warmup" ? "Прогрев" : "Тестовый полёт" } ?? "Загрузка мира")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button { cancelHorizonBenchmark() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .imageScale(.large)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Остановить тест")
                .accessibilityIdentifier("benchmark.cancel")
            }
            if let run {
                ProgressView(value: min(run.elapsed, run.duration), total: run.duration)
                    .tint(.cyan)
                    .accessibilityLabel("Прогресс бенчмарка")
                Text(String(format: "%.1f / %.0f с  ·  Чанков в памяти: %d", run.elapsed, run.duration, run.chunks_in_memory))
                    .font(.caption.monospacedDigit())
                if run.stage == "flight", let fps = run.fps, let latest = run.latest_ms, let worst = run.worst_ms {
                    Text(String(format: "%.0f FPS  ·  %.1f мс  ·  пик %.1f мс", fps, latest, worst))
                        .font(.caption.monospacedDigit().weight(.medium))
                        .accessibilityIdentifier("benchmark.live.stats")
                } else {
                    Text(run.stage == "warmup" ? "Замер начнётся после прогрева" : "Первые кадры замера…")
                        .font(.caption)
                }
            } else {
                ProgressView().tint(.white).accessibilityLabel("Загрузка тестового мира")
                Text("Тест запускается автоматически").font(.caption)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 16))
        .ignoresSafeArea()
    }
}

@MainActor private func showBenchmarkCancel(from source: UIWindow) {
    guard benchmarkWindow == nil else { return }
    // A small independent window, not a key window. It neither steals the
    // renderer's focus nor catches touches across the gameplay surface.
    let overlay: UIWindow
    if let scene = source.windowScene { overlay = UIWindow(windowScene: scene) }
    else { overlay = UIWindow(frame: .zero) }
    let insets = source.safeAreaInsets
    overlay.frame = CGRect(x: max(12, insets.left + 8), y: max(12, insets.top + 8), width: 280, height: 144)
    overlay.windowLevel = .normal + 2
    overlay.backgroundColor = .clear
    let controller = LauncherController(rootView: AnyView(
        BenchmarkLivePanel(feedback: Feedback.shared)
    ))
    controller.view.backgroundColor = .clear
    overlay.rootViewController = controller
    benchmarkWindow = overlay
    overlay.isHidden = false
    benchmarkSuspendObserver = NotificationCenter.default.addObserver(
        forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
    ) { _ in cancelHorizonBenchmark() }
}
@MainActor private final class LauncherController: UIHostingController<AnyView> {
    var mask: UIInterfaceOrientationMask = .allButUpsideDown
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { mask }
    override var prefersStatusBarHidden: Bool { true }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard launcherWindow?.rootViewController === self else { return }
        applyLauncherOrientation()
    }

    func rotate(_ target: UIInterfaceOrientationMask) {
        mask = target
        setNeedsUpdateOfSupportedInterfaceOrientations()
        if let scene = view.window?.windowScene {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { error in
                NSLog("Horizon PE orientation: %@", error.localizedDescription)
            }
        } else {
            // winit 0.30 can use the pre-scene UIApplication lifecycle.
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

#if HPE_NATIVE_LEGACY
// Use the launcher's existing rotation controller without starting the 26.3 engine.
// panelClosed restores the chosen launcher orientation on dismissal.
@MainActor func orientForHorizonSolo(landscape: Bool) {
    guard let window = launcherWindow, window.isKeyWindow, !window.isHidden,
          let controller = window.rootViewController as? LauncherController,
          controller.presentedViewController == nil else { return }
    controller.rotate(landscape ? .landscape : .allButUpsideDown)
}
#endif

@MainActor final class Feedback: ObservableObject {
    static let shared = Feedback()
    @Published var problem = ""
    @Published var starting = false
    @Published var splash = false
    @Published var lines = [String]()

    @Published var benchmarkResult: GameBenchmarkResult?
    @Published var benchmarkLive: GameBenchmarkLive?
    var benchmarkThermalStart: ProcessInfo.ThermalState?

    var splashShownAt = Date.distantPast

    func start(_ nickname: String, delay: Int32, landscape: Bool, highRefresh: Bool,
               inventoryMode: Int32, showHUD: Bool, gyroscope: Bool,
               invertHorizontal: Bool, invertVertical: Bool,
               renderScale: GameRenderScale, memoryProfile: GameMemoryProfile,
               atlasBudget: GameAtlasBudget, benchmark: Bool = false) {
        guard !starting, let window = launcherWindow,
              let controller = window.rootViewController as? LauncherController else { return }
        benchmarkResult = nil
        benchmarkLive = nil
        benchmarkThermalStart = benchmark ? ProcessInfo.processInfo.thermalState : nil
        starting = true
        lines = []
        // Keep the splash above winit's new window until its first menu is ready.
        window.windowLevel = .normal + 1
        controller.rotate(landscape ? .landscape : .allButUpsideDown)
        Task { @MainActor in
            if landscape {
                // UIKit rotation is asynchronous. A denied request must never hang Play.
                for _ in 0..<24 {
                    if window.bounds.width > window.bounds.height { break }
                    try? await Task.sleep(nanoseconds: 25_000_000)
                }
            }
            guard launcherWindow === window else { return }
            self.splash = true
            self.splashShownAt = Date()
            self.lines = ["iOS \(UIDevice.current.systemVersion)  •  Java 26.3", benchmark ? "Подготовка тестового мира…" : "Загрузка Horizon…"]
            // Let SwiftUI commit a frame before winit starts the Metal device.
            try? await Task.sleep(nanoseconds: 65_000_000)
            let tag = Locale.preferredLanguages.first ?? "en-US"
            let screen = window.windowScene?.screen ?? window.screen
            let fps = Int32(highRefresh ? min(120, max(60, screen.maximumFramesPerSecond)) : 60)
            FramePulse.shared.start(fps: fps)
            tag.withCString { prepareGame($0, landscape ? 1 : 0, fps) }
            gamePreferences(Int32(renderScale.rawValue), Double(screen.scale),
                            memoryProfile.audioCacheMiB(physicalBytes: ProcessInfo.processInfo.physicalMemory),
                            Int32(atlasBudget.rawValue))
            inputPreferences(inventoryMode, showHUD && !benchmark ? 1 : 0)
            MotionInput.shared.start(gyroscope && !benchmark,
                                     invertHorizontal:invertHorizontal,invertVertical:invertVertical)
            if nickname.withCString({ playWorld($0, benchmark ? 3 : 2, delay) }) == 0 {
                showLauncher("Horizon не принял запрос запуска.")
            }
        }
    }
}

@MainActor private func showLauncher(_ error: String = "") {
    GameFriends.shared.stop()
    FramePulse.shared.stop()
    MotionInput.shared.stop()
    let feedback = Feedback.shared
    feedback.starting = false
    feedback.splash = false
    feedback.problem = error
    benchmarkWindow?.isHidden = true
    benchmarkWindow?.rootViewController = nil
    benchmarkWindow = nil
    if let observer = benchmarkSuspendObserver {
        NotificationCenter.default.removeObserver(observer)
        benchmarkSuspendObserver = nil
    }
    if !error.isEmpty { feedback.benchmarkThermalStart = nil }
    // Do not install a second app/scene delegate. The existing loop owns UIKit.
    let window = launcherWindow ?? UIWindow(frame: UIScreen.main.bounds)
    if window.rootViewController == nil {
        let controller = LauncherController(rootView: AnyView(Launcher().preferredColorScheme(.dark)))
        controller.mask = LauncherLook.saved().prefersLandscape ? .landscape : .portrait
        window.rootViewController = controller
        window.overrideUserInterfaceStyle = .dark
        launcherWindow = window
    }
    window.windowLevel = .normal
    window.makeKeyAndVisible()
    applyLauncherOrientation()
}

// The same controller class also hosts the live benchmark. Only the visible
// launcher may request a rotation, never its overlay or the winit window.
@MainActor func applyLauncherOrientation() {
    guard !Feedback.shared.starting, UIApplication.shared.applicationState == .active,
          let window = launcherWindow, window.isKeyWindow, !window.isHidden,
          let controller = window.rootViewController as? LauncherController,
          controller.presentedViewController == nil else { return }
    if let scene = window.windowScene, scene.activationState != .foregroundActive { return }
    let look = LauncherLook.saved()
    let target: UIInterfaceOrientationMask = look.prefersLandscape ? .landscape : .portrait
    let current = window.windowScene?.interfaceOrientation ?? UIApplication.shared.statusBarOrientation
    let aligned = look.prefersLandscape ? current.isLandscape : current == .portrait
    guard controller.mask != target || !aligned else { return }
    // Let UIKit arbitrate rotation lock and unavailable geometry. No polling,
    // private device writes or blocking the launch if the system declines.
    controller.rotate(target)
}

@_cdecl("voxel_present")
public func presentHorizon() {
    DispatchQueue.main.async { showLauncher() }
}

@_cdecl("voxel_close")
public func dismissLauncher() {
    Task { @MainActor in
        guard let window = launcherWindow else { return }
        // Keep a first-frame fast path from hiding the image before iOS draws it.
        let left = max(0, 0.55 - Date().timeIntervalSince(Feedback.shared.splashShownAt))
        if left > 0 {
            try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000))
        }
        guard launcherWindow === window, Feedback.shared.starting else { return }
        if Feedback.shared.benchmarkThermalStart != nil {
            showBenchmarkCancel(from: window)
        }
        window.isHidden = true
        window.rootViewController = nil
        launcherWindow = nil
    }
}

@_cdecl("voxel_failure")
public func failedLaunch(_ p: UnsafePointer<CChar>) {
    let text = String(cString: p)
    DispatchQueue.main.async { showLauncher(text) }
}

struct GameBenchmarkResult: Identifiable {
    struct Frame: Decodable {
        let frames: Int
        let seconds: Double
        let avg_fps: Double
        let low_1pct_fps: Double
        let p99_ms: Double
        let max_ms: Double
    }
    struct Report: Decodable {
        let frames: [Frame]
        let render_distance: Int
        let simulation_distance: Int
        let render_scale: Int
    }
    let id = UUID()
    let frame: Frame
    let thermalStart: String
    let renderDistance: Int
    let simulationDistance: Int
    let renderScale: Int
    let thermalEnd: String

    static func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
        #if targetEnvironment(simulator)
        return "Недоступно в симуляторе"
        #else
        switch state {
        case .nominal: return "Норма"
        case .fair: return "Повышенное"
        case .serious: return "Сильное"
        case .critical: return "Критическое"
        @unknown default: return "Неизвестно"
        }
        #endif
    }
}

@_cdecl("horizon_benchmark_complete")
public func completeHorizonBenchmark(_ result: UnsafePointer<CChar>) {
    let payload = String(cString: result)
    DispatchQueue.main.async {
        let feedback = Feedback.shared
        guard let initial = feedback.benchmarkThermalStart else { return }
        guard let data = payload.data(using: .utf8) else { return }
        if let live = try? JSONDecoder().decode(GameBenchmarkLive.self, from: data) {
            if feedback.starting { feedback.benchmarkLive = live }
            return
        }
        feedback.benchmarkThermalStart = nil
        feedback.benchmarkLive = nil
        guard let report = try? JSONDecoder().decode(GameBenchmarkResult.Report.self, from: data),
              report.frames.count == 1, let frame = report.frames.first, frame.frames > 0 else {
            feedback.problem = "Не удалось получить результаты бенчмарка. Попробуй ещё раз."
            return
        }
        feedback.benchmarkResult = GameBenchmarkResult(
            frame: frame,
            thermalStart: GameBenchmarkResult.thermalLabel(initial),
            renderDistance: report.render_distance,
            simulationDistance: report.simulation_distance,
            renderScale: report.render_scale,
            thermalEnd: GameBenchmarkResult.thermalLabel(ProcessInfo.processInfo.thermalState)
        )
    }
}

@_cdecl("horizon_log")
public func loadingLog(_ p: UnsafePointer<CChar>) {
    let lines = String(cString: p).components(separatedBy: "\n")
    DispatchQueue.main.async {
        if launcherWindow != nil && Feedback.shared.splash { Feedback.shared.lines = lines }
    }
}

enum Resources {
    static let docs = URL.documentsDirectory
    static let root = docs.appendingPathComponent("lab-resources-v2",isDirectory:true)
    struct Manifest:Decodable {let schema:Int; let minecraft:String; let data_version:Int; let voxel_fixture:String?}
    struct Problem:LocalizedError {
        let detail:String
        var errorDescription:String? {detail}
    }
    static func installBundledLab() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath:root.path) { return }
        guard let source = Bundle.main.resourceURL?.appendingPathComponent("LabResources",isDirectory:true) else {
            throw Problem(detail:"В сборке не найден встроенный пакет Horizon PE.")
        }
        try verify(source)
        let temp = docs.appendingPathComponent(".lab-"+UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        try fm.copyItem(at:source,to:temp)
        try fm.moveItem(at:temp,to:root)
    }
    static func verify(_ folder:URL) throws {
        let fm = FileManager.default
        let file = folder.appendingPathComponent("horizon-resources.json")
        guard fm.fileExists(atPath:file.path) else {
            throw Problem(detail:"Во встроенном пакете Horizon PE отсутствует horizon-resources.json.")
        }
        let info = try JSONDecoder().decode(Manifest.self,from:Data(contentsOf:file))
        guard info.minecraft=="26.3", info.schema==7, info.data_version==5023, info.voxel_fixture=="render-loader-v1" else {
            throw Problem(detail:"Нужен Horizon 26.3 со схемой 7. Найдена версия \(info.minecraft) со схемой \(info.schema).")
        }
        for item in ["block-tags.json","items.json","registries.json","facts.json","cached-collision.nbt","assets/minecraft/textures/block/stone.png","assets/minecraft/font/default.json","assets/minecraft/font/lab.ttf"] {
            guard fm.fileExists(atPath:folder.appendingPathComponent(item).path) else {
                throw Problem(detail:"В resources отсутствует \(item). Проверь распаковку.")
            }
        }
    }
    static func install(_ selected:URL) throws {
        let access = selected.startAccessingSecurityScopedResource()
        defer {if access {selected.stopAccessingSecurityScopedResource()}}
        let fm = FileManager.default
        let child = selected.appendingPathComponent("resources")
        let folder = fm.fileExists(atPath:child.appendingPathComponent("horizon-resources.json").path) ? child : selected
        try verify(folder)
        if folder.resolvingSymlinksInPath().standardizedFileURL.path == root.resolvingSymlinksInPath().standardizedFileURL.path {return}
        guard !fm.fileExists(atPath:root.path) else {
            throw Problem(detail:"Папка resources уже есть. Перед заменой перемести её через «Файлы» в резервную папку.")
        }
        let temp = docs.appendingPathComponent(".import-"+UUID().uuidString)
        defer {try? fm.removeItem(at:temp)}
        try fm.copyItem(at:folder,to:temp)
        try verify(temp)
        try fm.moveItem(at:temp,to:root)
    }
}
