import SwiftUI

struct LauncherChatWindow: View {
    let look: LauncherLook
    let presented: Bool
    let close: () -> Void
    @ObservedObject var model: LauncherChatModel
    let size: CGSize
    let safeInsets: EdgeInsets
    let top: CGFloat
    let bottom: CGFloat

    @Environment(\.assistantPointer) private var pointer
    @Binding var full: Bool
    @GestureState private var drag = CGSize.zero
    @GestureState private var cornerDrag = CGSize.zero
    @State private var motion = LauncherChatMotion()
    @State private var progress: CGFloat = 0
    @AppStorage("chat.window.height") private var savedHeight = -1.0
    @AppStorage("chat.window.x") private var x = -1.0
    @AppStorage("chat.window.y") private var y = -1.0
    @AppStorage("chat.window.width") private var savedWidth = -1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if motion.mounted {
                panel
                    .onAppear { animatePresentation() }
            }
        }
        .frame(width:size.width,height:size.height)
        .allowsHitTesting(presented)
        .accessibilityHidden(!presented)
        .onChange(of:presented,initial:true) { _, open in
            pointer?.forgetMovement()
            let alreadyMounted = motion.mounted
            motion.request(open)
            if alreadyMounted { animatePresentation() }
        }
        .onChange(of:full) { _,_ in pointer?.forgetMovement() }
        .onChange(of:size) { _,_ in pointer?.forgetMovement() }
        .onChange(of:model.myID) { _,_ in pointer?.forgetMovement() }
        .onChange(of:savedWidth) { _,_ in pointer?.forgetMovement() }
        .onChange(of:savedHeight) { _,_ in pointer?.forgetMovement() }
        .onDisappear { pointer?.forgetMovement() }
        .onChange(of:reduceMotion) { _, reduce in
            if reduce && motion.mounted { animatePresentation() }
        }
    }

    private func animatePresentation() {
        let ticket = motion.revision
        let animation: Animation? = reduceMotion ? nil : .easeInOut(duration:LauncherChatMotion.duration)
        withAnimation(animation,completionCriteria:.removed) {
            progress = motion.requested ? 1 : 0
        } completion: {
            if motion.finish(ticket) { full = false }
        }
    }

    private var panel: some View {
        let compact = LauncherChatLayout(size:size,top:top,bottom:bottom,full:false,
                                         width:savedWidth > 0 ? CGFloat(savedWidth) : nil,
                                         height:savedHeight > 0 ? CGFloat(savedHeight) : nil)
        let corner = compact.resized(x:x,y:y,delta:full ? .zero : cornerDrag)
        let layout = LauncherChatLayout(size:size,top:top,bottom:bottom,full:full,
                                        width:corner.panel.width,height:corner.panel.height)
        let center = layout.center(x:corner.x,y:corner.y,drag:full ? .zero : drag)
        let field = LauncherChatMotion.particleField(host:size,
            horizontal:safeInsets.leading+safeInsets.trailing,vertical:safeInsets.top+safeInsets.bottom)
        let dx = (safeInsets.trailing-safeInsets.leading)/2
        let dy = (safeInsets.bottom-safeInsets.top)/2
        return ZStack {
            // Only the wallpaper extends under the notch and home indicator.
            ChatBackdrop(particleField:field)
                .frame(width:layout.panel.width + (full ? safeInsets.leading + safeInsets.trailing : 0),
                       height:layout.panel.height + (full ? safeInsets.top + safeInsets.bottom : 0))
                .clipShape(RoundedRectangle(cornerRadius:full ? 0 : 23,style:.continuous))
                .offset(x:full ? dx : 0,y:full ? dy : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            LauncherChatPanel(look:look,close:close,model:model,full:full,
                              toggleSize:{
                                  withAnimation(reduceMotion ? nil : .easeInOut(duration:0.26)) { full.toggle() }
                              },handle:grabber(layout))
                .frame(width:layout.panel.width,height:layout.panel.height)
                .overlay(alignment:.bottomTrailing) {
                    if !full { resizeCorner(compact) }
                }
                .accessibilityAddTraits(full ? .isModal : [])
        }
        .frame(width:layout.panel.width,height:layout.panel.height)
        .scaleEffect(0.035 + 0.965*progress,anchor:.center)
        .opacity(Double(progress))
        .position(LauncherChatMotion.position(progress,
            from:CGPoint(x:size.width/2+dx,y:size.height/2+dy),to:center))
        .frame(width:size.width,height:size.height)
    }

    private func resizeCorner(_ layout:LauncherChatLayout) -> some View {
        func settle(_ delta:CGSize) {
            let result=layout.resized(x:x,y:y,delta:delta)
            if delta.width != 0 { savedWidth=Double(result.panel.width); x=result.x }
            if delta.height != 0 { savedHeight=Double(result.panel.height); y=result.y }
        }
        return Image(systemName:"arrow.up.left.and.arrow.down.right")
            .font(.caption.weight(.bold))
            .foregroundStyle(Lagoon.ice)
            .frame(width:26,height:26)
            .background(Lagoon.night,in:Circle())
            .overlay { Circle().strokeBorder(Lagoon.edge) }
            .frame(width:44,height:44)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:3,coordinateSpace:.global)
                .updating($cornerDrag) { value,state,_ in state=value.translation }
                .onEnded { value in settle(value.translation) })
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Размер окна чата")
            .accessibilityHint("Потяни угол по горизонтали или вертикали")
            .accessibilityIdentifier("launcher-chat-width")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: settle(CGSize(width:30,height:0))
                case .decrement: settle(CGSize(width:-30,height:0))
                @unknown default: break
                }
            }
            .accessibilityAction(named:Text("Выше")) { settle(CGSize(width:0,height:30)) }
            .accessibilityAction(named:Text("Ниже")) { settle(CGSize(width:0,height:-30)) }
            .offset(x:32,y:6)
    }

    private func grabber(_ layout: LauncherChatLayout) -> some View {
        func move(_ dx: CGFloat, _ dy: CGFloat) {
            pointer?.forgetMovement()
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
            .accessibilityAction(named:Text("Вернуть в центр")) { pointer?.forgetMovement(); x = -1; y = -1 }
            .assistantEndpoint(.chatGrabber) { action in
                guard case .chatWindow(let change) = action, let dx = change.displacement,
                      presented, motion.requested, !full, progress >= 0.99,
                      drag == .zero, cornerDrag == .zero else {
                    return "Сначала открой компактное окно чата и закончи перемещение."
                }
                guard let next = layout.shiftedX(x:x,y:y,points:dx) else {
                    return "Окно чата уже у края или нет места для перемещения."
                }
                withAnimation(reduceMotion ? nil : .easeInOut(duration:0.26)) { x = next }
                guard x == next else { return "Не удалось сохранить положение окна." }
                pointer?.moved(change)
                return nil
            }
    }
}
