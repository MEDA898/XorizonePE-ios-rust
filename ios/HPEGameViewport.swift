import UIKit

// Read only the UIView borrowed from the live winit Window handle on the main thread.
// UIScreen coordinate-space transforms can change while system screenshot UI is being
// presented. UITouch and the Metal surface use the game view/window's local axes.
@_cdecl("hpe_game_view_geometry72")
public func hpeGameViewGeometry72(_ pointer: UnsafeMutableRawPointer?,
                                   _ output: UnsafeMutablePointer<Double>?) -> Int32 {
    guard Thread.isMainThread, let pointer, let output else { return 0 }
    return MainActor.assumeIsolated {
        let view = Unmanaged<UIView>.fromOpaque(pointer).takeUnretainedValue()
        guard let window = view.window, !window.isHidden else { return 0 }
        let bounds = view.bounds, localWindow = window.bounds
        let insets = view.safeAreaInsets
        let orientation = window.windowScene?.interfaceOrientation
        let axis: Double
        if let orientation, orientation.isLandscape { axis = 1 }
        else if let orientation, orientation.isPortrait { axis = -1 }
        else { axis = 0 } // The legacy UIApplication host may not have a UIWindowScene.
        output[0] = Double(bounds.width); output[1] = Double(bounds.height)
        output[2] = Double(localWindow.width); output[3] = Double(localWindow.height)
        output[4] = Double(view.contentScaleFactor)
        output[5] = Double(insets.left); output[6] = Double(insets.top)
        output[7] = Double(insets.right); output[8] = Double(insets.bottom)
        output[9] = axis
        return 1
    }
}
