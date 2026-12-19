import Foundation
import SwiftUI
import UIKit

// The engine needs a synchronous status, not synchronous UIKit mutations.
private final class HUDSession: @unchecked Sendable {
    private let lock = NSLock()
    private var nextToken: UInt64 = 0
    private var active: UInt64?
    private var value: Double = -1

    func begin(_ speed: Double) -> (UInt64?, Double) {
        lock.lock(); defer { lock.unlock() }
        guard active == nil else { return (nil, value) }
        nextToken &+= 1
        active = nextToken
        value = speed
        return (nextToken, value)
    }

    func status() -> Double {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func isActive(_ token: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return active == token
    }

    func preview(_ speed: Double, token: UInt64) {
        lock.lock(); defer { lock.unlock() }
        if active == token { value = speed }
    }

    @discardableResult
    func end(_ token: UInt64? = nil, applied: Bool = false) -> UInt64? {
        lock.lock(); defer { lock.unlock() }
        guard let current = active, token == nil || token == current else { return nil }
        active = nil
        value = applied ? 0 : -1
        return current
    }
}

private let hudSession = HUDSession()

@MainActor private enum HUDOverlay {
    private static var controller: UIHostingController<TouchEditor>?
    private static var presentedToken: UInt64?

    static func close(_ token: UInt64) {
        guard presentedToken == token else { return }
        let host = controller
        controller = nil
        presentedToken = nil
        host?.willMove(toParent: nil)
        host?.viewIfLoaded?.removeFromSuperview()
        host?.removeFromParent()
    }

    static func open(_ token: UInt64) {
        guard hudSession.isActive(token) else { return }
        if let old = presentedToken { close(old) }
        guard let window = UIApplication.shared.windows.first(where: { $0.isKeyWindow }),
              let parent = window.rootViewController else {
            hudSession.end(token)
            return
        }
        let host = UIHostingController(rootView: TouchEditor(previewSpeed: { speed in
            hudSession.preview(speed, token: token)
        }, finish: { applied in
            DispatchQueue.main.async {
                close(token)
                hudSession.end(token, applied: applied)
            }
        }))
        controller = host
        presentedToken = token
        parent.addChild(host)
        host.view.frame = parent.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.view.addSubview(host.view)
        host.didMove(toParent: parent)
    }
}

// Positive = opening/active preview, zero = applied, negative = cancelled/unavailable.
@_cdecl("pe_hud_editor")
public func peHUDEditor(_ action: Int32) -> Double {
    switch action {
    case 1:
        let saved = UserDefaults.standard.double(forKey: "peSwipeSpeed")
        let (token, value) = hudSession.begin(TouchProfile.validSpeed(saved) ? saved : 100)
        if let token {
            DispatchQueue.main.async { HUDOverlay.open(token) }
        }
        return value
    case 2:
        if let token = hudSession.end() {
            DispatchQueue.main.async { HUDOverlay.close(token) }
        }
        return -1
    default:
        return hudSession.status()
    }
}

// Persist the in-world editor's value so relaunching with the launcher
// does not overwrite the native game's newly saved sensitivity.
@_cdecl("pe_store_live_sensitivity")
public func peStoreLiveSensitivity(_ percent: Double) {
    if TouchProfile.validSpeed(percent) {
        UserDefaults.standard.set(percent, forKey: "peSwipeSpeed")
    }
}
