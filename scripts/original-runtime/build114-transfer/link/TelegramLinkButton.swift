import SwiftUI
import UIKit
import AuthenticationServices

// Shared by Horizon Visuals and the account's Chat Settings. No payment, new
// auth provider, local entitlement, or changes to the existing Free gate.
struct HorizonTelegramLinkButton: View {
    @ObservedObject var model: LauncherChatModel
    let identifier: String
    var refreshAutomatically = true
    @Environment(\.scenePhase) private var phase
    @State private var showing = false
    private var ru: Bool { HPELocalize.language == "ru" }
    private var connected: Bool { model.telegramConnected }

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color(red: 0.13, green: 0.63, blue: 0.90))
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .rotationEffect(.degrees(-12)).foregroundStyle(.white)
                }.frame(width: 24, height: 24).accessibilityHidden(true)
                Text(connected ? (ru ? "Telegram подключён" : "Telegram connected")
                               : (ru ? "Вход через Telegram" : "Connect Telegram"))
                    .font(.subheadline.weight(.semibold))
                Image(systemName: connected ? "checkmark.circle.fill" : "arrow.right")
                    .font(.caption.bold()).accessibilityHidden(true)
            }
            .foregroundStyle(Lagoon.night)
            .padding(.horizontal, 12)
            .frame(maxWidth: 360, minHeight: 44)
            .background(.white, in: Capsule())
        }
        .buttonStyle(FloatPress())
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier(identifier)
        .sheet(isPresented: $showing) { HorizonTelegramLinkSheet(model: model) }
        .task(id: model.myID) { if refreshAutomatically { _ = try? await model.refreshTelegramConnection() } }
        .onChange(of: phase) { _, value in
            if refreshAutomatically && value == .active { Task { _ = try? await model.refreshTelegramConnection() } }
        }
    }
}

private struct HorizonTelegramLinkSheet: View {
    @ObservedObject var model: LauncherChatModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var browser
    @State private var code: String?
    @State private var expiresAt: Date?
    @State private var codeAccount: UUID?
    @State private var working = false
    @State private var issue: String?
    @State private var copied = false
    private var ru: Bool { HPELocalize.language == "ru" }
    private var validCode: String? {
        guard codeAccount == model.myID, let code, let expiresAt, expiresAt > Date() else { return nil }
        return code
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label(ru ? "Подключить Telegram" : "Connect Telegram", systemImage: "paperplane.fill")
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(ru ? "Свяжите Telegram с вашим аккаунтом Horizon PE. Это необязательно и не влияет на доступ к Free."
                            : "Link Telegram to your Horizon PE account. This is optional and does not change Free access.")
                        .font(.subheadline)
                    if model.telegramConnected {
                        Label(ru ? "Telegram подключён" : "Telegram connected", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green).font(.headline)
                    } else if !model.signedIn {
                        Text(ru ? "Сначала войдите в аккаунт Horizon PE через Google." : "First sign in to your Horizon PE account with Google.")
                        Button(ru ? "Войти через Google" : "Sign in with Google") {
                            Task {
                                await model.authenticateGoogle { url, scheme in
                                    do { return try await browser.authenticate(using: url, callbackURLScheme: scheme) }
                                    catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                                        throw CancellationError()
                                    }
                                }
                                await refresh()
                            }
                        }.buttonStyle(.borderedProminent).disabled(model.working)
                    } else {
                        if let value = validCode {
                            Text(ru ? "1. Скопируйте одноразовый код." : "1. Copy the one-time code.")
                            Text(verbatim: value).font(.system(.footnote, design: .monospaced))
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("telegram-link-code")
                            Button(copied ? (ru ? "Скопировано" : "Copied") : (ru ? "Скопировать код" : "Copy code")) {
                                if let valid = validCode {
                                    UIPasteboard.general.setItems([["public.utf8-plain-text": valid]],
                                        options: [.localOnly: true, .expirationDate: expiresAt ?? Date()])
                                    copied = true
                                }
                            }.buttonStyle(.bordered)
                            Text(ru ? "2. Откройте @HorizonPE_bot, выберите привязку аккаунта и отправьте код только этому боту."
                                    : "2. Open @HorizonPE_bot, choose account linking and send the code only to this bot.")
                            Button {
                                guard validCode != nil, let url = URL(string: "https://t.me/HorizonPE_bot") else { return }
                                openURL(url)
                            } label: { Label(ru ? "Открыть Telegram" : "Open Telegram", systemImage: "paperplane.fill") }
                                .buttonStyle(.borderedProminent)
                            Text(ru ? "3. Вернитесь в Horizon PE и проверьте статус. Код действителен 5 минут."
                                    : "3. Return to Horizon PE and check the status. The code is valid for 5 minutes.")
                        } else {
                            Button(ru ? "Получить код" : "Get code") { Task { await issueCode() } }
                                .buttonStyle(.borderedProminent).disabled(working)
                        }
                        Button(ru ? "Проверить привязку" : "Check link") { Task { await refresh() } }
                            .buttonStyle(.bordered).disabled(working)
                    }
                    if working { ProgressView() }
                    if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
                    if let problem = model.problem, !model.signedIn { Text(problem).font(.footnote).foregroundStyle(.orange) }
                }.frame(maxWidth: 480, alignment: .leading).padding(20).frame(maxWidth: .infinity)
            }
            .navigationTitle("Telegram").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(ru ? "Готово" : "Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .task(id: model.myID) { clearCode(); await refresh() }
        .task(id: expiresAt) { await clearExpiredCode() }
        .onChange(of: phase) { _, value in if value == .active { Task { await refresh() } } }
        .onDisappear { clearCode() }
    }

    @MainActor private func clearCode() {
        code = nil; codeAccount = nil; expiresAt = nil; copied = false
    }
    @MainActor private func clearExpiredCode() async {
        guard let deadline = expiresAt, let account = codeAccount else { return }
        let delay = max(0, deadline.timeIntervalSinceNow)
        do { try await Task.sleep(for: .milliseconds(Int64(delay * 1000))) }
        catch { return }
        guard !Task.isCancelled, expiresAt == deadline, codeAccount == account, model.myID == account else { return }
        clearCode()
        issue = ru ? "Срок кода истёк. Получите новый." : "Code expired. Request a new one."
    }
    @MainActor private func refresh() async {
        guard model.signedIn, !working else { return }
        working = true; defer { working = false }
        do {
            if try await model.refreshTelegramConnection() { clearCode() }
            else if validCode == nil { clearCode() }
            issue = nil
        } catch is CancellationError {} catch {
            issue = ru ? "Не удалось проверить привязку. Попробуйте ещё раз." : "Couldn't check the link. Try again."
        }
    }
    @MainActor private func issueCode() async {
        guard !working, let account = model.myID else { return }
        working = true; defer { working = false }
        do {
            // Avoid issuing a fresh code if already linked.
            if try await model.refreshTelegramConnection() { clearCode(); issue = nil; return }
            let requestedAt = Date()
            let reply = try await model.issueTelegramLinkCode()
            guard model.myID == account, !Task.isCancelled else { return }
            let deadline = requestedAt.addingTimeInterval(TimeInterval(reply.expires_in))
            guard deadline > Date() else {
                clearCode()
                issue = ru ? "Срок кода истёк. Получите новый." : "Code expired. Request a new one."
                return
            }
            code = reply.link_code; codeAccount = account
            expiresAt = deadline
            copied = false; issue = nil
        } catch is CancellationError {} catch {
            issue = ru ? "Не удалось получить код. Проверьте интернет и повторите." : "Couldn't get a code. Check your connection and try again."
        }
    }
}

// Display-only. The sample lives only in this visible SwiftUI view; it is
// associated with one actor/session and never supplies rights to a module.
struct HorizonAccountPlanCard: View {
    @ObservedObject var model: LauncherChatModel
    @Environment(\.scenePhase) private var phase
    @State private var retry = 0
    @State private var sample: Sample?
    private var ru: Bool { HPELocalize.language == "ru" }
    private struct Key: Equatable {
        let account: UUID?
        let session: UUID
        let active: Bool
        let retry: Int
    }
    private struct Sample {
        let key: Key
        let value: HorizonPlanReport
        let at: Date
        var remainingDays: Int? = nil
    }
    private var key: Key {
        Key(account: model.signedIn ? model.myID : nil, session: model.horizonPlanSession,
            active: phase == .active, retry: retry)
    }
    private var display: HorizonPlanReport? {
        guard key.active, let s = sample, s.key == key,
              Date().timeIntervalSince(s.at) >= 0 else { return nil }
        if case .premiumUntil(let end) = s.value, end <= Date() { return nil }
        return s.value
    }
    private var title: String {
        let free = ru ? "Ваш план: Free" : "Your plan: Free"
        let base = ru ? "Базовый доступ: Free" : "Base access: Free"
        if key.account == nil { return free }
        guard let value = display else { return base }
        switch value {
        case .free: return free
        case .premiumUntil, .premiumLifetime: return ru ? "Ваш план: Premium" : "Your plan: Premium"
        case .unknown: return base
        }
    }
    private var verification: String? {
        guard key.account != nil, key.active else { return nil }
        guard let value = display else { return ru ? "Проверяем Premium…" : "Checking Premium…" }
        if value == .unknown { return ru ? "Premium не удалось проверить" : "Couldn't verify Premium" }
        return nil
    }
    private var detail: String? {
        let indefinite = ru ? "Действие: бессрочное" : "Duration: lifetime"
        // Free is the indefinite local base plan, not a local decision to grant
        // access to any module. Unknown Premium is labeled separately.
        guard let value = display else { return indefinite }
        switch value {
        case .premiumLifetime:
            return ru ? "Действие: бессрочное" : "Duration: lifetime"
        case .premiumUntil(let end):
            // Server gives full/partial days rounded up. For old replies which
            // omit that informational field, use the same rounding on expiry.
            let seconds = end.timeIntervalSinceNow
            guard seconds.isFinite, seconds > 0 else { return nil }
            let days = sample?.remainingDays ?? Int(ceil(min(seconds, 315_569_520_000) / 86_400))
            if ru { return "Истекает через: \(days) дн." }
            return "Expires in: \(days) " + (days == 1 ? "day" : "days")
        case .unknown, .free: return indefinite
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            if let verification { Text(verification).font(.footnote).foregroundStyle(.secondary) }
            if let value = display {
                Button(value == .unknown ? (ru ? "Повторить" : "Try again")
                                         : (ru ? "Обновить тариф" : "Refresh plan")) { retry &+= 1 }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20).background(Frost(radius:22))
        .accessibilityIdentifier("visuals-account-plan")
        .task(id: key) { await update(for: key) }
        .onChange(of: phase) { _, value in if value != .active { sample = nil } }
        .onDisappear { sample = nil }
    }

    @MainActor private func update(for requestKey: Key) async {
        guard !Task.isCancelled, requestKey == key else { return }
        sample = nil
        guard requestKey.active, let account = requestKey.account else { return }
        while !Task.isCancelled, requestKey == key {
            let end: Date
            do {
                let read = try await model.fetchHorizonAccountReport()
                guard !Task.isCancelled, requestKey == key, read.account == account else { return }
                sample = Sample(key: requestKey, value: read.plan, at: Date(), remainingDays: read.remainingDays)
                // No polling for Free, unknown or lifetime. Refresh on screen
                // entry, foreground, account change or the explicit button.
                guard case .premiumUntil(let deadline) = read.plan else { return }
                end = deadline
            } catch is CancellationError { return }
            catch {
                guard !Task.isCancelled, requestKey == key else { return }
                sample = Sample(key: requestKey, value: .unknown, at: Date())
                return
            }
            // Only a timed Premium report arms an expiry check, and only while
            // this screen is visible and active. Long sleeps do not make requests.
            while end > Date() {
                let delay = max(0.01, min(86_400, end.timeIntervalSinceNow))
                do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                catch { return }
                guard !Task.isCancelled, requestKey == key else { return }
            }
            guard !Task.isCancelled, requestKey == key else { return }
            sample = nil
        }
    }
}
