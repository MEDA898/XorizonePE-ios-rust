import Foundation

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

struct AssistantDrag {
    private(set) var moved = false
    mutating func update(_ translation: CGSize) {
        if hypot(translation.width, translation.height) >= 9 { moved = true }
    }

    static func center(in area: CGRect, x: Double, y: Double, offset: CGSize = .zero) -> CGPoint {
        func axis(_ value: Double, _ length: CGFloat, _ delta: CGFloat) -> CGFloat {
            let margin = min(34, length / 2)
            let base = CGFloat(value.isFinite ? value : 0.5) * length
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
    }
    private(set) var history: [Line] = []
    private(set) var choices: [String] = []
    private(set) var pending = LauncherAssistantPending()
    private(set) var request: UUID?
    private var clarification = false

    enum Outcome: Equatable {
        case perform(LauncherAssistantAction), resolve(UUID), display
    }

    mutating func send(_ text: String, skipSafe: Bool, cloudEligible: Bool) -> Outcome {
        let canSkip = skipSafe && !clarification && !text.hasSuffix("?")
        clarification = false
        choices = []
        pending.cancel()
        request = nil
        history.append(Line(text: text, mine: true))
        let local = LauncherAssistantCore.resolve(text)
        if case .propose(let proposal) = local {
            if canSkip, case .search(let search) = proposal.action, search.query == "Orbital Laser", search.tab == .mods {
                return .perform(proposal.action)
            }
            if canSkip, proposal.action == .showGyroscope { return .perform(proposal.action) }
            if canSkip, proposal.action == .benchmark(start:false) { return .perform(proposal.action) }
            if canSkip, let safe = LauncherAssistantCore.safeProposal(proposal.action) {
                return .perform(safe.action)
            }
        } else if cloudEligible && !LauncherAssistantCore.localOnly(text) {
            let id = UUID()
            request = id
            return .resolve(id)
        }
        show(local)
        return .display
    }

    // Only the current request can append history or present a confirmation.
    mutating func receive(_ response: LauncherAssistantReply?, id: UUID) -> Bool {
        guard request == id, let question = history.last else { return false }
        request = nil
        switch response {
        case .propose(let proposal):
            let phrase = question.text.lowercased()
            guard !phrase.hasSuffix("?"), !["почему ", "как ", "что ", "зачем ", "где "].contains(where:phrase.hasPrefix),
                  let safe = LauncherAssistantCore.safeProposal(proposal.action) else {
                show(LauncherAssistantCore.resolve(question.text))
                return false
            }
            show(.propose(safe))
        case .answer(let text): show(.answer(text))
        case .clarify(let text, _):
            if case .answer(let local) = LauncherAssistantCore.resolve(question.text) { show(.answer(local)) }
            else { show(.clarify(text, [])) }
        case nil:
            show(LauncherAssistantCore.resolve(question.text))
            return false
        }
        return true
    }

    private mutating func show(_ reply: LauncherAssistantReply) {
        switch reply {
        case .answer(let text): history.append(Line(text: text, mine: false))
        case .clarify(let text, let options):
            history.append(Line(text: text, mine: false))
            choices = options
            clarification = true
        case .propose(let proposal): pending = LauncherAssistantPending(proposal: proposal)
        }
    }

    mutating func confirm(_ id: UUID) -> LauncherAssistantAction? { pending.confirm(id) }
    mutating func cancel() { pending.cancel(); request = nil }
}

enum AssistantVisibility {
    static func contains(_ frame: CGRect, in size: CGSize) -> Bool {
        guard !frame.isEmpty, size.width > 0, size.height > 0 else { return false }
        let visible = frame.intersection(CGRect(origin: .zero, size: size))
        return !visible.isNull && visible.width >= frame.width * 0.95
            && visible.height >= min(44, frame.height)
            && visible.contains(CGPoint(x: frame.midX, y: frame.midY))
    }
}

enum AssistantStyle: String, CaseIterable {
    case star, sphere, eyes, pet

    static func saved(_ value: String, legacyGlow: Bool) -> Self {
        Self(rawValue: value) ?? (legacyGlow ? .sphere : .star)
    }

    var title: String {
        switch self {
        case .star: "Стеклянная звезда"
        case .sphere: "Светящийся шар"
        case .eyes: "Глазастик"
        case .pet: "Пиксельный пушистик"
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

// Reserved for an optional server snapshot. Do not infer this value from
// local requests, health checks, the chat account or the selected artwork.
struct AssistantCloudQuota: Decodable {
    enum Unit: String, Decodable { case neurons, tokens, requests }
    let scope: String
    let period: String
    let total: Double
    private let remaining: Double?
    private let used: Double?
    let stale: Bool?
    let unit: Unit
    let resetAt: Date
    let measuredAt: Date
    let approximate: Bool

    func balance(at now: Date) -> Double? {
        guard (scope == "account" || (scope == "horizon-assistant" && unit == .requests)), period == "day", stale != true,
              measuredAt <= now, now < resetAt, resetAt.timeIntervalSince(measuredAt) <= 86400,
              total.isFinite, total > 0 else { return nil }
        if let used {
            guard used.isFinite, (0...total).contains(used),
                  remaining == nil || abs((remaining ?? 0) + used - total) <= total.ulp * 4 else { return nil }
        }
        guard let amount = remaining ?? used.map({ total - $0 }), amount.isFinite,
              (0...total).contains(amount) else { return nil }
        return amount
    }

    var unitLabel: String {
        switch unit {
        case .neurons: "Neurons"
        case .tokens: "токенов"
        case .requests: "запросов"
        }
    }
}
