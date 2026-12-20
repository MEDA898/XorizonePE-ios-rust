
// Stand-ins for Core Motion, UIKit and the Rust receiver. See scripts/test-gyro.sh.
import Foundation

enum Orientation { case landscapeLeft, landscapeRight, portrait, portraitUpsideDown, unknown }
typealias UIInterfaceOrientation = Orientation
final class Window {
    var isKeyWindow = true
    var windowScene: Window? { self }
    var interfaceOrientation = Orientation.unknown
}
final class UIApplication {
    enum State { case active, inactive }
    static let shared = UIApplication()
    let windows = [Window()]
    var applicationState = State.active
    let statusBarOrientation = Orientation.unknown
}
struct CMGyroData {
    let timestamp: Double
    let rotationRate: (x:Double,y:Double)
}
final class CMMotionManager {
    static var handler: ((CMGyroData?,Error?) -> Void)?
    var isGyroAvailable = true
    var isGyroActive = false
    var gyroUpdateInterval = 0.0
    func startGyroUpdates(to queue: OperationQueue, withHandler callback:@escaping (CMGyroData?,Error?) -> Void) {
        precondition(queue === OperationQueue.main)
        isGyroActive = true
        Self.handler = callback
    }
    func stopGyroUpdates() { isGyroActive = false; Self.handler = nil }
}
private var samples = [(Double,Double)]()
private func gyroMotion(_ yaw:Double,_ pitch:Double) { samples.append((yaw,pitch)) }

@main struct GyroTests {
    @MainActor static func main() async {
        let input = MotionInput.shared
        let app = UIApplication.shared
        let screen = app.windows[0]
        func send(_ time: Double,_ x:Double,_ y:Double) async {
            CMMotionManager.handler!(CMGyroData(timestamp:time,rotationRate:(x,y)),nil)
            await withCheckedContinuation { wait in DispatchQueue.main.async { wait.resume() } }
        }
        // Physical right and up rotations expressed in fixed device coordinates.
        let poses: [(Orientation,Double,Double,Double,Double)] = [
            (.landscapeLeft,1,0,0,1), (.landscapeRight,-1,0,0,-1),
            (.portrait,0,-1,1,0), (.portraitUpsideDown,0,1,-1,0)
        ]
        for horizontal in [false,true] {
            for vertical in [false,true] {
                input.start(true,invertHorizontal:horizontal,invertVertical:vertical)
                samples.removeAll()
                var t = 0.0
                await send(t,1,1)
                precondition(samples.isEmpty)
                for (pose,rx,ry,ux,uy) in poses {
                    screen.interfaceOrientation = pose
                    for sign in [1.0,-1.0] {
                        for up in [false,true] {
                            t += 0.02
                            await send(t,sign*(up ? ux : rx),sign*(up ? uy : ry))
                            let (yaw,pitch) = samples.last!
                            let amount = sign * 0.02 * 180 / Double.pi
                            let expectedYaw = up ? 0 : amount * (horizontal ? -1 : 1)
                            let expectedPitch = up ? amount * (vertical ? 1 : -1) : 0
                            precondition(abs(yaw-expectedYaw)<1e-8 && abs(pitch-expectedPitch)<1e-8)
                        }
                    }
                }
                precondition(samples.count == 16)
                screen.interfaceOrientation = .unknown
                await send(2,1,1)
                screen.interfaceOrientation = .landscapeLeft
                app.applicationState = .inactive
                await send(3,1,1)
                app.applicationState = .active
                await send(4,1,1)
                precondition(samples.count == 16)
                await send(5,1,1)
                precondition(abs(abs(samples.last!.0)-0.04*180/Double.pi)<1e-8)
            }
        }
        input.start(false,invertHorizontal:false,invertVertical:false)
        precondition(CMMotionManager.handler == nil)
        print("PASS 64 gyro direction/inversion cases, unknown orientation, suspension, dt cap and disable")
    }
}
