import SwiftUI
import UIKit

// Called from winit on UIApplication's main thread. Attach to the existing
// window so the text field can use its responder chain without changing scenes.
@MainActor private enum HUDOverlay {
    static var controller: UIHostingController<TouchEditor>?
    static var value: Double = -1

    static func close(_ applied: Bool) {
        controller?.willMove(toParent:nil)
        controller?.view.removeFromSuperview()
        controller?.removeFromParent()
        controller = nil
        value = applied ? 0 : -1
    }

    static func open() {
        guard controller == nil, let window = UIApplication.shared.windows.first(where: { $0.isKeyWindow }),
              let parent = window.rootViewController else { return }
        value = 100
        let saved = UserDefaults.standard.double(forKey: "peSwipeSpeed")
        if TouchProfile.validSpeed(saved) { value = saved }
        let host = UIHostingController(rootView: TouchEditor(previewSpeed: { value = $0 }, finish: { close($0) }))
        controller = host
        parent.addChild(host)
        host.view.frame = window.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(host.view)
        host.didMove(toParent:parent)
    }
}

// Positive = active preview, zero = applied, negative = cancelled/unavailable.
@_cdecl("pe_hud_editor")
public func peHUDEditor(_ action: Int32) -> Double {
    MainActor.assumeIsolated {
        if action == 1 { HUDOverlay.open() }
        if action == 2 { HUDOverlay.close(false) }
        return HUDOverlay.value
    }
}
