import SwiftUI

struct ChatBanBadge: View {
    var body: some View {
        Label("Заблокирован",systemImage:"lock.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(white:0.91)).padding(.horizontal,7).padding(.vertical,3)
            .background(.black.opacity(0.27),in:Capsule())
            .accessibilityIdentifier("chat.author.blocked")
    }
}

struct ChatModeratedPlaceholder: View {
    var body: some View {
        Label("Это сообщение скрыто модерацией",systemImage:"eye.slash")
            .font(.subheadline).fixedSize(horizontal:false,vertical:true)
            .padding(10).background(Lagoon.night.opacity(0.9),in:RoundedRectangle(cornerRadius:15))
            .frame(maxWidth:.infinity,alignment:.trailing)
            .accessibilityIdentifier("chat.message.moderated")
    }
}

struct ChatBanNotice: View {
    private var notice: some View {
        Label("Вы заблокированы в чате",systemImage:"lock.fill")
            .font(.footnote.weight(.semibold)).fixedSize(horizontal:false,vertical:true)
    }
    private var telegram: some View {
        Link(destination:URL(string:"https://t.me/HorizonePE")!) {
            Label("Открыть Telegram-канал",systemImage:"paperplane.fill")
                .font(.footnote.bold()).multilineTextAlignment(.center)
                .fixedSize(horizontal:false,vertical:true)
                .padding(.horizontal,12).frame(minHeight:44)
                .foregroundStyle(.white).background(Lagoon.play,in:Capsule())
        }.accessibilityIdentifier("chat.blocked.telegram")
    }

    var body: some View {
        ViewThatFits(in:.vertical) {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:12) { notice; telegram }
                VStack(spacing:4) { notice; telegram }
            }.fixedSize(horizontal:false,vertical:true)
            ScrollView {
                VStack(spacing:4) { notice; telegram }.frame(maxWidth:.infinity)
            }.frame(maxHeight:90)
        }
        .padding(.horizontal,8).padding(.vertical,4)
        .frame(maxWidth:.infinity).background(Lagoon.night.opacity(0.96))
        .accessibilityIdentifier("chat.blocked.notice")
    }
}

extension View {
    @MainActor func chatAdminConfirmation(model:LauncherChatModel,action:Binding<ChatAdminAction?>) -> some View {
        alert(action.wrappedValue?.title ?? "",
              isPresented:Binding(get:{ action.wrappedValue != nil },
                                  set:{ if !$0 { action.wrappedValue=nil } }),
              presenting:action.wrappedValue) { request in
            Button(request.title,role:.destructive) {
                Task { @MainActor in
                    model.problem=nil
                    model.note=nil
                    do {
                        let changed=try await model.moderate(request)
                        model.note=changed ? "Готово · \(request.nickname)" : "Действие уже выполнено или сообщение недоступно."
                    } catch is CancellationError {} catch { model.problem=error.localizedDescription }
                }
            }
            Button("Отмена",role:.cancel) {}
        } message: { Text(verbatim:$0.explanation) }
        .onChange(of:model.canModerate) { _,allowed in if !allowed { action.wrappedValue=nil } }
    }
}
