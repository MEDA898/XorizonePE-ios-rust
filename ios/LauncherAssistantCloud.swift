import Foundation

struct LauncherAssistantCloud {
    private static let preferenceKey = "launcherAssistant.remoteEnabled"
    private static let enabledKey = "launcherAssistant.enabled"
    private static var authorized:Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey:enabledKey)
            && AssistantChatMode.restored(defaults) == .gemma
            && defaults.bool(forKey:preferenceKey)
    }

    private static let path = "/v1/assistant"

    private static let features = Set("""
    гироскоп гироскопа гироскопом мертвая мертвую зона зону зоны рендер рендера масштаб масштаба
    графика графику картинка картинку разрешение fps ресурсы ресурсов каталог дополнения управление настройки
    чувствительность сенса сглаживание инверсия кадров частота hud яркость вид обзор
    """.split(whereSeparator:{ $0.isWhitespace }).map(String.init))
    private static let words = features.union(Set("""
    как что такое зачем почему почему-то где куда найти объясни объяснить скажи можно можешь пожалуйста мне хочу нужно сделать
    поменять изменить поставить поставь установи установить включи включить включен выключи выключить отключи отключить отключен
    открой открыть показывает работает не совсем слегка чуть очень больше меньше увеличить уменьшить выше ниже дрожит дрожание
    трясется камера чувствительнее плавно плавнее медленнее быстрее четче четкую плохая плохо четкая у меня игра в на для и
    при по если до с от без это ли что-то значение процент процентов градусов умолчанию вкл выкл тест отображается меняется
    """.split(whereSeparator:{ $0.isWhitespace }).map(String.init)))

    static var endpoint: URL? {
        guard let raw=Bundle.main.object(forInfoDictionaryKey:"HorizonAssistantEndpoint") as? String,
              let url=URLComponents(string:raw),
              url.scheme == "https", let host=url.host, host.hasSuffix(".workers.dev"),
              url.path == path, url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil else { return nil }
        return url.url
    }

    static func canonical(_ input: String) -> String? {
        guard input.utf8.count <= 360,
              !input.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) }) else { return nil }
        let text=input.lowercased().replacingOccurrences(of:"ё",with:"е")
            .trimmingCharacters(in:.whitespaces)
            .trimmingCharacters(in:CharacterSet(charactersIn:"?!"))
        let tokens=text.split(separator:" ").map(String.init)
        guard !tokens.isEmpty, tokens.count <= 18,
              tokens.contains(where:{ features.contains($0) }),
              tokens.allSatisfy({ words.contains($0) ||
                  $0.range(of:"^(?:(?:50|65|75|100)%?|0(?:[.,][0-9]{1,3})?°?)$",options:.regularExpression) != nil
              }) else { return nil }
        return tokens.joined(separator:" ")
    }

    private struct Input: Encodable {
        let version: Int
        let consent = true
        let phrase: String
    }
    private struct Output: Decodable {
        let kind: String
        let text: String?
        let choices: [String]?
        let action: Action?
        struct Action: Decodable {
            let kind: String
            let section: String?
            let boolValue: Bool?
            let number: Double?
            private enum CodingKeys: String, CodingKey { case kind, section, value }
            init(from decoder: Decoder) throws {
                let c=try decoder.container(keyedBy:CodingKeys.self)
                kind=try c.decode(String.self,forKey:.kind)
                section=try c.decodeIfPresent(String.self,forKey:.section)
                boolValue=try? c.decode(Bool.self,forKey:.value)
                number=try? c.decode(Double.self,forKey:.value)
            }
        }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func fetchQuota() async -> Result<AssistantQuotaReport,AssistantQuotaProblem> {
        guard authorized,
              !Task.isCancelled, let endpoint, var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return .failure(.unavailable) }
        parts.path = "/v1/quota"
        guard let url = parts.url else { return .failure(.unavailable) }
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:8)
        request.httpMethod = "GET"
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        do {
            guard authorized, !Task.isCancelled else { return .failure(.unavailable) }
            let (bytes,response) = try await session.bytes(for:request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return .failure(.connection) }
            guard http.mimeType?.lowercased() == "application/json" else { return .failure(.invalid) }
            var buffer = Data()
            for try await byte in bytes {
                if buffer.count >= 4096 { return .failure(.invalid) }
                buffer.append(byte)
            }
            try Task.checkCancellation()
            guard authorized else { return .failure(.unavailable) }
            return AssistantCloudQuota.workerResponse(buffer,at:Date())
        } catch { return .failure(.connection) }
    }

    enum Problem:String, Error {
        case unsupported = "Не удалось разобрать формулировку. Уточни действие и значение."
        case network = "Нет связи с Gemma. Проверь интернет и повтори запрос."
        case slow = "Облако не ответило вовремя. Повтори запрос или разбей его на части."
        case server = "Сервер Gemma не вернул корректный ответ. Повтори позже."
        case invalidPlan = "План Gemma не прошёл проверку. Ничего не выполнено. Можно разбить просьбу на шаги."
        case limited = "Слишком много запросов. Попробуй позже."
    }

    static func resolve(_ input:String) async -> LauncherAssistantReply? {
        try? await checked(input)
    }

    // A previous 404 means this installation still points at a v1/v2 Worker.
    // Retry negotiation later, but never downgrade 429, 403, bad output or timeouts.
    private actor Capabilities {
        var unavailableUntil = Date.distantPast
        func mayTry() -> Bool { Date() >= unavailableUntil }
        func noV3() { unavailableUntil = Date().addingTimeInterval(300) }
    }
    private static let capabilities = Capabilities()
    private struct LegacyWorker: Error {}

    static func checked(_ raw: String, publicPlanner: Bool = AssistantPublicPlan.enabled) async throws -> LauncherAssistantReply? {
        var input = raw
        guard authorized, !Task.isCancelled, let base = endpoint else { return nil }
        if publicPlanner, let p = AssistantPublicPlan(raw) {
            if await capabilities.mayTry(), var components = URLComponents(url:base,resolvingAgainstBaseURL:false) {
                components.path = "/v3/assistant"
                guard let url = components.url else { return nil }
                do { return try await request(.init(version:3,phrase:p.phrase),to:url) }
                catch is LegacyWorker { await capabilities.noV3() }
            }
            if case .proceed(let legacy,_) = AssistantDictation.preflight(raw) { input = legacy }
        }
        guard authorized,
              let transportURL=endpoint, !Task.isCancelled, input.utf8.count <= 8192,
              !AssistantAdminIntent.isSensitive(input) else { return nil }
        if input == AssistantPublicProfileIntent.wire || input == AssistantHeaderIntent.canonical {
            return try await request(.init(version:2,phrase:input),to:transportURL)
        }
        if AssistantBatch.parts(input).count > 1 {
            guard let chunks = AssistantPlanWire.chunks(input) else { return nil }
            var result:[[AssistantPlanWire.Step]] = []
            for chunk in chunks {
                guard !Task.isCancelled, authorized else { return nil }
                let response = try await request(.init(version:2,phrase:chunk.joined(separator:"|")),to:transportURL)
                switch response {
                case .plan(let steps) where chunk.count == 1: result.append(steps)
                case .sequence(let plans) where chunk.count == plans.count: result += plans
                case .clarify: return response
                default: return nil
                }
            }
            return .sequence(result)
        }
        let payload: Input
        if !LauncherAssistantCore.localOnly(input), let phrase = canonical(input),
           !phrase.hasPrefix("рендер ") {
            payload = Input(version:1,phrase:phrase)
        } else if let plan = AssistantPlanWire(input) {
            payload = Input(version:2,phrase:plan.phrase)
        } else { return nil }
        return try await request(payload,to:transportURL)
    }

    private static func request(_ payload:Input,to transportURL:URL) async throws -> LauncherAssistantReply? {
        let timeout:TimeInterval = payload.version >= 2 ? 18 : 8
        var request=URLRequest(url:transportURL,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:timeout)
        request.httpMethod="POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.httpBody=try? JSONEncoder().encode(payload)
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.timeoutIntervalForResource=timeout
        let session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        do {
            guard authorized, !Task.isCancelled else { return nil }
            let (bytes,response)=try await session.bytes(for:request)
            guard let http=response as? HTTPURLResponse else { throw Problem.server }
            if http.statusCode == 429 { throw Problem.limited }
            if http.statusCode == 400 { throw Problem.unsupported }
            guard ([200,503].contains(http.statusCode) || (payload.version == 3 && http.statusCode == 404)),
                  http.mimeType == "application/json" else { throw Problem.server }
            var buffer=Data()
            for try await byte in bytes {
                if buffer.count >= 4096 { throw Problem.server }
                buffer.append(byte)
            }
            guard !Task.isCancelled, authorized else { return nil }
            if http.statusCode == 404 {
                guard let reason = try? JSONDecoder().decode([String:String].self,from:buffer),
                      reason == ["kind":"fallback","reason":"not_found"] else { throw Problem.server }
                throw LegacyWorker()
            }
            if http.statusCode == 503 {
                if let failure = try? JSONDecoder().decode([String:String].self,from:buffer),
                   failure == ["kind":"fallback","reason":"invalid_model"] { throw Problem.invalidPlan }
                throw Problem.server
            }
            if payload.version == 3 {
                guard let obj = try? JSONSerialization.jsonObject(with:buffer) as? [String:Any],
                      obj.count == 2 else { throw Problem.server }
                if obj["kind"] as? String == "plan", let steps=obj["steps"] as? [AssistantPlanWire.Step],
                   (1...8).contains(steps.count), steps.allSatisfy({ $0["kind"] == "capability" }) {
                    return .plan(steps)
                }
                guard obj["kind"] as? String == "clarify" || obj["kind"] as? String == "answer",
                      let text=obj["text"] as? String, AssistantPlanWire.safeReply(text) else { throw Problem.invalidPlan }
                return obj["kind"] as? String == "answer" ? .answer(text) : .clarify(text,[])
            }
            if payload.version == 2 {
                guard let decoded = AssistantPlanWire.decode(buffer) else { throw Problem.server }
                return decoded
            }
            let result=try JSONDecoder().decode(Output.self,from:buffer)
            guard let reply = makeReply(result) else { throw Problem.server }
            return reply
        } catch is LegacyWorker { throw LegacyWorker() }
          catch let error as Problem { throw error }
          catch let error as URLError {
            if Task.isCancelled || error.code == .cancelled { return nil }
            if error.code == .timedOut { throw Problem.slow }
            throw Problem.network
          }
          catch { throw Problem.server }
    }

    private static func makeReply(_ output: Output) -> LauncherAssistantReply? {
        let text=output.text?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        guard AssistantPlanWire.safeReply(text), !text.isEmpty, text.count <= 440,
              !text.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) }),
              text.range(of:"https?://|www\\.",options:[.regularExpression,.caseInsensitive]) == nil else { return nil }
        switch output.kind {
        case "answer": return .answer(text)
        case "clarify": return .clarify(text,[])
        case "propose":
            guard let action=output.action else { return nil }
            switch action.kind {
            case "open":
                let options: [String:LauncherAssistantSection] = [
                    "settings":.settings, "controls":.controls, "graphics":.graphics,
                    "resources":.resources, "catalog":.catalog
                ]
                guard let section=action.section, let target=options[section] else { return nil }
                return .propose(.init(action:.open(target),summary:"Открыть раздел «\(target.title)»?"))
            case "gyroEnabled":
                guard let on=action.boolValue else { return nil }
                return .propose(.init(action:.gyroEnabled(on),summary:on ? "Включить гироскоп?" : "Выключить гироскоп?"))
            case "deadzone":
                guard let n=action.number, n.isFinite, (0...0.08).contains(n),
                      abs(n*1000-(n*1000).rounded()) < 1e-8 else { return nil }
                return .propose(.init(action:.deadzone(n),summary:"Установить мёртвую зону \(n)?"))
            case "renderScale":
                guard let n=action.number, [50.0,65,75,100].contains(n) else { return nil }
                return .propose(.init(action:.renderScale(Int(n)),summary:"Установить масштаб рендера \(Int(n))%?"))
            default: return nil
            }
        default: return nil
        }
    }
}
