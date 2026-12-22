import Foundation

// Selecting a tab is deliberately independent from granting network consent.
// The existing remoteEnabled key is only a permission, never the tab index.
enum AssistantChatMode:String {
    case gemma, local
    static let key = "launcherAssistant.chatMode"
    static func restored(_ defaults:UserDefaults) -> Self {
        guard let value = defaults.string(forKey:key) else { return .gemma }
        return Self(rawValue:value) ?? .local
    }

    enum Access { case local, consentRequired, unavailable, gemma }
    func access(consent:Bool, available:Bool) -> Access {
        guard self == .gemma else { return .local }
        guard available else { return .unavailable }
        return consent ? .gemma : .consentRequired
    }
}

// Shared by the settings action, the floating control and VoiceOver.
// Opening text never depends on permissions, a sheet dismissal or a SwiftUI Scene.
struct AssistantInteraction {
    enum Source { case settings, circle, microphone }
    enum Surface { case closed, compact, chat }
    enum Effect { case showText, record, finish, stop }
    private(set) var surface: Surface = .closed

    mutating func tap(_ source: Source, inPlace: Bool, capture: AssistantCapture.Phase) -> Effect {
        if source == .settings || (source == .circle && !inPlace) {
            surface = .chat
            return .showText
        }
        surface = source == .circle ? .compact : .chat
        switch capture {
        case .idle: return .record
        case .listening: return .finish
        default: return .stop
        }
    }

    // A catalog result may reveal the compact card but never start capture.
    mutating func showReceipt() {
        if surface == .closed { surface = .compact }
    }
    mutating func close() { surface = .closed }
}

// The system can resign active during *each* permission prompt. Never issue
// the next prompt or install an audio tap until UIKit has become active again.
struct AssistantCapture {
    enum Phase { case idle, microphone, recognition, ready, listening, finishing }
    enum Effect { case askMicrophone, askRecognition, start, deniedMicrophone, deniedRecognition }
    private(set) var phase: Phase = .idle
    private(set) var id = UUID()
    private var waitingForCallback = false

    mutating func begin(active: Bool) -> Effect? {
        guard phase == .idle else { return nil }
        id = UUID()
        phase = .microphone
        return advance(active: active)
    }

    mutating func beginGranted(active:Bool) -> Effect? {
        guard active, phase == .idle else { return nil }
        id=UUID()
        phase = .ready
        return advance(active:true)
    }

    mutating func permission(id: UUID, for expected: Phase, granted: Bool, active: Bool) -> Effect? {
        guard self.id == id, phase == expected, waitingForCallback else { return nil }
        waitingForCallback = false
        guard granted else {
            cancel()
            return expected == .microphone ? .deniedMicrophone : .deniedRecognition
        }
        phase = expected == .microphone ? .recognition : .ready
        return advance(active: active)
    }

    mutating func advance(active: Bool) -> Effect? {
        guard active, !waitingForCallback else { return nil }
        switch phase {
        case .microphone: waitingForCallback = true; return .askMicrophone
        case .recognition: waitingForCallback = true; return .askRecognition
        case .ready: phase = .listening; return .start
        default: return nil
        }
    }

    mutating func finish() {
        if phase == .listening { phase = .finishing }
    }

    mutating func cancel() { self = AssistantCapture() }
}

/// A TTS callback may arrive after cancel, view teardown, or a new turn.
struct AssistantClarificationVoice {
    private var ticket: (UUID,TimeInterval)?
    var waitingForSpeech: Bool { ticket != nil }
    mutating func arm(now:TimeInterval) -> UUID {
        let id=UUID()
        ticket=(id,now)
        return id
    }
    mutating func take(_ id:UUID,now:TimeInterval,allowed:Bool) -> Bool {
        guard let (asked,started)=ticket, asked==id else { return false }
        ticket=nil
        return allowed && (0...20).contains(now-started)
    }
    mutating func cancel() { ticket=nil }
}

struct AssistantDrag: Equatable {
    private(set) var moved = false
    private(set) var invalidated = false
    private(set) var offset = CGSize.zero
    private var area: CGRect?

    mutating func update(_ translation: CGSize) {
        if hypot(translation.width, translation.height) >= 9 { moved = true }
    }

    mutating func track(_ translation: CGSize, in viewport: CGRect) {
        invalidate(in:viewport)
        guard !invalidated else { return }
        area = viewport
        guard translation.width.isFinite, translation.height.isFinite else { return }
        update(translation)
        if moved { offset = translation }
    }

    mutating func invalidate(in viewport: CGRect) {
        guard let area, area != viewport else { return }
        invalidated = true
        offset = .zero
    }

    static func center(in area: CGRect, x: Double, y: Double, offset: CGSize = .zero) -> CGPoint {
        func axis(_ value: Double, _ length: CGFloat, _ delta: CGFloat) -> CGFloat {
            let margin = min(34, length / 2)
            let raw = CGFloat(value.isFinite ? value : 0.5) * length
            // Start from the position actually visible in the current layout.
            // Otherwise rotating an edge-pinned orb leaves an invisible dead zone.
            let base = min(max(raw, margin), length - margin)
            return min(max(base + delta, margin), length - margin)
        }
        return CGPoint(x: area.minX + axis(x, area.width, offset.width),
                       y: area.minY + axis(y, area.height, offset.height))
    }
}

struct AssistantConversation {
    struct Line: Identifiable {
        let id = UUID()
        let text: String
        let mine: Bool
        var source: String? = nil
        var links: [AssistantReferenceLink] = []
    }
    private(set) var history: [Line] = []
    private(set) var choices: [String] = []
    private(set) var pending = LauncherAssistantPending()
    private(set) var request: UUID?
    private var clarification = false
    private(set) var cloudFailed = false
    private(set) var proposedByGemma = false
    private(set) var requestText: String?
    private var clarificationInput: String?
    private var publicFollow: (AssistantPublicPlan,TimeInterval)?
    private var publicHelpFollow: (AssistantPublicPlan,TimeInterval)?
    private var carriedHelpContext = false
    private var publicPlan: AssistantPublicPlan?
    private var requiresNoisyConfirmation = false
    private var publicProfileTarget: AssistantPublicProfileTarget?
    var awaitingClarification:Bool { clarificationInput != nil }
    var awaitingSpokenValue:Bool {
        guard let (input,since)=publicFollow, ProcessInfo.processInfo.systemUptime-since<120 else { return false }
        return input.acceptsSpokenValue
    }
    func acceptsAutomaticVoiceReply(_ text:String) -> Bool {
        guard awaitingSpokenValue, let (input,_)=publicFollow else { return false }
        return input.withDetail(text) != nil
    }

    private func completedInput(_ text:String) -> String {
        if let (prior,since) = publicFollow, ProcessInfo.processInfo.systemUptime-since < 120,
           let next = prior.withDetail(text) { return next.phrase }
        if let prior = clarificationInput, let resumed = AssistantCatalogSlots.complete(prior,reply:text) { return resumed }
        guard let previous = clarificationInput else { return text }
        let answer = text.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:".! "))
        if let clarified = AssistantBatch.clarify(previous,with:text) { return clarified }
        if previous.lowercased().contains("с глазами") {
            if ["только открыть","открой","открыть"].contains(answer) { return "Открой помощника" }
            if ["выбрать","выбери","смени","глазастик","выбери глазастика"].contains(answer) { return "Смени вид помощника на глазастика" }
        }
        if previous.contains("100") || previous.contains("сто процентов") {
            for kind in AssistantSensitivity.allCases where answer == kind.rawValue { return kind.command }
        }
        return text
    }

    enum Outcome: Equatable {
        case perform(LauncherAssistantAction), resolve(UUID), display
    }

    mutating func send(_ text: String, skipSafe: Bool, useGemma: Bool,
                       publicProfile: AssistantPublicProfileTarget? = nil, publicPlanner: Bool = AssistantPublicPlan.enabled) -> Outcome {
        let help = publicHelpFollow.flatMap { prior,since in
            useGemma && publicPlanner && ProcessInfo.processInfo.systemUptime-since < 120
                ? prior.withHelpFollowUp(text) : nil
        }
        let completed = help?.phrase ?? completedInput(text)
        let resumesNoisyValue = publicFollow?.0.noisy==true && completed != text && help==nil
        carriedHelpContext = help != nil
        publicHelpFollow = nil
        publicFollow = nil
        let preflight = AssistantDictation.preflight(completed)
        clarificationInput = nil
        requestText = nil
        let canSkip = skipSafe && !clarification && !text.hasSuffix("?")
        clarification = false
        choices = []
        pending.cancel()
        request = nil
        history.append(Line(text: text, mine: true))
        cloudFailed = false
        proposedByGemma = false
        publicProfileTarget = nil
        publicPlan = nil
        requiresNoisyConfirmation = false
        if publicPlanner, useGemma, publicProfile == nil, let publicInput = AssistantPublicPlan(completed) {
            // Preserve the intent/ordering. Only normalized public words go to
            // this endpoint; no synthesized plan or current account information.
            publicPlan = publicInput
            requiresNoisyConfirmation = publicInput.noisy || resumesNoisyValue
            requestText = publicInput.phrase
            let id = UUID(); request = id
            return .resolve(id)
        }
        if let header = AssistantHeaderIntent.parse(text) {
            if header == .explain { show(.answer(AssistantHeaderIntent.help)); return .display }
            if header == .telegram && useGemma {
                requestText = AssistantHeaderIntent.canonical
                let ticket = UUID()
                request = ticket
                return .resolve(ticket)
            }
            show(.propose(AssistantHeaderIntent.proposal))
            return .display
        }
        if let publicProfile {
            if useGemma {
                publicProfileTarget = publicProfile
                requestText = AssistantPublicProfileIntent.wire
                let ticket = UUID()
                request = ticket
                return .resolve(ticket)
            }
            show(.propose(publicProfile.proposal))
            return .display
        }
        if text == AssistantPublicProfileIntent.wire {
            show(.clarify("Укажи точный ник игрока.",[]))
            return .display
        }
        if AssistantPublicProfileIntent.requestedName(text) != nil {
            show(.clarify("Уточни ник автора из общей ленты.",[]))
            return .display
        }
        if let window = AssistantChatWindowAction.parse(text) {
            if useGemma {
                requestText = window.phrase
                let ticket = UUID()
                request = ticket
                return .resolve(ticket)
            }
            show(.propose(window.proposal))
            return .display
        }
        if AssistantWindowReceipt.relative(text) != nil {
            show(.clarify("Какое окно и куда передвинуть?",[]))
            return .display
        }
        let input: String
        let corrected: Bool
        switch preflight {
        case .clarify(let why):
            show(.clarify(why,[]))
            return .display
        case .proceed(let phrase, let replaced):
            input = phrase
            corrected = replaced
        }
        if let question = AssistantCatalogSlots.prompt(input) {
            show(.clarify(question,[])); clarificationInput = input
            return .display
        }
        if AssistantDictation.needsPackageName(input) {
            show(.clarify("Как называется пакет? Порядок выдачи меняется. Выберем точный результат и проверим источник перед установкой.",[]))
            return .display
        }
        let clauses = AssistantBatch.parts(input)
        if clauses.contains(where:AssistantBatch.invalidGameName) {
            show(.clarify("Какой точный игровой ник сохранить? Допустимы 3–24 латинские буквы, цифры и _ без пробелов.",[]))
            clarificationInput = input
            return .display
        }
        if clauses.contains(where:AssistantBatch.ambiguousName) {
            show(.clarify("Изменить имя в игре или в чате? Для игры напиши «игровой» и точный ник без пробелов.",[]))
            clarificationInput = input
            return .display
        }
        if useGemma {
            requestText = input
            let id = UUID()
            request = id
            return .resolve(id)
        }
        let local = LauncherAssistantCore.resolve(input)
        if case .propose(let proposal) = local {
            if canSkip && !corrected, case .search(let search) = proposal.action, search.query == "Orbital Laser", search.tab == .mods {
                return .perform(proposal.action)
            }
            if canSkip && !corrected, proposal.action == .showGyroscope { return .perform(proposal.action) }
            if canSkip && !corrected, proposal.action == .benchmark(start:false) { return .perform(proposal.action) }
            if canSkip && !corrected, let safe = LauncherAssistantCore.safeProposal(proposal.action) {
                return .perform(safe.action)
            }
        }
        show(local)
        return .display
    }

    // Only the current request can append history or present a confirmation.
    mutating func receive(_ response: LauncherAssistantReply?, id: UUID) -> Bool {
        guard request == id, let wireQuestion = requestText else { return false }
        let publicInput = publicPlan
        publicPlan = nil
        // An older Worker can answer through v2 after a conclusive v3 404.
        // Match the exact legacy, redacted request that the transport used.
        let question: String
        if publicInput != nil, case .proceed(let p,_) = AssistantDictation.preflight(wireQuestion) { question = p }
        else { question = wireQuestion }
        request = nil
        requestText = nil
        if publicInput?.readOnly == true {
            // Even an older Worker negotiated after a v3 404 cannot turn a
            // question, negation, or spoken correction into an action.
            switch response {
            case .answer, .clarify: break
            default: cloudFailed = true; return false
            }
        }
        if question == AssistantHeaderIntent.canonical {
            guard case .plan(let steps) = response, steps == AssistantHeaderIntent.steps else { cloudFailed = true; return false }
            show(.propose(AssistantHeaderIntent.proposal),gemma:true)
            return true
        }
        if let target = publicProfileTarget {
            publicProfileTarget = nil
            guard question == AssistantPublicProfileIntent.wire,
                  case .plan(let steps) = response,
                  steps == AssistantPublicProfileIntent.steps else { cloudFailed = true; return false }
            show(.propose(target.proposal),gemma:true)
            return true
        }
        let checked: LauncherAssistantReply?
        switch response {
        case .sequence(let plans):
            checked = AssistantPlanWire.validateBatch(plans,for:question)
        case .plan(let steps) where steps.first?["kind"] == "capability":
            checked = publicInput?.check(steps)
        case .plan(let steps):
            checked = AssistantBatch.parts(question).count == 1 ? AssistantPlanWire(question)?.validate(steps) : nil
        case .propose(let proposal):
            // Legacy suggestions may only echo a locally verified action.
            guard !question.contains("?"),
                  case .propose(let local) = LauncherAssistantCore.resolve(question),
                  local.action == proposal.action,
                  let safe = LauncherAssistantCore.safeProposal(local.action) else {
                cloudFailed = true
                return false
            }
            checked = .propose(safe)
        case .answer, .clarify: checked = response
        case nil: checked = nil
        }
        guard let checked else { cloudFailed = true; return false }
        show(checked,gemma:true)
        if case .answer = checked, let publicInput, publicInput.readOnly, !carriedHelpContext {
            publicHelpFollow = (publicInput,ProcessInfo.processInfo.systemUptime)
        }
        if clarification {
            clarificationInput = question
            if let publicInput { publicFollow=(publicInput,ProcessInfo.processInfo.systemUptime) }
        }
        return true
    }

    private mutating func show(_ reply: LauncherAssistantReply, gemma:Bool = false) {
        let source = gemma ? "Gemma" : "Локально"
        switch reply {
        case .answer(let text):
            let links = text == AssistantHeaderIntent.help ? [] : AssistantReferenceLink.requested(history.last?.text ?? "")
            history.append(Line(text:text,mine:false,source:source,links:links))
        case .clarify(let text, let options):
            history.append(Line(text:text,mine:false,source:source))
            choices = options
            clarificationInput = history.dropLast().last?.text
            clarification = true
        case .propose(let proposal):
            proposedByGemma = gemma
            pending = LauncherAssistantPending(proposal: proposal)
        case .sequence, .plan: break // Only receive() can turn an untrusted plan into an offer.
        }
    }

    mutating func takeGemmaSafeAction() -> LauncherAssistantAction? {
        guard proposedByGemma, !requiresNoisyConfirmation, let proposal = pending.proposal,
              AssistantBatch.mayAutoRunGemma(proposal.action) else { return nil }
        return pending.confirm(proposal.id)
    }

    mutating func offerNeighbor() {
        cancel()
        show(.propose(.init(action:.neighborNews,summary:"Справа от Telegram находится «Что нового». Открыть этот раздел?")))
    }
    mutating func confirm(_ id: UUID) -> LauncherAssistantAction? { pending.confirm(id) }
    mutating func cancel() { publicFollow = nil; publicHelpFollow = nil; carriedHelpContext = false; publicPlan = nil; requiresNoisyConfirmation = false; pending.cancel(); request = nil; requestText = nil; publicProfileTarget = nil; clarificationInput = nil; clarification = false }
}

/// For switches, a partially clipped or obstructed thumb isn't a destination.
enum AssistantSwitchHit {
    static func point(in thumb:CGRect, viewport:CGSize, coveredBy obstruction:CGRect?) -> CGPoint? {
        guard !thumb.isNull, !thumb.isEmpty, !thumb.isInfinite, viewport.width > 0, viewport.height > 0,
              CGRect(origin:.zero,size:viewport).contains(thumb) else { return nil }
        if let obstruction, obstruction.intersects(thumb) { return nil }
        return CGPoint(x:thumb.midX,y:thumb.midY)
    }

    static func swipeValue(_ translation:CGSize, rightToLeft:Bool) -> Bool? {
        guard abs(translation.width) >= 16,
              abs(translation.width) > abs(translation.height) * 1.35 else { return nil }
        return (translation.width > 0) != rightToLeft
    }
}

enum AssistantVisibility {
    static func contains(_ frame: CGRect, in size: CGSize) -> Bool {
        guard !frame.isEmpty, size.width > 0, size.height > 0 else { return false }
        let visible = frame.intersection(CGRect(origin: .zero, size: size))
        return !visible.isNull && visible.width >= frame.width * 0.95
            && visible.height + 0.5 >= min(44, frame.height)
            && visible.contains(CGPoint(x: frame.midX, y: frame.midY))
    }
}

enum AssistantStyle: String, CaseIterable {
    case star, sphere, eyes, pet, calico, terrier, beacon

    static func saved(_ value: String, legacyGlow: Bool) -> Self {
        Self(rawValue: value) ?? (legacyGlow ? .sphere : .star)
    }

    var title: String {
        switch self {
        case .star: "Стеклянная звезда"
        case .sphere: "Светящийся шар"
        case .eyes: "Глазастик"
        case .pet: "Пиксельный пушистик"
        case .calico: "Кошка Ириска"
        case .terrier: "Пёс Бублик"
        case .beacon: "Полярный маяк"
        }
    }
}

struct AssistantBubbleLayout {
    let frame: CGRect
    let above: Bool
    let tail: CGFloat

    init(size: CGSize, center: CGPoint) {
        let width = min(372, max(1, size.width - 16))
        above = center.y > size.height / 2
        let space = above ? center.y : size.height - center.y
        let height = min(280, max(1, space - 50))
        let left = min(max(8, center.x - width/2), size.width - width - 8)
        let top = above ? center.y - height - 42 : center.y + 42
        frame = CGRect(x:left,y:top,width:width,height:height)
        tail = min(max(22,center.x - left),width - 22)
    }
}

// A small deterministic correction at the end of one curved approach. While
// scrolling, follow the moving target directly from the presentation position.
struct AssistantTravel {
    let control: CGPoint
    let approach: CGPoint
    let duration: Double

    init(from start: CGPoint, to end: CGPoint, following: Bool) {
        let dx = end.x - start.x, dy = end.y - start.y
        let distance = max(1,hypot(dx,dy))
        let bend = following ? 0 : min(42,distance * 0.12)
        let correction = following ? 0 : min(4,distance * 0.04)
        control = CGPoint(x:start.x + dx * 0.52 - dy / distance * bend,
                          y:start.y + dy * 0.52 + dx / distance * bend)
        approach = CGPoint(x:end.x - dx / distance * correction, y:end.y - dy / distance * correction)
        duration = following ? 0.08 : min(0.39,0.23 + Double(distance)/3200)
    }
}

// Only the Worker supplies a quota snapshot. Do not infer this value from
// local requests, health checks, the chat account or the selected artwork.
struct AssistantCloudQuota: Decodable {
    enum Unit: String, Decodable { case neurons, tokens, requests }
    let scope: String
    let period: String?
    let total: Double
    private let remaining: Double?
    private let used: Double?
    let stale: Bool?
    let unit: Unit
    let resetAt: Date
    let measuredAt: Date
    let approximate: Bool?

    func balance(at now: Date) -> Double? {
        let horizon = scope == "horizon-assistant" && unit == .requests
        guard (scope == "account" || horizon), period == "day" || (horizon && period == nil), stale != true,
              measuredAt.timeIntervalSince(now) <= (horizon ? 120 : 0),
              now < resetAt, resetAt > measuredAt, resetAt.timeIntervalSince(measuredAt) <= 86400,
              total.isFinite, total > 0 else { return nil }
        if let used {
            guard used.isFinite, (0...total).contains(used),
                  remaining == nil || abs((remaining ?? 0) + used - total) <= total.ulp * 4 else { return nil }
        }
        guard let amount = remaining ?? used.map({ total - $0 }), amount.isFinite,
              (0...total).contains(amount) else { return nil }
        if horizon && (amount.rounded() != amount || total.rounded() != total) { return nil }
        return amount
    }

    static func workerResponse(_ data:Data, at now:Date) -> Result<AssistantQuotaReport, AssistantQuotaProblem> {
        struct Header: Decodable {
            let scope: String
            let period: String?
            let status: String?
            let providerQuota: String?
            let total, remaining, used: Double?
        }
        guard let header = try? JSONDecoder().decode(Header.self,from:data),
              header.scope == "horizon-assistant" else { return .failure(.invalid) }
        if let status = header.status {
            guard status == "no_local_cap", header.period == "day", header.providerQuota == "not_reported",
                  header.total == nil, header.remaining == nil, header.used == nil else { return .failure(.invalid) }
            return .success(.noLocalCap)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { input in
            let field = try input.singleValueContainer()
            let string = try field.decode(String.self)
            let format = ISO8601DateFormatter()
            format.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
            if let time = format.date(from:string) { return time }
            format.formatOptions = [.withInternetDateTime]
            guard let time = format.date(from:string) else {
                throw DecodingError.dataCorruptedError(in:field,debugDescription:"Expected ISO 8601")
            }
            return time
        }
        guard let value = try? decoder.decode(Self.self,from:data),
              value.scope == "horizon-assistant", value.unit == .requests else { return .failure(.invalid) }
        guard value.stale != true, value.resetAt > now, value.measuredAt.timeIntervalSince(now) <= 120 else {
            return .failure(.expired)
        }
        guard value.balance(at:now) != nil else { return .failure(.invalid) }
        return .success(.snapshot(value))
    }

    var unitLabel: String {
        switch unit {
        case .neurons: "Neurons"
        case .tokens: "токенов"
        case .requests: "запросов"
        }
    }
}

struct AssistantHandoff {
    let id = UUID()
    let action: LauncherAssistantAction
}

struct AssistantHomeGate {
    private var previous: CGRect?
    mutating func observe(_ bounds: CGRect?) -> Bool {
        defer { previous = bounds }
        guard let bounds, !bounds.isEmpty else { return false }
        return previous == bounds
    }
}

enum AssistantQuotaProblem: String, Error {
    case connection = "Не удалось связаться с сервером."
    case invalid = "Не удалось прочитать данные о лимите."
    case expired = "Данные устарели или время устройства отличается. Проверь дату и время."
    case unavailable = "В этой сборке облако не настроено."
}

enum AssistantQuotaReport {
    case snapshot(AssistantCloudQuota)
    case noLocalCap
}
