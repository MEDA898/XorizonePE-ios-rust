import SwiftUI

struct LauncherChatWindow: View {
    let look: LauncherLook
    let close: () -> Void
    @ObservedObject var model: LauncherChatModel
    let size: CGSize
    let safeInsets: EdgeInsets
    let top: CGFloat
    let bottom: CGFloat

    @State private var full = false
    @GestureState private var drag = CGSize.zero
    @GestureState private var cornerDrag: CGFloat = 0
    @AppStorage("chat.window.x") private var x = -1.0
    @AppStorage("chat.window.y") private var y = -1.0
    @AppStorage("chat.window.width") private var savedWidth = -1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let compact = LauncherChatLayout(size:size,top:top,bottom:bottom,full:false,
                                         width:savedWidth > 0 ? CGFloat(savedWidth) : nil)
        let resizing = !full && cornerDrag != 0
        let corner = compact.resizedWidth(x:x,delta:cornerDrag)
        let layout = resizing
            ? LauncherChatLayout(size:size,top:top,bottom:bottom,full:false,width:corner.width)
            : full ? LauncherChatLayout(size:size,top:top,bottom:bottom,full:true) : compact
        let center = layout.center(x:resizing ? corner.x : x,y:y,drag:full ? .zero : drag)
        let cornerHeight: CGFloat = !full && layout.panel.height >= 178 ? 34 : 0
        ZStack(alignment:.topLeading) {
            // The panel retains the host's keyboard/notch-safe proposal. Only
            // this noninteractive backing extends to the device's physical edges.
            ChatBackdrop()
                .frame(width:layout.panel.width + (full ? safeInsets.leading + safeInsets.trailing : 0),
                       height:layout.panel.height + (full ? safeInsets.top + safeInsets.bottom : 0))
                .clipShape(RoundedRectangle(cornerRadius:full ? 0 : 23,style:.continuous))
                .position(x:center.x + (full ? (safeInsets.trailing-safeInsets.leading)/2 : 0),
                          y:center.y + (full ? (safeInsets.bottom-safeInsets.top)/2 : 0))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            LauncherChatPanel(look:look,close:close,model:model,full:full,
                              toggleSize:{
                                  withAnimation(reduceMotion ? nil : .easeInOut(duration:0.26)) { full.toggle() }
                              },handle:grabber(layout))
                .frame(width:layout.panel.width,height:layout.panel.height-cornerHeight)
                .padding(.bottom,cornerHeight)
                .overlay(alignment:.bottomTrailing) {
                    if cornerHeight > 0 { resizeCorner(compact,height:cornerHeight) }
                }
                .accessibilityAddTraits(full ? .isModal : [])
                .position(center)
        }
        .frame(width:size.width,height:size.height)
    }

    private func resizeCorner(_ layout:LauncherChatLayout,height:CGFloat) -> some View {
        func settle(_ delta:CGFloat) {
            let result=layout.resizedWidth(x:x,delta:delta)
            savedWidth=Double(result.width)
            x=result.x
        }
        return Image(systemName:"arrow.up.left.and.arrow.down.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.85))
            .frame(width:44,height:height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:3,coordinateSpace:.global)
                .updating($cornerDrag) { value,state,_ in state=value.translation.width }
                .onEnded { value in settle(value.translation.width) })
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Ширина окна чата")
            .accessibilityHint("Потяни вправо или влево за нижний правый угол")
            .accessibilityIdentifier("launcher-chat-width")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: settle(30)
                case .decrement: settle(-30)
                @unknown default: break
                }
            }
    }

    private func grabber(_ layout: LauncherChatLayout) -> some View {
        func move(_ dx: CGFloat, _ dy: CGFloat) {
            (x,y) = layout.saved(x:x,y:y,drag:CGSize(width:dx,height:dy))
        }
        return Capsule().fill(.white.opacity(0.7)).frame(width:46,height:5)
            .frame(width:78,height:44).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:3,coordinateSpace:.global)
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in move(value.translation.width,value.translation.height) })
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Переместить окно чата")
            .accessibilityIdentifier("launcher-chat-grabber")
            .accessibilityAction(named:Text("Влево")) { move(-48,0) }
            .accessibilityAction(named:Text("Вправо")) { move(48,0) }
            .accessibilityAction(named:Text("Вверх")) { move(0,-48) }
            .accessibilityAction(named:Text("Вниз")) { move(0,48) }
            .accessibilityAction(named:Text("Вернуть в центр")) { x = -1; y = -1 }
    }
}
