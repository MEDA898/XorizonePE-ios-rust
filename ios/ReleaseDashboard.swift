import SwiftUI

struct ReleaseLaunchStatsCard: View {
    @ObservedObject var model: LauncherChatModel
    @State private var stats: ReleaseLaunchStats?
    @State private var ticket: UUID?
    @State private var unavailable = false

    var body: some View {
        Card {
            PanelHeading(title:"Статистика лаунчера",icon:"chart.bar.xaxis")
            if let stats {
                LabeledContent("Установки с первым онлайн-запуском",value:stats.first_online_installations.formatted())
                LabeledContent("Активные установки · 72 часа",value:stats.active_installations_72h.formatted())
                LabeledContent("Полученные запуски",value:stats.received_unique_launches.formatted())
                LabeledContent("Скачивания IPA",value:downloadLabel(stats))
                Text("Счётчики по полученным запускам. Это не число людей или скачиваний.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            } else if unavailable {
                Text("Статистика запусков пока недоступна.")
                    .font(.subheadline).accessibilityIdentifier("release-stats-unavailable")
                Text("Скачивания IPA: счётчик недоступен.").font(.footnote).foregroundStyle(PanelLook.dim)
            } else if ticket != nil {
                ProgressView("Получаю статистику…")
            }
            Button("Обновить статистику лаунчера") { Task { await load() } }
                .disabled(ticket != nil)
        }.accessibilityIdentifier("release-launch-stats")
            .task(id:model.myID) { await load() }
            .onDisappear { ticket=nil; stats=nil; unavailable=false }
    }

    private func downloadLabel(_ stats:ReleaseLaunchStats) -> String {
        guard stats.ipa_downloads_available,let verifiedCount=stats.ipa_downloads,
              verifiedCount>=0 else { return "Счётчик недоступен" }
        return verifiedCount.formatted()
    }

    @MainActor private func load() async {
        guard model.allows(.stats),ticket == nil else { return }
        let id=UUID()
        ticket=id
        unavailable=false
        defer { if ticket==id { ticket=nil } }
        do {
            let result=try await model.releaseLaunchStats()
            guard ticket==id,!Task.isCancelled,model.allows(.stats) else { return }
            stats=result
        } catch is CancellationError {
            if ticket==id { stats=nil }
        } catch {
            guard ticket==id,!Task.isCancelled else { return }
            stats=nil; unavailable=true
        }
    }
}

/// Access is checked before requesting a page, after receiving it, and on
/// the server. No disk cache, search export or user-to-install association.
struct ReleaseOwnerDirectory: View {
    @ObservedObject var model: LauncherChatModel
    @State private var page: [ReleaseRegisteredAccount] = []
    @State private var after: UUID?
    @State private var ticket: UUID?
    @State private var loaded = false
    @State private var unavailable = false

    var body: some View {
        if model.managesPermissions {
            Card {
                PanelHeading(title:"Зарегистрированные аккаунты",icon:"person.crop.rectangle.stack")
                Text("Только для владельца. Адреса не связаны с установками и скачиваниями.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
                if unavailable {
                    Text("Список аккаунтов сейчас недоступен.").font(.subheadline)
                } else if loaded && page.isEmpty {
                    Text(after == nil ? "Нет записей." : "Больше записей нет.").font(.subheadline)
                }
                ForEach(page) { row in
                    Text(verbatim:row.email).font(.subheadline).privacySensitive()
                }
                if ticket != nil { ProgressView("Получаю список…") }
                HStack {
                    Button(after == nil ? "Обновить" : "Первая страница") {
                        Task { await load(after:nil) }
                    }
                    if page.count == 50,let next=page.last?.id {
                        Spacer()
                        Button("Дальше") { Task { await load(after:next) } }
                            .accessibilityIdentifier("release-owner-next")
                    }
                }.disabled(ticket != nil)
            }.privacySensitive().accessibilityIdentifier("release-owner-accounts")
                .task(id:model.myID) { await load(after:nil) }
                .onDisappear(perform:clear)
                .onChange(of:model.managesPermissions) { _,allowed in if !allowed { clear() } }
        }
    }

    @MainActor private func clear() {
        ticket=nil; page=[]; after=nil; loaded=false; unavailable=false
    }

    @MainActor private func load(after cursor: UUID?) async {
        guard model.managesPermissions,ticket == nil else { return }
        let id=UUID()
        ticket=id
        page=[]; loaded=false; unavailable=false
        defer { if ticket==id { ticket=nil } }
        do {
            let result=try await model.releaseOwnerAccounts(after:cursor)
            guard ticket==id,!Task.isCancelled,model.managesPermissions else { return }
            page=result
            after=cursor
            loaded=true
        } catch is CancellationError {
            if ticket==id { clear() }
        } catch {
            guard ticket==id,!Task.isCancelled else { return }
            page=[]; unavailable=true
        }
    }
}
