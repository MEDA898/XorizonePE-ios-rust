import SwiftUI

struct LauncherChatWindow: View {
    let look: LauncherLook
    let close: () -> Void
    @ObservedObject var model: LauncherChatModel
    let size: CGSize
    let top: CGFloat
    let bottom: CGFloat

    @State private var full = false
    @GestureState private var drag = CGSize.zero
    @AppStorage("chat.window.x") private var x = -1.0
    @AppStorage("chat.window.y") private var y = -1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = LauncherChatLayout(size:size,top:top,bottom:bottom,full:full)
        LauncherChatPanel(look:look,close:close,model:model,full:full,
                          toggleSize:{
                              withAnimation(reduceMotion ? nil : .easeInOut(duration:0.21)) { full.toggle() }
                          }, handle:grabber(layout))
            .frame(width:layout.panel.width,height:layout.panel.height)
            .accessibilityAddTraits(full ? .isModal : [])
            .position(layout.center(x:x,y:y,drag:full ? .zero : drag))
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
