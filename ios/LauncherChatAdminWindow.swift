import SwiftUI

struct LauncherChatAdminButton: View {
    @ObservedObject var model: LauncherChatModel
    let open: () -> Void

    var body: some View {
        if model.canModerate {
            Button(action:open) {
                Image(systemName:"shield.lefthalf.filled").font(.title3.weight(.medium))
                    .frame(width:44,height:44).floatingBar()
            }
            .accessibilityLabel("Админ-панель")
            .accessibilityIdentifier("launcher-chat-admin")
        }
    }
}

struct LauncherChatAdminWindow: View {
    @ObservedObject var model: LauncherChatModel
    let close: () -> Void
    let active: Bool
    var openRights = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("admin.window.x") private var x = -1.0
    @AppStorage("admin.window.y") private var y = -1.0
    @AppStorage("admin.window.width") private var width = 0.0
    @AppStorage("admin.window.height") private var height = 0.0
    @GestureState private var move = CGSize.zero
    @GestureState private var resize = CGSize.zero
    @State private var verified=false
    @State private var resuming=true
    @State private var failed=false

    private var accessKey: String {
        [model.myID?.uuidString ?? "",String(model.managesPermissions),
         model.profile?.capabilities?.joined(separator:",") ?? "legacy"].joined(separator:"/")
    }

    var body: some View {
        GeometryReader { geo in
            let layout=ChatAdminLayout(size:geo.size,preferred:CGRect(x:x,y:y,width:width,height:height))
            let rect=layout.adjusted(move:move,resize:resize)
            ZStack(alignment:.topLeading) {
                Color.black.opacity(0.38).ignoresSafeArea().onTapGesture(perform:close).accessibilityHidden(true)
                Group {
                    if verified && model.canModerate {
                        ChatAdminDesk(model:model,close:close,handle:handle(layout),size:rect.size,openRights:openRights)
                            .id(accessKey)
                            .opacity(active && !resuming ? 1 : 0)
                            .allowsHitTesting(active && !resuming)
                            .accessibilityHidden(!active || resuming)
                    } else {
                        VStack(spacing:8) {
                            if failed {
                                Text("Не удалось подтвердить доступ.").multilineTextAlignment(.center)
                                Button("Повторить") { Task { await verify() } }.launcherAction(.panorama)
                            } else { ProgressView("Проверка доступа…").tint(.white) }
                            Button("Закрыть",action:close).frame(minHeight:44)
                        }.padding(12)
                    }
                }
                .frame(width:rect.width,height:rect.height)
                .background { ChatAdminBackdrop() }
                .overlay(alignment:.bottomTrailing) { corner(layout) }
                .clipShape(RoundedRectangle(cornerRadius:23,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:23).strokeBorder(.white.opacity(0.35)).allowsHitTesting(false))
                .shadow(color:.black.opacity(0.38),radius:18,y:7)
                .position(x:rect.midX,y:rect.midY)
                .accessibilityIdentifier("launcher-chat-admin-panel")
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape,close)
            }.frame(width:geo.size.width,height:geo.size.height)
        }
        .foregroundStyle(.white).tint(Lagoon.ice).buttonStyle(FloatPress())
        .environment(\.colorScheme,.dark)
        .onAppear { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                   to:nil,from:nil,for:nil) }
        .task(id:active) {
            resuming=true
            guard active else { return }
            while !Task.isCancelled {
                await verify()
                do { try await Task.sleep(for:.seconds(5)) } catch { return }
            }
        }
        .transition(reduce ? .identity : .opacity)
    }

    private func verify() async {
        do {
            try await model.refreshAdminAccess()
            try Task.checkCancellation()
            guard model.canModerate else { close(); return }
            failed=false
            verified=true
            resuming=false
        } catch is CancellationError {} catch {
            guard !Task.isCancelled else { return }
            failed=true
            verified=false
        }
    }

    private func save(_ rect:CGRect) {
        x=Double(rect.origin.x); y=Double(rect.origin.y)
        width=Double(rect.width); height=Double(rect.height)
    }

    private func handle(_ layout:ChatAdminLayout) -> some View {
        func shift(_ dx:CGFloat,_ dy:CGFloat) {
            save(layout.adjusted(move:CGSize(width:dx,height:dy)))
        }
        return Capsule().fill(.white.opacity(0.65))
            .frame(width:36,height:4).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:3,coordinateSpace:.global)
                .updating($move) { value,state,_ in state=value.translation }
                .onEnded { value in save(layout.adjusted(move:value.translation)) })
            .accessibilityElement(children:.ignore).accessibilityLabel("Переместить окно администрирования")
            .accessibilityAction(named:Text("Влево")) { shift(-48,0) }
            .accessibilityAction(named:Text("Вправо")) { shift(48,0) }
            .accessibilityAction(named:Text("Вверх")) { shift(0,-48) }
            .accessibilityAction(named:Text("Вниз")) { shift(0,48) }
            .accessibilityAction(named:Text("По центру")) { x = -1; y = -1 }
    }

    private func corner(_ layout:ChatAdminLayout) -> some View {
        func change(_ step:CGFloat) {
            save(layout.adjusted(resize:CGSize(width:step,height:step)))
        }
        return Image(systemName:"arrow.down.right").font(.body.bold())
            .frame(width:44,height:44).background(Lagoon.night.opacity(0.93),in:Circle())
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:3,coordinateSpace:.global)
                .updating($resize) { value,state,_ in state=value.translation }
                .onEnded { value in save(layout.adjusted(resize:value.translation)) })
            .onTapGesture(count:2) { x = -1; y = -1; width=0; height=0 }
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Размер админ-панели")
            .accessibilityIdentifier("launcher-chat-admin-resize")
            .accessibilityHint("Потяните за угол или выполните двойное касание для сброса")
            .accessibilityValue("\(Int(layout.frame.width)) × \(Int(layout.frame.height))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: change(48)
                case .decrement: change(-48)
                @unknown default: break
                }
            }
            .accessibilityAction(named:Text("Сбросить размер")) { x = -1; y = -1; width=0; height=0 }
    }
}
