import Foundation

struct LauncherAssistantCloud {
    private static let preferenceKey = "launcherAssistant.remoteEnabled"
    private static let enabledKey = "launcherAssistant.enabled"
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
        let version = 1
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

    static func fetchQuota() async -> AssistantCloudQuota? {
        guard let endpoint, var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return nil }
        parts.path = "/v1/quota"
        guard let url = parts.url else { return nil }
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:8)
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes,response) = try await session.bytes(for:request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.mimeType == "application/json" else { return nil }
            var buffer = Data()
            for try await byte in bytes {
                if buffer.count >= 4096 { return nil }
                buffer.append(byte)
            }
            guard !Task.isCancelled else { return nil }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let snapshot = try decoder.decode(AssistantCloudQuota.self,from:buffer)
            return snapshot.balance(at:Date()) == nil ? nil : snapshot
        } catch { return nil }
    }

    static func resolve(_ input: String) async -> LauncherAssistantReply? {
        let defaults=UserDefaults.standard
        guard defaults.bool(forKey:enabledKey), defaults.bool(forKey:preferenceKey),
              let transportURL=endpoint, let phrase=canonical(input), !Task.isCancelled else { return nil }
        var request=URLRequest(url:transportURL,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:8)
        request.httpMethod="POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.httpBody=try? JSONEncoder().encode(Input(phrase:phrase))
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.timeoutIntervalForResource=8
        let session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes,response)=try await session.bytes(for:request)
            guard let http=response as? HTTPURLResponse, http.statusCode == 200,
                  http.mimeType == "application/json" else { return nil }
            var buffer=Data()
            for try await byte in bytes {
                if buffer.count >= 4096 { return nil }
                buffer.append(byte)
            }
            guard !Task.isCancelled, defaults.bool(forKey:enabledKey),
                  defaults.bool(forKey:preferenceKey) else { return nil }
            let result=try JSONDecoder().decode(Output.self,from:buffer)
            return makeReply(result)
        } catch { return nil }
    }

    private static func makeReply(_ output: Output) -> LauncherAssistantReply? {
        let text=output.text?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        guard !text.isEmpty, text.count <= 440,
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
