import SwiftUI

struct ChatDMReportForm: View {
    @ObservedObject var model: LauncherChatModel
    let message: ChatSocialPost
    let finished:(Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reason=""
    @State private var working=false
    @State private var issue:String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    Text("Владельцу на проверку уйдут только выбранное сообщение и причина, если ты её укажешь. Остальная переписка не передаётся.")
                        .font(.subheadline)
                    Text(verbatim:message.body).font(.subheadline)
                        .padding(9).frame(maxWidth:.infinity,alignment:.leading)
                        .background(ChatBubbleSurface(style:nil,mine:false))
                    TextField("Причина (необязательно)",text:$reason,axis:.vertical)
                        .textFieldStyle(.roundedBorder).lineLimit(1...4)
                        .onChange(of:reason) { _, value in
                            if value.count>300 { reason=String(value.prefix(300)) }
                        }
                    if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
                    Button("Отправить жалобу") {
                        guard !working else { return }
                        working=true; issue=nil
                        Task {
                            defer { working=false }
                            do {
                                let accepted=try await model.reportPrivateMessage(message.id,reason:reason)
                                finished(accepted)
                                dismiss()
                            } catch is CancellationError {} catch {
                                issue=error.localizedDescription
                            }
                        }
                    }.launcherAction(.panorama,primary:true).disabled(working).frame(minHeight:44)
                }.padding(16).frame(maxWidth:560).frame(maxWidth:.infinity)
            }
            .navigationTitle("Пожаловаться")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) {
                Button("Отмена") { dismiss() }.disabled(working)
            } }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(working)
    }
}

struct ChatDMReportQueue: View {
    @ObservedObject var model: LauncherChatModel
    @State private var items:[ChatDMReportItem]=[]
    @State private var working=false
    @State private var more=false
    @State private var issue:String?

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text("Жалобы на личные сообщения").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Здесь только сообщения, на которые явно пожаловался получатель. Остальная переписка недоступна.")
                .font(.footnote)
            Button("Обновить",systemImage:"arrow.clockwise") { Task { await load(reset:true) } }
                .frame(minHeight:44).disabled(working)
            if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
            else if items.isEmpty && !working { Text("Нет новых жалоб.").font(.subheadline) }
            ForEach(items) { item in
                VStack(alignment:.leading,spacing:6) {
                    Text(item.submitted_at,style:.date).font(.caption)
                    Text(verbatim:item.body).fixedSize(horizontal:false,vertical:true)
                    if let reason=item.reason {
                        Text("Причина").font(.caption.weight(.semibold))
                        Text(verbatim:reason).font(.subheadline).fixedSize(horizontal:false,vertical:true)
                    }
                    Button("Отметить рассмотренной") { Task { await review(item.id) } }
                        .frame(minHeight:44).disabled(working)
                }
                .frame(maxWidth:.infinity,alignment:.leading).padding(10)
                .background(Lagoon.night,in:RoundedRectangle(cornerRadius:10))
            }
            if more, !items.isEmpty {
                Button("Загрузить ещё") { Task { await load(reset:false) } }
                    .frame(minHeight:44).disabled(working)
            }
        }
        .task { await load(reset:true) }
    }

    private func load(reset:Bool) async {
        guard !working else { return }
        working=true; issue=nil
        defer { working=false }
        do {
            let page=try await model.privateReports(before:reset ? nil : items.last?.id)
            try Task.checkCancellation()
            items=reset ? page : items+page
            more=page.count==24
        } catch is CancellationError {} catch {
            items=[]; more=false; issue="Очередь недоступна или её не удалось загрузить."
        }
    }

    private func review(_ id:Int64) async {
        guard !working else { return }
        working=true; issue=nil
        defer { working=false }
        do {
            _ = try await model.reviewPrivateReport(id)
            try Task.checkCancellation()
            items.removeAll { $0.id==id }
        } catch is CancellationError {} catch {
            items=[]; more=false; issue="Не удалось отметить жалобу."
        }
    }
}
