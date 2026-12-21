import CryptoKit
import Foundation
import Security
import SwiftUI

struct LauncherChatConfiguration: Equatable, Sendable {
    let project: URL
    let publishableKey: String

    static func load(bundle: Bundle = .main) -> Self? {
        guard let address = bundle.object(forInfoDictionaryKey:"HorizonChatURL") as? String,
              let key = bundle.object(forInfoDictionaryKey:"HorizonChatPublishableKey") as? String,
              key.hasPrefix("sb_publishable_"), key.utf8.count < 150,
              key.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0.value == 95 || $0.value == 45) }),
              let parts = URLComponents(string:address), parts.scheme == "https",
              let host = parts.host, host.split(separator:".").count == 3, host.hasSuffix(".supabase.co"),
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil, parts.path.isEmpty || parts.path == "/",
              let project = parts.url else { return nil }
        return Self(project:project,publishableKey:key)
    }

    var service: String { "dev.horizonpe.chat." + (project.host ?? "") }
}

struct LauncherChatProfile: Decodable, Equatable, Sendable {
    let user_id: UUID
    let nickname: String
    let skin_face: String?
    let custom_avatar: String?
    let custom_avatar_hd: String?
    let is_admin: Bool?
    let bubble_style: ChatBubbleStyle?
    let is_tester: Bool?
    let avatar_mode: String?
    let bio: String?
    let prefix: String?
    let is_owner: Bool?
    let capabilities: [String]?
    let chat_blocked: Bool?
}

struct ChatDMReportItem: Decodable, Identifiable, Sendable {
    let id:Int64
    let body:String
    let reason:String?
    let submitted_at:Date
}

struct LauncherChatPlayerCardData: Decodable, Sendable {
    let nickname: String
    let prefix: String?
    let skin_face: String?
    let custom_avatar: String?
    let custom_avatar_hd: String?
    let is_admin: Bool?
    let is_tester: Bool?
    let bio: String?
}

protocol LauncherChatReadable: Identifiable where ID == Int64 {
    var nickname: String { get }
    var prefix: String? { get }
    var skin_face: String? { get }
    var custom_avatar: String? { get }
    var custom_avatar_hd: String? { get }
    var is_admin: Bool? { get }
    var is_tester: Bool? { get }
    var bubble_style: ChatBubbleStyle? { get }
    var body: String { get }
    var created_at: Date { get }
    var chat_blocked: Bool? { get }
    var moderation_hidden: Bool? { get }
}

struct LauncherChatPublicMessage: Decodable, LauncherChatReadable, Sendable {
    let id: Int64
    let nickname: String
    let prefix: String?
    let skin_face: String?
    let custom_avatar: String?
    let custom_avatar_hd: String?
    let is_admin: Bool?
    let bubble_style: ChatBubbleStyle?
    let is_tester: Bool?
    let body: String
    let created_at: Date
    let chat_blocked: Bool?
    let moderation_hidden: Bool?
}

struct LauncherChatMessage: Decodable, LauncherChatReadable, Sendable {
    let id: Int64
    let user_id: UUID
    let nickname: String
    let prefix: String?
    let skin_face: String?
    let custom_avatar: String?
    let custom_avatar_hd: String?
    let is_admin: Bool?
    let bubble_style: ChatBubbleStyle?
    let is_tester: Bool?
    let body: String
    let created_at: Date
    let chat_blocked: Bool?
    let moderation_hidden: Bool?
}

struct ChatListedMessage: Decodable, Identifiable, Sendable {
    let id: Int64
    let nickname: String
    let body: String
    let created_at: Date
    let total: Int?
    let reason: String?
}

struct ChatBlockedPlayer: Decodable, Identifiable, Sendable {
    let id: UUID
    let nickname: String
}

struct ChatAdminQueue: Decodable, Sendable {
    let players: Int
    let visible: Int
    let hidden: Int
    let open_reports: Int
    let reports: [ChatListedMessage]
}

private struct ChatAuthReply: Decodable, Sendable {
    let access_token: String?
    let refresh_token: String?
    let expires_in: TimeInterval?
    let user: User?
    struct User: Decodable, Sendable { let id: UUID }

    var session: ChatSession? {
        guard let id = user?.id, let access_token, !access_token.isEmpty,
              let refresh_token, !refresh_token.isEmpty, let expires_in, expires_in > 0 else { return nil }
        return ChatSession(user:id,accessToken:access_token,refreshToken:refresh_token,
                           expires: Date().addingTimeInterval(expires_in))
    }
}

private struct ChatSession: Codable, Sendable {
    let user: UUID
    let accessToken: String
    let refreshToken: String
    let expires: Date
}

private enum ChatFailure: LocalizedError {
    case response(Int,String), transport, signature, keychain
    var errorDescription: String? {
        switch self {
        case .response(401,_), .response(_,"invalid_credentials"):
            "Не удалось войти. Проверь почту и пароль."
        case .response(_,"email_not_confirmed"):
            "Сначала подтверди почту по письму, затем войди."
        case .response(_,"chat_nickname_cooldown"):
            "Изменить ник можно раз в сутки."
        case .response(_,"chat_avatar_cooldown"):
            "Аватар можно менять раз в 30 секунд. Удалить его можно сразу."
        case .response(_,"chat_blocked"):
            "Вы заблокированы в чате"
        case .response(_,"chat_protected_target"):
            "Для этого игрока действие недоступно."
        case .response(_,"chat_send_rate_limited"):
            "Отправляешь слишком быстро. Подожди немного."
        case .response(429,_), .response(_,"54000"), .response(_,"P0002"):
            "Слишком много попыток. Попробуй чуть позже."
        case .response(_,"23505"), .response(_,"chat_nickname_taken"):
            "Этот ник уже занят."
        case .response(_,"22023"), .response(_,"chat_invalid_nickname"), .response(_,"chat_invalid_message"):
            "Проверь формат ника или длину сообщения."
        case .response(404,_):
            "Сервис чата ещё не настроен."
        case .response(403,_):
            "Действие недоступно для этого аккаунта."
        case .response:
            "Чат не принял запрос. Попробуй ещё раз."
        case .transport:
            "Нет соединения с чатом. Проверь интернет."
        case .signature:
            "Не удалось прочитать ответ чата."
        case .keychain:
            "Не удалось сохранить вход на устройстве."
        }
    }

    var guestFeedUnavailable: Bool {
        switch self {
        case .response(401,_), .response(403,_), .response(404,_): return true
        default: return false
        }
    }

    var isUnauthorized: Bool {
        switch self {
        case .response(401,_), .response(_,"refresh_token_not_found"),
             .response(_,"refresh_token_already_used"), .response(_,"session_not_found"):
            return true
        default:
            return false
        }
    }
}

private final class ChatNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = ChatNoRedirect()
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct ChatTransport: Sendable {
    let config: LauncherChatConfiguration
    private static let network: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.timeoutIntervalForRequest = 18
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration:c,delegate:ChatNoRedirect.shared,delegateQueue:nil)
    }()
    private struct ServiceError: Decodable { let code: String?; let error_code: String?; let message: String? }

    func request(_ segments: [String], query: [URLQueryItem] = [],
                 body: Data, bearer: String? = nil) async throws -> Data {
        guard var url = URLComponents(url:config.project,resolvingAgainstBaseURL:false) else {
            throw ChatFailure.signature
        }
        url.path = "/" + segments.joined(separator:"/")
        if !query.isEmpty { url.queryItems = query }
        guard let address = url.url else { throw ChatFailure.signature }
        var request = URLRequest(url:address)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(config.publishableKey,forHTTPHeaderField:"apikey")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        if let bearer { request.setValue("Bearer " + bearer,forHTTPHeaderField:"Authorization") }
        let (bytes,response): (Data, URLResponse)
        do { (bytes,response) = try await Self.network.data(for:request) }
        catch is CancellationError { throw CancellationError() }
        catch let e as URLError where e.code == .cancelled { throw CancellationError() }
        catch { throw ChatFailure.transport }
        guard let reply = response as? HTTPURLResponse, reply.url?.host == config.project.host,
              bytes.count <= 512_000 else { throw ChatFailure.signature }
        guard (200..<300).contains(reply.statusCode) else {
            let code = try? JSONDecoder().decode(ServiceError.self,from:bytes)
            let chatCode=code?.message.flatMap { $0.hasPrefix("chat_") ? $0 : nil }
            throw ChatFailure.response(reply.statusCode,code?.error_code ?? chatCode ?? code?.code ?? "")
        }
        return bytes
    }

    func decode<T:Decodable>(_ type:T.Type, from data:Data) throws -> T {
        let decoder=JSONDecoder()
        decoder.dateDecodingStrategy = .custom { input in
            let field = try input.singleValueContainer()
            let raw = try field.decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds:true).parse(raw) { return date }
            if let date = try? Date.ISO8601FormatStyle().parse(raw) { return date }
            throw DecodingError.dataCorruptedError(in:field,debugDescription:"Expected an ISO 8601 timestamp.")
        }
        do { return try decoder.decode(type,from:data) }
        catch { throw ChatFailure.signature }
    }
}

private enum ChatKeychain {
    static func lookup(_ service:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,
         kSecAttrAccount as String:"session",kSecAttrSynchronizable as String:false]
    }
    static func read(_ service:String) -> ChatSession? {
        var query=lookup(service)
        query[kSecReturnData as String]=true
        query[kSecMatchLimit as String]=kSecMatchLimitOne
        var item:CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&item) == errSecSuccess,
              let data=item as? Data else { return nil }
        return try? JSONDecoder().decode(ChatSession.self,from:data)
    }
    static func write(_ value:ChatSession, service:String) throws {
        let query=lookup(service), data=try JSONEncoder().encode(value)
        let updated=SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else { throw ChatFailure.keychain }
        var item=query
        item[kSecValueData as String]=data
        item[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary,nil) == errSecSuccess else { throw ChatFailure.keychain }
    }
    static func clear(_ service:String) {
        SecItemDelete(lookup(service) as CFDictionary)
    }
}

@MainActor final class LauncherChatModel: ObservableObject {
    @Published private(set) var signedIn = false
    @Published private(set) var profile: LauncherChatProfile?
    @Published private(set) var profileResolved = false
    @Published private(set) var messages: [LauncherChatMessage] = []
    @Published private(set) var pendingMessage: String?
    private var lastAcknowledgedWrite: UUID?
    enum GuestFeed { case loading, ready([LauncherChatPublicMessage]), retry, unavailable }
    @Published private(set) var guestFeed: GuestFeed = .loading
    @Published private(set) var working = false
    @Published private(set) var feedRefreshing = false
    @Published private(set) var feedIssue: String?
    private var feedRequest: UUID?
    @Published private(set) var hasOlderPage = false
    @Published private(set) var beforePageID: Int64?
    @Published private(set) var pageAvatarHD: [Int64:String] = [:]
    @Published private(set) var socialSnapshot: ChatSocialSnapshot?
    @Published var draft = ""
    @Published private var adminDenied = false
    @Published private var postingDenied = false
    var chatBlocked: Bool { signedIn && (postingDenied || profile?.chat_blocked == true) }
    var canModerate: Bool { signedIn && !adminDenied && profile?.is_admin == true && profile?.user_id == myID }
    private var profileWrite = UUID()
    @Published var note: String?
    @Published var problem: String?
    private var session: ChatSession?
    private var refresh: Task<ChatSession, Error>?
    private var generation = UUID()
    private let transport: ChatTransport?
    var configured: Bool { transport != nil }
    var myID: UUID? { session?.user }

    init(config:LauncherChatConfiguration? = LauncherChatConfiguration.load()) {
        self.transport=config.map { ChatTransport(config:$0) }
        session=config.flatMap { ChatKeychain.read($0.service) }
        signedIn=session != nil
    }

    func authenticate(email:String, password:String, registering:Bool) async {
        guard let transport, !working else { return }
        let address=email.trimmingCharacters(in:.whitespacesAndNewlines)
        guard address.contains("@"), address.utf8.count <= 254,
              (registering ? password.count >= 8 : !password.isEmpty), password.utf8.count <= 1024 else {
            problem="Проверь почту. Для регистрации нужно не меньше 8 символов в пароле."
            return
        }
        working=true; note=nil; problem=nil
        defer { working=false }
        do {
            let body=try JSONEncoder().encode(["email":address,"password":password])
            let route=registering ? "signup" : "token"
            let query=registering ? [] : [URLQueryItem(name:"grant_type",value:"password")]
            let data=try await transport.request(["auth","v1",route],query:query,body:body)
            try Task.checkCancellation()
            let reply=try transport.decode(ChatAuthReply.self,from:data)
            if let value=reply.session {
                try keep(value)
                try await loadProfile()
            } else if registering {
                note="Подтверди почту по письму и войди."
            } else { throw ChatFailure.signature }
        } catch is CancellationError {} catch { problem=error.localizedDescription }
    }

    static let googleCallback = "dev.horizonpe.chat://oauth/callback"
    static let googleScheme = "dev.horizonpe.chat"

    private enum GoogleStep {
        case preparation, browser, callback, exchange, response, storage
    }

    private enum GoogleCallbackIssue: Error {
        case url, payload, denied, verification, expired, service, rejected
    }

    private static func googleFailureMessage(_ error:Error, step:GoogleStep) -> String {
        if let callback=error as? GoogleCallbackIssue {
            switch callback {
            case .url: return "Ссылка входа вернула не тот адрес приложения. (G2-U)"
            case .payload: return "Ответ входа не содержит корректного кода. (G2-P)"
            case .denied: return "Google не разрешил вход. Проверь выбранный аккаунт. (G2-D)"
            case .verification: return "Подтверди почту в аккаунте Google. (G2-V)"
            case .expired: return "Попытка входа истекла. Начни вход заново. (G2-T)"
            case .service: return "Сервис входа вернул ошибку. (G2-S)"
            case .rejected: return "Сервис входа отклонил возврат. (G2-R)"
            }
        }
        if let failure=error as? ChatFailure {
            switch failure {
            case .transport: return "Не удалось связаться с сервером входа. Проверь интернет. (G3)"
            case .keychain: return "iPhone не смог сохранить вход. Попробуй снова на разблокированном устройстве. (G5)"
            case .response(429,_): return "Слишком много попыток входа. Подожди немного. (G3)"
            case .response(_,"flow_state_expired"), .response(_,"flow_state_not_found"):
                return "Попытка входа истекла. Начни вход заново. (G3)"
            case .response(500...599,_): return "Сервис входа временно не отвечает. Попробуй позже. (G3)"
            default: break
            }
        }
        switch step {
        case .preparation: return "Не удалось подготовить вход. (G0)"
        case .browser: return "Не удалось открыть окно Google. (G1)"
        case .callback: return "Приложение не приняло ответ от входа. (G2)"
        case .exchange: return "Сервис входа не подтвердил запрос. Попробуй ещё раз. (G3)"
        case .response: return "Сервис входа не вернул данные аккаунта. (G4)"
        case .storage: return "Не удалось сохранить вход на iPhone. (G5)"
        }
    }

    func authenticateGoogle(present: (URL, String) async throws -> URL) async {
        guard let transport, !working, !signedIn else { return }
        working = true; note = nil; problem = nil
        defer { working = false }
        let epoch = generation
        var step = GoogleStep.preparation
        do {
            var bytes = Data(count:32)
            let status = bytes.withUnsafeMutableBytes { raw -> OSStatus in
                guard let address = raw.baseAddress else { return errSecParam }
                return SecRandomCopyBytes(kSecRandomDefault,raw.count,address)
            }
            guard status == errSecSuccess else { throw ChatFailure.signature }
            let verifier = Self.base64URL(bytes)
            let challenge = Self.base64URL(Data(SHA256.hash(data:Data(verifier.utf8))))
            guard var request = URLComponents(url:transport.config.project,resolvingAgainstBaseURL:false) else {
                throw ChatFailure.signature
            }
            request.path = "/auth/v1/authorize"
            request.queryItems = [URLQueryItem(name:"provider",value:"google"),
                                  URLQueryItem(name:"redirect_to",value:Self.googleCallback),
                                  URLQueryItem(name:"code_challenge",value:challenge),
                                  URLQueryItem(name:"code_challenge_method",value:"s256"),
                                  URLQueryItem(name:"prompt",value:"select_account")]
            guard let url = request.url else { throw ChatFailure.signature }
            step = .browser
            let returned = try await present(url,Self.googleScheme)
            try Task.checkCancellation()
            guard epoch == generation, !signedIn else { return }
            step = .callback
            let code = try Self.googleCode(from:returned)
            let payload = try JSONEncoder().encode(["auth_code":code,"code_verifier":verifier])
            step = .exchange
            let data = try await transport.request(["auth","v1","token"],
                query:[URLQueryItem(name:"grant_type",value:"pkce")],body:payload)
            try Task.checkCancellation()
            guard epoch == generation, !signedIn else { return }
            step = .response
            guard let session = try transport.decode(ChatAuthReply.self,from:data).session else {
                throw ChatFailure.signature
            }
            step = .storage
            try keep(session)
        } catch is CancellationError {} catch {
            if epoch == generation { problem=Self.googleFailureMessage(error,step:step) }
        }
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of:"+",with:"-")
            .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }

    static func googleCode(from returned: URL) throws -> String {
        guard returned.absoluteString.utf8.count <= 4096,
              let callback = URLComponents(url:returned,resolvingAgainstBaseURL:false),
              callback.scheme == googleScheme, callback.percentEncodedHost == "oauth",
              callback.percentEncodedPath == "/callback", callback.user == nil,
              callback.password == nil, callback.port == nil else { throw GoogleCallbackIssue.url }
        guard let items=callback.queryItems, !items.isEmpty else { throw GoogleCallbackIssue.payload }
        if !items.contains(where:{$0.name == "code"}) {
            let knownNames: Set<String> = ["error", "error_code", "error_description"]
            guard items.allSatisfy({knownNames.contains($0.name)}),
                  Set(items.map(\.name)).count == items.count,
                  items.contains(where:{ ($0.name == "error" || $0.name == "error_code") && !($0.value ?? "").isEmpty })
            else { throw GoogleCallbackIssue.payload }
            // Supabase may repeat provider errors in the fragment (incl. sb=).
            // Never use a fragment in successful login or expose its contents.
            let errorCode=items.first(where:{$0.name == "error_code"})?.value
            let basicError=items.first(where:{$0.name == "error"})?.value
            switch errorCode {
            case "provider_email_needs_verification": throw GoogleCallbackIssue.verification
            case "flow_state_expired", "flow_state_not_found", "flow_state_already_used", "bad_oauth_state":
                throw GoogleCallbackIssue.expired
            default:
                switch basicError {
                case "access_denied": throw GoogleCallbackIssue.denied
                case "server_error", "temporarily_unavailable": throw GoogleCallbackIssue.service
                default: throw GoogleCallbackIssue.rejected
                }
            }
        }
        // OAuth codes are opaque. Ignore unknown response metadata, but never accept
        // alternative credentials, mixed error responses, or conflicting codes.
        let errorNames: Set<String> = ["error", "error_code", "error_description", "error_uri"]
        let credentialNames: Set<String> = ["access_token", "refresh_token", "id_token",
                                           "provider_token", "provider_refresh_token", "token"]
        let codes=items.filter { $0.name == "code" }
        let fragment=callback.percentEncodedFragment ?? ""
        guard fragment.isEmpty || fragment == "sb=",
              !items.contains(where: {
                  let name=$0.name.lowercased()
                  return errorNames.contains(name) || credentialNames.contains(name) ||
                         (name == "code" && $0.name != "code")
              }),
              codes.count == 1, let code=codes[0].value, !code.isEmpty, code.utf8.count <= 1024,
              code.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw GoogleCallbackIssue.payload }
        return code
    }

    private func keep(_ value:ChatSession) throws {
        guard let transport else { throw ChatFailure.signature }
        try ChatKeychain.write(value,service:transport.config.service)
        session=value
        if !signedIn {
            guestFeed = .loading; profileResolved=false
            beforePageID=nil; hasOlderPage=false; pageAvatarHD=[:]
        }
        signedIn=true
    }

    private func access() async throws -> String {
        guard let transport, let value=session else { throw ChatFailure.response(401,"") }
        if value.expires.timeIntervalSinceNow > 60 { return value.accessToken }
        let epoch=generation
        if let refresh { return try await refresh.value.accessToken }
        let job=Task { () throws -> ChatSession in
            let body=try JSONEncoder().encode(["refresh_token":value.refreshToken])
            let data=try await transport.request(["auth","v1","token"],
                query:[URLQueryItem(name:"grant_type",value:"refresh_token")],body:body)
            guard let next=try transport.decode(ChatAuthReply.self,from:data).session,
                  next.user == value.user else { throw ChatFailure.signature }
            return next
        }
        refresh=job
        defer { if generation == epoch { refresh=nil } }
        do {
            let next=try await job.value
            guard generation == epoch else { throw CancellationError() }
            try keep(next)
            return next.accessToken
        } catch let failure as ChatFailure where failure.isUnauthorized {
            if generation == epoch { signOut(); problem="Сеанс закончился. Войди снова." }
            throw failure
        }
    }

    func signOut(revoke:Bool = false) {
        let oldSession=session
        generation=UUID()
        refresh?.cancel()
        refresh=nil
        if let transport { ChatKeychain.clear(transport.config.service) }
        session=nil; signedIn=false; profile=nil; messages=[]; draft=""; problem=nil; note=nil
        adminDenied=false; postingDenied=false; profileWrite=UUID()
        guestFeed = .loading; feedIssue=nil; feedRequest=nil; feedRefreshing=false; profileResolved=false
        pendingMessage=nil; lastAcknowledgedWrite=nil
        beforePageID=nil; hasOlderPage=false; pageAvatarHD=[:]
        socialSnapshot=nil
        if revoke, let oldSession, let transport {
            Task {
                _ = try? await transport.request(["auth","v1","logout"],
                    query:[URLQueryItem(name:"scope",value:"local")],
                    body:Data("{}".utf8),bearer:oldSession.accessToken)
            }
        }
    }

    private func rpc<T:Decodable, B:Encodable>(_ name:String, body:B, as type:T.Type) async throws -> T {
        guard let transport else { throw ChatFailure.signature }
        let epoch=generation
        let key=try await access()
        try Task.checkCancellation()
        guard epoch == generation else { throw CancellationError() }
        let bytes: Data
        do {
            bytes=try await transport.request(["rest","v1","rpc",name],body:JSONEncoder().encode(body),bearer:key)
        } catch {
            guard epoch == generation else { throw CancellationError() }
            throw error
        }
        try Task.checkCancellation()
        guard epoch == generation else { throw CancellationError() }
        return try transport.decode(type,from:bytes)
    }

    func gameInvite<T:Decodable>(_ action:String, ref:UUID, peer:UUID? = nil,
                                  kind:String? = nil, route:String? = nil, id:Int64? = nil) async throws -> T {
        try await rpc("game_invite",body:GameInput(p_action:action,p_ref:ref,p_peer:peer,
            p_kind:kind,p_route:route,p_id:id),as:T.self)
    }

    func cancelWorldInvite(_ ref:UUID) async throws {
        let _:Bool = try await rpc("cancel_world_invite",body:["p_ref":ref],as:Bool.self)
    }

    private struct GameInput: Encodable {
        let p_action:String
        let p_ref:UUID
        let p_peer:UUID?
        let p_kind:String?
        let p_route:String?
        let p_id:Int64?
    }

    private struct SocialInput: Encodable {
        let p_action: String
        let p_peer: UUID?
        let p_text: String?
        let p_id: Int64?
        let p_answer: String?
    }

    func social<Result:Decodable>(_ action:String,peer:UUID? = nil,text:String? = nil,
                                  id:Int64? = nil,answer:String? = nil) async throws -> Result {
        do {
            return try await rpc("chat_social",
                body:SocialInput(p_action:action,p_peer:peer,p_text:text,p_id:id,p_answer:answer),as:Result.self)
        } catch ChatFailure.response(403,_) {
            throw ChatSocialFailure.unavailable
        } catch ChatFailure.response(404,"PGRST202") {
            throw ChatSocialFailure.notConfigured
        }
    }

    private struct StyledHistoryInput: Encodable {
        let p_peer:UUID
        let p_before_id:Int64?
    }

    func styledSocialHistory(peer:UUID,before:Int64?) async throws -> ChatSocialHistoryPage {
        do {
            return try await rpc("chat_social_history_styled",
                body:StyledHistoryInput(p_peer:peer,p_before_id:before),as:ChatSocialHistoryPage.self)
        } catch ChatFailure.response(404,"PGRST202") {
            let messages:[ChatSocialPost]=try await social("history",peer:peer,id:before)
            return ChatSocialHistoryPage(messages:messages,mine:nil,peer:nil)
        } catch ChatFailure.response(403,_) {
            throw ChatSocialFailure.unavailable
        }
    }

    private struct DMReportInput: Encodable {
        let p_message_id:Int64
        let p_reason:String?
    }

    private struct DMReportPageInput: Encodable {
        let p_before_id:Int64?
    }

    func reportPrivateMessage(_ id:Int64,reason:String) async throws -> Bool {
        let note=reason.trimmingCharacters(in:.whitespacesAndNewlines)
        return try await rpc("chat_report_dm",
            body:DMReportInput(p_message_id:id,p_reason:note.isEmpty ? nil : note),as:Bool.self)
    }

    func canReviewPrivateReports() async -> Bool {
        (try? await rpc("chat_dm_report_access",body:[String:String](),as:Bool.self)) == true
    }

    func privateReports(before:Int64?) async throws -> [ChatDMReportItem] {
        try await rpc("chat_dm_reports",body:DMReportPageInput(p_before_id:before),as:[ChatDMReportItem].self)
    }

    func reviewPrivateReport(_ id:Int64) async throws -> Bool {
        try await rpc("chat_review_dm_report",body:["p_report_id":id],as:Bool.self)
    }

    func refreshSocial() async throws {
        guard signedIn else { return }
        let next:ChatSocialSnapshot=try await social("snapshot")
        try Task.checkCancellation()
        socialSnapshot=next
    }

    private func loadProfile() async throws {
        let write=profileWrite
        let next=try await rpc("chat_get_profile",body:[String:String](),as:LauncherChatProfile?.self)
        guard write == profileWrite, next == nil || next?.user_id == myID else { return }
        acceptProfile(next)
    }

    private func acceptProfile(_ next:LauncherChatProfile?) {
        if profile != next || adminDenied || postingDenied { profileWrite=UUID() }
        if profile != next { profile=next }
        if postingDenied { postingDenied=false }
        if adminDenied { adminDenied=false }
        if !profileResolved { profileResolved=true }
    }

    func refreshAdminAccess() async throws {
        guard signedIn else { throw CancellationError() }
        try await loadProfile()
    }

    func keepHomeIdentityFresh() async {
        while signedIn && !Task.isCancelled {
            if !working {
                // An unavailable refresh should not hide or interrupt the launcher.
                do { try await loadProfile() }
                catch is CancellationError { if Task.isCancelled { return } }
                catch {}
            }
            do { try await Task.sleep(nanoseconds:60_000_000_000) } catch { return }
        }
    }

    func setNickname(_ text:String) async {
        let nick=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (3...24).contains(nick.count), !working, signedIn else { return }
        working=true; problem=nil; note=nil
        defer { working=false }
        do {
            let updated=try await rpc("chat_set_nickname",body:["p_nickname":nick],as:LauncherChatProfile.self)
            profileWrite=UUID()
            profile=updated
            profileResolved=true
            try await loadProfile()
        } catch is CancellationError {} catch { problem=error.localizedDescription }
    }

    private struct Page:Encodable {
        let p_limit: Int
        var p_before_id: Int64? = nil
        func encode(to encoder:Encoder) throws {
            enum Key:String,CodingKey { case p_before_id,p_limit }
            var keyed=encoder.container(keyedBy:Key.self)
            try keyed.encode(p_before_id,forKey:.p_before_id)
            try keyed.encode(p_limit,forKey:.p_limit)
        }
    }

    var assistantPublicProfileRows: [AssistantPublicProfileIntent.Row] {
        guard configured, signedIn, let actor = myID, profile?.user_id == actor else { return [] }
        return messages.compactMap { entry in
            guard entry.id > 0, entry.moderation_hidden != true else { return nil }
            return .init(id:entry.id,owner:entry.user_id,nickname:entry.nickname)
        }
    }

    func playerCard(_ id:Int64) async throws -> LauncherChatPlayerCardData? {
        guard id > 0 else { return nil }
        if signedIn {
            return try await rpc("chat_get_player_card",body:["p_message_id":id],
                                 as:LauncherChatPlayerCardData?.self)
        }
        guard let transport else { return nil }
        let epoch = generation
        let body = try JSONEncoder().encode(["p_message_id":id])
        let data = try await transport.request(["rest","v1","rpc","chat_get_player_card"],body:body)
        try Task.checkCancellation()
        guard epoch == generation, !signedIn else { throw CancellationError() }
        return try transport.decode(LauncherChatPlayerCardData?.self,from:data)
    }

    private func setProfileFacet(_ endpoint:String, field:String, value:String?) async {
        guard signedIn, profile != nil, !working else { return }
        let epoch = generation
        working=true; note=nil; problem=nil
        defer { working=false }
        do {
            // An explicit JSON null clears a facet; do not omit it.
            let body: [String:String?] = [field:value]
            _ = try await rpc(endpoint,body:body,as:LauncherChatProfile.self)
            profileWrite=UUID()
            try await loadProfile()
        } catch is CancellationError {} catch {
            if epoch == generation { problem="Не удалось сохранить профиль. Попробуй ещё раз." }
        }
    }

    private struct BubbleStyleRequest: Encodable {
        let p_style: ChatBubbleStyle
    }

    func saveBubbleStyle(_ style: ChatBubbleStyle) async -> Bool {
        guard signedIn, profile != nil, !working else { return false }
        let epoch=generation
        working=true; problem=nil
        defer { working=false }
        do {
            let next=try await rpc("chat_set_bubble_style",body:BubbleStyleRequest(p_style:style),
                                   as:LauncherChatProfile.self)
            guard generation == epoch, next.user_id == myID else { return false }
            acceptProfile(next)
            await invalidateModeratedFeed()
            return true
        } catch is CancellationError {} catch {
            if generation == epoch { problem=error.localizedDescription }
        }
        return false
    }

    private struct AvatarRequest: Encodable {
        let p_mode: String
        let p_pixels: String?
        let p_sync: Bool

        enum CodingKeys: String, CodingKey { case p_mode, p_pixels, p_sync }
        func encode(to encoder: Encoder) throws {
            var fields=encoder.container(keyedBy:CodingKeys.self)
            try fields.encode(p_mode,forKey:.p_mode)
            try fields.encode(p_pixels,forKey:.p_pixels) // Explicit null clears both images.
            try fields.encode(p_sync,forKey:.p_sync)
        }
    }

    @discardableResult
    func setAvatar(_ mode:String, pixels:String?, sync:Bool = false) async -> Bool {
        guard signedIn, profile != nil, !working else { return false }
        let epoch=generation
        working=true
        if !sync { problem=nil; note=nil }
        defer { working=false }
        do {
            let body=AvatarRequest(p_mode:mode,p_pixels:pixels,p_sync:sync)
            let updated=try await rpc("chat_set_avatar",body:body,as:LauncherChatProfile.self)
            profileWrite=UUID()
            profile=updated
            lastAcknowledgedWrite=UUID()
            try? await fetchMessages()
            return true
        } catch is CancellationError {} catch {
            if generation == epoch && !sync { problem=error.localizedDescription }
        }
        return false
    }

    func publishPhoto(_ photo: ChatPhotoAvatar.Prepared) async -> Bool {
        guard signedIn, profile != nil, !working else { return false }
        let epoch=generation
        working=true; problem=nil; note=nil
        defer { working=false }
        do {
            let updated=try await rpc("chat_set_photo_hd",
                body:["p_legacy":photo.legacy,"p_hd":photo.hd],as:LauncherChatProfile.self)
            guard epoch == generation, updated.user_id == myID else { return false }
            acceptProfile(updated)
            await invalidateModeratedFeed()
            return true
        } catch is CancellationError {} catch {
            if epoch == generation { problem=error.localizedDescription }
        }
        return false
    }

    func syncSkinIfEnabled() async {
        guard profile?.avatar_mode == "skin", let pixels=LauncherChatSkinFace.selectedBase64(),
              pixels != profile?.skin_face else { return }
        await setAvatar("skin",pixels:pixels,sync:true)
    }

    func clearLegacySkin() async {
        await setProfileFacet("chat_set_skin_face",field:"p_skin_face",value:nil)
    }

    func setBio(_ value:String?) async {
        await setProfileFacet("chat_set_bio",field:"p_bio",value:value)
    }

    func readWhileOpen() async {
        guard let transport else { return }
        let (signals, continuation)=AsyncStream<Void>.makeStream(bufferingPolicy:.bufferingNewest(1))
        let realtime=LauncherChatRealtime(configuration:transport.config)
        let socketJob=Task {
            await realtime.watch { _=continuation.yield(()) }
            continuation.finish()
        }
        let refreshJob=Task {
            for await _ in signals {
                do {
                    try await Task.sleep(nanoseconds:350_000_000)
                    while working || feedRequest != nil {
                        try await Task.sleep(nanoseconds:100_000_000)
                    }
                    try Task.checkCancellation()
                } catch { return }
                await refreshVisibleFeed()
            }
        }
        defer {
            socketJob.cancel()
            continuation.finish()
            refreshJob.cancel()
        }
        while !Task.isCancelled {
            if working {
                do { try await Task.sleep(nanoseconds:250_000_000) } catch { return }
                continue
            }
            await refreshVisibleFeed()
            let delay: UInt64 = feedIssue != nil ? 12_000_000_000 : (signedIn ? 5_000_000_000 : 8_000_000_000)
            do { try await Task.sleep(nanoseconds:delay) } catch { return }
        }
    }

    func refreshVisibleFeed(allowWhileWorking:Bool = false) async {
        await refreshFeedPage(before:beforePageID,allowWhileWorking:allowWhileWorking)
    }

    func loadOlderPage() async {
        guard hasOlderPage else { return }
        let oldest:Int64?
        if signedIn { oldest=messages.first?.id }
        else if case .ready(let rows)=guestFeed { oldest=rows.first?.id }
        else { oldest=nil }
        if let oldest, oldest>1 { await refreshFeedPage(before:oldest) }
    }

    func loadLatestPage() async { await refreshFeedPage(before:nil) }

    private func refreshFeedPage(before:Int64?,allowWhileWorking:Bool = false) async {
        guard configured, feedRequest == nil, allowWhileWorking || !working else { return }
        let epoch=generation, viewerSignedIn=signedIn, operation=UUID()
        feedRequest=operation; feedRefreshing=true
        defer {
            if feedRequest == operation { feedRequest=nil; feedRefreshing=false }
        }
        do {
            if viewerSignedIn {
                if profile == nil { try await loadProfile() }
                if profile != nil { try await fetchMessages(before:before,navigating:true) }
            } else {
                try await fetchGuestMessages(before:before)
            }
            try Task.checkCancellation()
            guard epoch == generation && viewerSignedIn == signedIn else { return }
            feedIssue=nil
        } catch is CancellationError {} catch {
            guard epoch == generation && viewerSignedIn == signedIn else { return }
            if viewerSignedIn {
                if let failure=error as? ChatFailure, failure.isUnauthorized {
                    signOut(); problem="Сеанс закончился. Войди снова."
                } else {
                    feedIssue="Не удалось обновить общую ленту. Нажми «Обновить сообщения»."
                }
            } else if let failure=error as? ChatFailure, failure.guestFeedUnavailable {
                if case .ready = guestFeed { feedIssue="Не удалось обновить общую ленту." }
                else { guestFeed = .unavailable; feedIssue=nil }
            } else {
                if case .ready = guestFeed { feedIssue="Не удалось обновить общую ленту." }
                else { guestFeed = .retry; feedIssue=nil }
            }
        }
    }

    private struct Cursor: Encodable {
        let p_before_id: Int64?
    }

    private struct FeedPage<Row:LauncherChatReadable & Decodable>: Decodable {
        let messages: [Row]
        let profile: LauncherChatProfile?
        let avatars: [String:String]
        let avatar_refs: [String:String]
        let has_older: Bool

        func verified(before:Int64?) throws -> ([Row],[Int64:String]) {
            let rows=try LauncherChatModel.verifyPageRows(messages,before:before)
            let ids=Set(rows.map { String($0.id) })
            guard avatars.count<=rows.count, avatar_refs.count<=rows.count,
                  avatar_refs.keys.allSatisfy({ ids.contains($0) }),
                  avatars.keys.allSatisfy({ ids.contains($0) }),
                  Set(avatar_refs.values)==Set(avatars.keys),
                  avatars.values.allSatisfy({ $0.utf8.count==21_848 }),
                  !has_older || rows.count==12 else { throw ChatFailure.signature }
            var mapped:[Int64:String]=[:]
            for (id,ref) in avatar_refs {
                guard let key=Int64(id), let avatar=avatars[ref] else { throw ChatFailure.signature }
                mapped[key]=avatar
            }
            return (rows,mapped)
        }
    }

    private nonisolated static func verifyPageRows<Row:LauncherChatReadable>(_ rows:[Row],before:Int64?) throws -> [Row] {
        guard rows.count<=12, Set(rows.map(\.id)).count==rows.count,
              rows.allSatisfy({ row in row.id>0 && (before.map { row.id<$0 } ?? true) })
        else { throw ChatFailure.signature }
        return rows.sorted { $0.id<$1.id }
    }

    private nonisolated static func pageRPCMissing(_ error: Error) -> Bool {
        if let failure=error as? ChatFailure, case .response(404,"PGRST202")=failure { return true }
        return false
    }

    private func fetchGuestMessages(before:Int64?) async throws {
        guard let transport else { return }
        let epoch=generation
        let rows:[LauncherChatPublicMessage]
        let avatars:[Int64:String]
        let older:Bool
        do {
            let request=try JSONEncoder().encode(Cursor(p_before_id:before))
            let data=try await transport.request(["rest","v1","rpc","chat_guest_page"],body:request)
            let page=try transport.decode(FeedPage<LauncherChatPublicMessage>.self,from:data)
            (rows,avatars)=try page.verified(before:before)
            older=page.has_older
        } catch where Self.pageRPCMissing(error) && before == nil {
            let data=try await transport.request(["rest","v1","rpc","chat_list_public_messages"],
                                                  body:JSONEncoder().encode(["p_limit":12]))
            let legacy=try transport.decode([LauncherChatPublicMessage].self,from:data)
            rows=try Self.verifyPageRows(legacy,before:nil)
            avatars=[:]; older=false
        }
        try Task.checkCancellation()
        guard epoch == generation, !signedIn else { return }
        guestFeed = .ready(rows)
        pageAvatarHD=avatars; beforePageID=before; hasOlderPage=older
    }

    // Read a fresh signed-in page without replacing an in-progress feed or draft.
    func assistantModerationRows() async throws -> [LauncherChatMessage] {
        guard canModerate else { throw CancellationError() }
        let cursor = beforePageID, actor = myID
        let page = try await rpc("chat_member_page",body:Cursor(p_before_id:cursor),as:FeedPage<LauncherChatMessage>.self)
        guard let current = page.profile, current.user_id == actor, actor == myID,
              beforePageID == cursor, canModerate else { throw CancellationError() }
        return try page.verified(before:cursor).0
    }

    private func fetchMessages(before:Int64? = nil,navigating:Bool = false) async throws {
        let shown=beforePageID
        let cursor=navigating ? before : shown
        let write=lastAcknowledgedWrite, version=profileWrite
        let rows:[LauncherChatMessage]
        let avatars:[Int64:String]
        let older:Bool
        var nextProfile:LauncherChatProfile?
        do {
            let page=try await rpc("chat_member_page",body:Cursor(p_before_id:cursor),
                                   as:FeedPage<LauncherChatMessage>.self)
            guard let profile=page.profile, profile.user_id == myID else { throw ChatFailure.signature }
            nextProfile=profile
            (rows,avatars)=try page.verified(before:cursor)
            older=page.has_older
        } catch where Self.pageRPCMissing(error) {
            try await loadProfile()
            let page=try await rpc("chat_list_messages",body:Page(p_limit:12,p_before_id:cursor),
                                   as:[LauncherChatMessage].self)
            rows=try Self.verifyPageRows(page,before:cursor)
            avatars=[:]; older=rows.count==12 && (rows.first?.id ?? 0)>1
        }
        try Task.checkCancellation()
        guard shown == beforePageID, write == lastAcknowledgedWrite, pendingMessage == nil else { return }
        if let nextProfile, version == profileWrite { acceptProfile(nextProfile) }
        messages=rows
        pageAvatarHD=avatars; beforePageID=cursor; hasOlderPage=older
    }

    func send(_ text:String) async -> Bool {
        let body=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !working, signedIn, !chatBlocked, beforePageID == nil, profile != nil, (1...500).contains(body.count) else { return false }
        working=true; problem=nil; note=nil
        pendingMessage=body
        defer { pendingMessage=nil; working=false }
        do {
            let message=try await rpc("chat_send_public_message",body:["p_body":body],as:LauncherChatMessage.self)
            lastAcknowledgedWrite=UUID()
            pendingMessage=nil
            if !messages.contains(where:{$0.id == message.id}) {
                messages=Array((messages + [message]).sorted { $0.id < $1.id }.suffix(12))
            }
            let epoch=generation
            Task {
                guard epoch == generation else { return }
                await refreshVisibleFeed()
            }
            return true
        } catch is CancellationError { return false }
        catch {
            if let failure=error as? ChatFailure, case .response(_,"chat_blocked") = failure {
                profileWrite=UUID()
                postingDenied=true
                pendingMessage=nil
                try? await fetchMessages()
            } else if let failure=error as? ChatFailure, case .response(404,_) = failure {
                problem="Общая отправка ещё не включена. Сообщение не отправлено."
            } else if let failure=error as? ChatFailure, case .transport = failure {
                problem="Не удалось подтвердить отправку. Обнови чат перед повтором."
            } else { problem=error.localizedDescription }
            return false
        }
    }

    private struct Report: Encodable { let p_message_id:Int64; let p_reason:String }
    private struct Hide: Encodable { let p_message_id:Int64 }
    private struct Block: Encodable { let p_user_id:UUID; let p_blocked:Bool }

    func report(_ entry:LauncherChatMessage) async {
        guard !working, entry.user_id != myID else { return }
        working=true;problem=nil;note=nil
        defer {working=false}
        do {
            if try await rpc("chat_report_message",body:Report(p_message_id:entry.id,p_reason:"other"),as:Bool.self) {
                note="Жалоба отправлена."
            } else { note="Сообщение уже недоступно." }
        } catch is CancellationError {} catch {problem=error.localizedDescription}
    }

    func block(_ entry:LauncherChatMessage) async {
        guard !working, entry.user_id != myID else { return }
        working=true;problem=nil;note=nil
        defer {working=false}
        do {
            if try await rpc("chat_set_block",body:Block(p_user_id:entry.user_id,p_blocked:true),as:Bool.self) {
                messages.removeAll { $0.user_id == entry.user_id }
                lastAcknowledgedWrite=UUID()
                note="Сообщения игрока скрыты только для тебя."
            } else { note="Профиль больше недоступен." }
        } catch is CancellationError {} catch {problem=error.localizedDescription}
    }

    func hide(_ entry:LauncherChatMessage) async {
        guard !working, signedIn else { return }
        working=true; problem=nil; note=nil
        defer { working=false }
        do {
            if try await rpc("chat_hide_message",body:Hide(p_message_id:entry.id),as:Bool.self) {
                lastAcknowledgedWrite=UUID()
                messages.removeAll { $0.id == entry.id }
                note="Сообщение скрыто для тебя."
            }
        } catch is CancellationError {} catch { problem=error.localizedDescription }
    }

    func hidden(before:Int64?) async throws -> [ChatListedMessage] {
        try await rpc("chat_list_hidden",body:["p_before_id":before],as:[ChatListedMessage].self)
    }

    func blocked(before:UUID?) async throws -> [ChatBlockedPlayer] {
        try await rpc("chat_list_blocked",body:["p_before_id":before],as:[ChatBlockedPlayer].self)
    }

    func restore(_ id:Int64) async throws {
        _ = try await rpc("chat_restore_message",body:Hide(p_message_id:id),as:Bool.self)
        lastAcknowledgedWrite=UUID()
        try await fetchMessages()
    }

    func unblock(_ id:UUID) async throws {
        _ = try await rpc("chat_set_block",body:Block(p_user_id:id,p_blocked:false),as:Bool.self)
        lastAcknowledgedWrite=UUID()
        try? await fetchMessages()
    }

    private struct Review: Encodable {
        let p_message_id: Int64
        let p_hide: Bool
    }

    func invalidateModeratedFeed(removing id:Int64? = nil) async {
        lastAcknowledgedWrite=UUID()
        if let id { messages.removeAll { $0.id == id } }
        try? await fetchMessages()
    }

    func adminRPC<T:Decodable,B:Encodable>(_ name:String, body:B, as type:T.Type) async throws -> T {
        guard canModerate else { throw ChatFailure.response(403,"") }
        let epoch=generation, rights=profile?.capabilities, owner=profile?.is_owner
        do {
            let result=try await rpc(name,body:body,as:type)
            guard canModerate, rights == profile?.capabilities, owner == profile?.is_owner else { throw CancellationError() }
            return result
        } catch let failure as ChatFailure {
            if epoch == generation, case .response(403,_) = failure {
                profileWrite=UUID()
                adminDenied=true
            }
            throw failure
        }
    }

    // Release endpoints are individually authorized. An optional migration
    // missing or owner access changing must not disable the rest of the desk.
    func releaseLaunchStats() async throws -> ReleaseLaunchStats {
        guard allows(.stats) else { throw ChatFailure.response(403,"") }
        let result=try await rpc("hpe_release_launch_stats",body:[String:String](),as:ReleaseLaunchStats.self)
        guard allows(.stats) else { throw CancellationError() }
        return result
    }

    func releaseOwnerAccounts(after:UUID?) async throws -> [ReleaseRegisteredAccount] {
        guard managesPermissions else { throw ChatFailure.response(403,"") }
        let result=try await rpc("hpe_release_owner_accounts",body:["p_after":after],as:[ReleaseRegisteredAccount].self)
        guard managesPermissions else { throw CancellationError() }
        return result
    }

    func adminQueue(before:Int64?) async throws -> ChatAdminQueue {
        try await adminRPC("chat_admin_queue",body:["p_before_id":before],as:ChatAdminQueue.self)
    }

    func review(_ id:Int64, hide:Bool) async throws -> Bool {
        let done=try await adminRPC("chat_admin_review",body:Review(p_message_id:id,p_hide:hide),as:Bool.self)
        if done && hide {
            lastAcknowledgedWrite=UUID()
            messages.removeAll { $0.id == id }
        }
        return done
    }
}
