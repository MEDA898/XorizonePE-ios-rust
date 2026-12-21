import SwiftUI
import UIKit

struct AssistantArrow: Shape {
    let horizon: Bool
    func path(in rect: CGRect) -> Path {
        let vertices: [CGPoint] = horizon
            ? [.zero, .init(x: 0.96, y: 0.54), .init(x: 0.57, y: 0.57), .init(x: 0.33, y: 1)]
            : [.zero, .init(x: 0.81, y: 0.6), .init(x: 0.5, y: 0.6), .init(x: 0.69, y: 0.91),
               .init(x: 0.51, y: 1), .init(x: 0.32, y: 0.68), .init(x: 0.09, y: 0.91)]
        var path = Path()
        path.addLines(vertices.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
        path.closeSubpath()
        return path
    }
}

// One small, non-interactive arrow in the *existing* launcher window. A
// reference view converts each SwiftUI viewport to the same UIKit space,
// including sheet offsets and the split rail. No taps are synthesized.
@MainActor
final class AssistantPointer: ObservableObject {
    // Short local receipts only. Never store dictated text, account IDs or file paths.
    @Published private(set) var receipts: [String] = []
    func clearReceipts() { receipts = [] }
    func record(_ text:String) {
        guard !text.isEmpty, receipts.last != text else { return }
        receipts = Array((receipts + [text]).suffix(5))
    }

    static let catalogUpdate = Notification.Name("horizon.assistant.catalogUpdate")
    func reportCatalog(_ text:String) {
        record(text)
        NotificationCenter.default.post(name:Self.catalogUpdate,object:self,userInfo:["status":text])
    }

    private struct Endpoint {
        weak var view: AssistantEndpointView?
    }
    private var anchors: [AssistantTarget:Endpoint] = [:]

    func locate(_ view: AssistantEndpointView, for target: AssistantTarget) {
        anchors = anchors.filter { $0.value.view != nil }
        anchors[target] = Endpoint(view:view)
    }

    func bounds(of target: AssistantTarget, in reference: UIView?) -> CGRect? {
        guard let reference, let view = anchors[target]?.view, let window = reference.window,
              window.isKeyWindow, view.window === window, !window.isHidden, !view.bounds.isEmpty,
              view.available else { return nil }
        var parent: UIView? = view
        while let node = parent {
            if node.isHidden || node.alpha < 0.01 { return nil }
            parent = node.superview
        }
        return view.convert(view.bounds, to:reference)
    }

    private var endpoints: [AssistantTarget:Endpoint] = [:]
    func register(_ view: AssistantEndpointView, for target: AssistantTarget) {
        endpoints = endpoints.filter { $0.value.view != nil }
        endpoints[target] = Endpoint(view:view)
    }

    func invoke(_ target: AssistantTarget, action: LauncherAssistantAction) -> String? {
        guard let view = endpoints[target]?.view,
              let window = view.window, window.isKeyWindow, !window.isHidden,
              let invoke = view.invoke, view.bounds.width > 0, view.bounds.height > 0,
              window.bounds.intersects(view.convert(view.bounds,to:window)) else {
            return "Элемент больше недоступен. Действие отменено."
        }
        return invoke(action)
    }

    private weak var movedView:AssistantEndpointView?
    private var receipt:AssistantWindowReceipt?
    func forgetMovement() { receipt = nil; movedView = nil }
    func moved(_ change:AssistantChatWindowAction) {
        movedView = endpoints[.chatGrabber]?.view
        receipt = .init(movement:change,time:ProcessInfo.processInfo.systemUptime)
    }
    var lastMovement:AssistantWindowReceipt? {
        guard let movedView, movedView === endpoints[.chatGrabber]?.view,
              movedView.window?.isKeyWindow == true, let receipt,
              ProcessInfo.processInfo.systemUptime - receipt.time <= 30 else { return nil }
        return receipt
    }

    private weak var headerAnchor:AssistantEndpointView?
    private weak var newsAnchor:AssistantEndpointView?
    func bindHeader() -> Bool {
        headerAnchor = anchors[.telegram]?.view
        newsAnchor = anchors[.page(.news)]?.view
        return headerReady(news:false)
    }
    func headerReady(news:Bool) -> Bool {
        guard let headerAnchor, headerAnchor === anchors[.telegram]?.view,
              let window = headerAnchor.window, window.rootViewController?.presentedViewController == nil,
              let left = bounds(of:.telegram,in:window), window.bounds.contains(left) else { return false }
        if !news { return true }
        guard let newsAnchor, newsAnchor === anchors[.page(.news)]?.view,
              let right = bounds(of:.page(.news),in:window) else { return false }
        return AssistantHeaderLayout.adjacent(left,right,within:window.bounds)
    }

    private var arrow: UIView?
    private var ticket = UUID()
    private var step: AssistantStep?

    func move(_ step: AssistantStep, from source: UIView?, to local: CGPoint) {
        guard let source, let window = source.window, window.isKeyWindow,
              !window.isHidden, UIApplication.shared.applicationState == .active else { return }
        let point = source.convert(local, to: window)
        guard window.bounds.contains(point) else { return }
        let view: UIView
        if let arrow, arrow.window === window {
            view = arrow
        } else {
            remove()
            view = UIView(frame: CGRect(x: 0, y: 0, width: 30, height: 30))
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
            view.layer.anchorPoint = .zero
            view.layer.position = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
            let horizon = UserDefaults.standard.bool(forKey: "launcherAssistant.horizonPointer")
            let shape = CAShapeLayer()
            shape.path = AssistantArrow(horizon:horizon).path(in:view.bounds).cgPath
            shape.fillColor = (horizon ? UIColor.systemCyan : UIColor.white).cgColor
            shape.strokeColor = UIColor.black.cgColor
            shape.lineWidth = 2
            shape.lineJoin = .round
            shape.shadowOpacity = 0.5
            shape.shadowRadius = 3
            shape.shadowOffset = CGSize(width: 0,height: 2)
            view.layer.addSublayer(shape)
            window.addSubview(view)
            arrow = view
        }
        let following = self.step == step
        self.step = step
        ticket = UUID()
        window.bringSubviewToFront(view)
        guard !following || view.layer.position != point else { return }
        let start = view.layer.presentation()?.position ?? view.layer.position
        let travel = AssistantTravel(from:start, to:point, following:following)
        let path = CGMutablePath()
        path.move(to:start)
        path.addQuadCurve(to:travel.approach, control:travel.control)
        path.addLine(to:point)
        let animation = CAKeyframeAnimation(keyPath:"position")
        animation.path = path
        animation.keyTimes = [0,0.82,1]
        animation.timingFunctions = [CAMediaTimingFunction(name:.easeInEaseOut),CAMediaTimingFunction(name:.easeOut)]
        animation.duration = travel.duration
        view.layer.position = point
        view.layer.add(animation,forKey:"travel")
    }

    /// The reference view itself can move (e.g. split/rotation) even when a
    /// control's local frame is unchanged. Check the actual tip before a click.
    func aimed(_ step:AssistantStep, from source:UIView?, at local:CGPoint) -> Bool {
        guard self.step == step, let source, let window = source.window, window.isKeyWindow,
              !window.isHidden, let arrow, arrow.window === window,
              UIApplication.shared.applicationState == .active else { return false }
        let expected = source.convert(local,to:window)
        let actual = arrow.layer.presentation()?.position ?? arrow.layer.position
        return window.bounds.contains(expected) && hypot(expected.x - actual.x,expected.y - actual.y) < 1
    }

    func click() {
        guard let arrow, let window = arrow.window else { return }
        let ring = CAShapeLayer()
        ring.path = UIBezierPath(ovalIn:CGRect(x:-17,y:-17,width:34,height:34)).cgPath
        ring.position = arrow.layer.position
        ring.fillColor = UIColor.systemCyan.withAlphaComponent(0.18).cgColor
        ring.strokeColor = UIColor.white.cgColor
        ring.lineWidth = 2
        window.layer.insertSublayer(ring, below:arrow.layer)
        let expand = CABasicAnimation(keyPath:"transform.scale")
        expand.fromValue = 0.25
        expand.toValue = 1.15
        expand.duration = 0.23
        let fade = CABasicAnimation(keyPath:"opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.23
        ring.add(expand,forKey:"expand")
        ring.add(fade,forKey:"fade")
        let press = CAKeyframeAnimation(keyPath:"transform.scale")
        press.values = [1, 0.78, 1]
        press.duration = 0.20
        arrow.layer.add(press,forKey:"press")
        DispatchQueue.main.asyncAfter(deadline:.now()+0.23) { ring.removeFromSuperlayer() }
    }

    func finish() {
        let id = ticket
        UIView.animate(withDuration:0.19,delay:0.22,options:.beginFromCurrentState) {
            self.arrow?.alpha = 0
        } completion: { _ in
            if id == self.ticket { self.remove() }
        }
    }

    func remove() {
        ticket = UUID()
        step = nil
        arrow?.removeFromSuperview()
        arrow = nil
    }
}

private struct AssistantPointerKey: EnvironmentKey {
    static let defaultValue: AssistantPointer? = nil
}
extension EnvironmentValues {
    var assistantPointer: AssistantPointer? {
        get { self[AssistantPointerKey.self] }
        set { self[AssistantPointerKey.self] = newValue }
    }
}

final class AssistantReference: ObservableObject {
    weak var view: UIView?

    @MainActor var readyHomeBounds: CGRect? {
        guard let view, let window = view.window, window.isKeyWindow, !window.isHidden,
              let root = window.rootViewController, root.presentedViewController == nil,
              root.transitionCoordinator == nil, UIApplication.shared.applicationState == .active,
              window.windowScene == nil || window.windowScene?.activationState == .foregroundActive
        else { return nil }
        return window.bounds.intersection(view.convert(view.bounds,to:window))
    }
}

struct AssistantReferenceView: UIViewRepresentable {
    let reference: AssistantReference
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        reference.view = view
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

// A live endpoint is retained by its SwiftUI control. The pointer only keeps
// weak references, so a disappearing or disabled control cannot be invoked.
@MainActor
final class AssistantEndpointView: UIView {
    var available = false
    var invoke: ((LauncherAssistantAction) -> String?)?
}

// A mounted destination survives coordinate-space changes and doesn't depend
// on SwiftUI emitting a different PreferenceKey value after dismissal.
struct AssistantHomeAnchor: UIViewRepresentable {
    let target: AssistantTarget
    @Environment(\.assistantPointer) private var pointer
    @Environment(\.isEnabled) private var enabled
    func makeUIView(context: Context) -> AssistantEndpointView {
        let view = AssistantEndpointView()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: AssistantEndpointView, context: Context) {
        view.available = enabled
        pointer?.locate(view,for:target)
    }
}

private struct AssistantEndpoint: UIViewRepresentable {
    let target: AssistantTarget
    let invoke: (LauncherAssistantAction) -> String?
    @Environment(\.assistantPointer) private var pointer
    @Environment(\.isEnabled) private var enabled

    func makeUIView(context: Context) -> AssistantEndpointView {
        let view = AssistantEndpointView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: AssistantEndpointView, context: Context) {
        view.invoke = enabled ? invoke : nil
        pointer?.register(view, for:target)
    }
}

struct AssistantDepartureBlock: PreferenceKey {
    static var defaultValue: Bool { false }
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    func assistantEndpoint(_ target: AssistantTarget, _ invoke: @escaping (LauncherAssistantAction) -> String?) -> some View {
        background(AssistantEndpoint(target:target,invoke:invoke).allowsHitTesting(false))
            .assistantTarget(target)
    }
    func assistantKeepOpen(_ value: Bool) -> some View {
        preference(key:AssistantDepartureBlock.self, value:value)
    }
}

private struct AssistantTelegramButton:ViewModifier {
    @Environment(\.openURL) private var openURL
    @Environment(\.assistantPointer) private var pointer
    func body(content:Content) -> some View {
        content.assistantEndpoint(.telegram) { action in
            guard action == .telegram, let pointer, pointer.headerReady(news:false) else { return "Кнопка Telegram недоступна." }
            openURL(AssistantReferenceLink.telegram.url) { accepted in
                Task { @MainActor in
                    pointer.record(accepted ? "Ссылка передана системе." : "Система не открыла ссылку.")
                }
            }
            return nil
        }
    }
}
extension View {
    func assistantTelegramButton() -> some View { modifier(AssistantTelegramButton()) }
}
