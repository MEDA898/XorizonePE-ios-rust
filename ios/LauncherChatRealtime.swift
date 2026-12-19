import Foundation

// Realtime is an invalidation hint, never a source of chat content or credentials.
struct LauncherChatRealtime: Sendable {
    let configuration: LauncherChatConfiguration
    private static let topic = "realtime:horizon-chat-feed"
    private static let table = "horizon_chat_feed_revision"
    private static let filter = "id=eq.1"
    private enum Failure: Error { case invalidURL, denied, timeout }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private actor Liveness {
        private(set) var joined = false
        private var pendingPing: String?
        func didJoin() { joined=true }
        func expectPing(_ ref:String) throws {
            guard pendingPing == nil else { throw Failure.timeout }
            pendingPing=ref
        }
        func acknowledge(_ ref:String?) {
            if pendingPing == ref { pendingPing=nil }
        }
    }

    func watch(_ invalidate: @escaping @Sendable () -> Void) async {
        let clock=ContinuousClock()
        var backoff: UInt64=1
        while !Task.isCancelled {
            let start=clock.now
            do { try await connect(invalidate) } catch {}
            guard !Task.isCancelled else { return }
            if start.duration(to:clock.now) > .seconds(30) { backoff=1 }
            let wait=backoff*1_000_000_000 + UInt64.random(in:0...350_000_000)
            do { try await Task.sleep(nanoseconds:wait) } catch { return }
            backoff=min(30,backoff*2)
        }
    }

    private func connect(_ invalidate:@escaping @Sendable () -> Void) async throws {
        guard var address=URLComponents(url:configuration.project,resolvingAgainstBaseURL:false) else {
            throw Failure.invalidURL
        }
        address.scheme="wss"
        address.path="/realtime/v1/websocket"
        address.queryItems=[URLQueryItem(name:"apikey",value:configuration.publishableKey),
                            URLQueryItem(name:"vsn",value:"1.0.0")]
        guard let url=address.url else { throw Failure.invalidURL }
        let network=URLSessionConfiguration.ephemeral
        network.httpCookieStorage=nil; network.urlCache=nil
        network.timeoutIntervalForRequest=45
        let session=URLSession(configuration:network,delegate:NoRedirect(),delegateQueue:nil)
        let socket=session.webSocketTask(with:url)
        socket.maximumMessageSize=16_384
        defer { session.invalidateAndCancel() }
        let life=Liveness(), joinRef=UUID().uuidString
        try await withTaskCancellationHandler(operation:{
            try Task.checkCancellation()
            socket.resume()
            let joinConfig:[String:Any]=[
                "private":false, "broadcast":["ack":false,"self":false], "presence":["enabled":false],
                "postgres_changes":[["event":"UPDATE","schema":"public","table":Self.table,"filter":Self.filter]]
            ]
            try await Self.send(socket,[
                "topic":Self.topic,"event":"phx_join","ref":joinRef,"join_ref":joinRef,
                "payload":["config":joinConfig]
            ])
            try await withThrowingTaskGroup(of:Void.self) { group in
                group.addTask { try await Self.receive(socket,joinRef:joinRef,life:life,invalidate:invalidate) }
                group.addTask { try await Self.heartbeat(socket,life:life) }
                defer { socket.cancel(with:.goingAway,reason:nil); group.cancelAll() }
                _=try await group.next()
            }
        },onCancel:{ socket.cancel(with:.goingAway,reason:nil) })
    }

    private static func send(_ socket:URLSessionWebSocketTask,_ frame:[String:Any]) async throws {
        let data=try JSONSerialization.data(withJSONObject:frame)
        try await socket.send(.string(String(decoding:data,as:UTF8.self)))
    }

    private static func heartbeat(_ socket:URLSessionWebSocketTask,life:Liveness) async throws {
        try await Task.sleep(nanoseconds:8_000_000_000)
        guard await life.joined else { throw Failure.timeout }
        while !Task.isCancelled {
            let ref=UUID().uuidString
            try await life.expectPing(ref)
            try await send(socket,["topic":"phoenix","event":"heartbeat","ref":ref,"payload":[String:String]()])
            try await Task.sleep(nanoseconds:20_000_000_000)
        }
    }

    private static func receive(_ socket:URLSessionWebSocketTask,joinRef:String,life:Liveness,
                                invalidate:@escaping @Sendable () -> Void) async throws {
        var subscription: Int64?
        var latest: Int64?
        while !Task.isCancelled {
            let message=try await socket.receive()
            guard case .string(let text)=message, text.utf8.count <= 16_384,
                  let frame=(try? JSONSerialization.jsonObject(with:Data(text.utf8))) as? [String:Any],
                  let topic=frame["topic"] as? String, let event=frame["event"] as? String,
                  let payload=frame["payload"] as? [String:Any] else { continue }
            try Task.checkCancellation()
            if topic == "phoenix", event == "phx_reply", payload["status"] as? String == "ok" {
                await life.acknowledge(frame["ref"] as? String)
                continue
            }
            guard topic == Self.topic else { continue }
            switch event {
            case "phx_reply" where frame["ref"] as? String == joinRef && subscription == nil:
                guard payload["status"] as? String == "ok", let response=payload["response"] as? [String:Any],
                      let registrations=response["postgres_changes"] as? [[String:Any]],
                      let registration=registrations.first(where:{
                          $0["event"] as? String == "UPDATE" && $0["schema"] as? String == "public" &&
                          $0["table"] as? String == Self.table && $0["filter"] as? String == Self.filter
                      }), let id=integer(registration["id"]) else { throw Failure.denied }
                subscription=id
                await life.didJoin()
                try Task.checkCancellation()
                invalidate() // A fresh snapshot covers changes missed during disconnect.
            case "postgres_changes":
                guard let subscription, let ids=payload["ids"] as? [Any], ids.contains(where:{ integer($0) == subscription }),
                      let data=payload["data"] as? [String:Any], data["schema"] as? String == "public",
                      data["table"] as? String == Self.table, data["type"] as? String == "UPDATE",
                      let row=data["record"] as? [String:Any], integer(row["id"]) == 1,
                      let revision=integer(row["revision"]), revision > (latest ?? -1) else { continue }
                latest=revision
                invalidate()
            case "phx_close", "phx_error": throw Failure.denied
            case "system" where payload["status"] as? String == "error": throw Failure.denied
            default: break // In particular, never honor a client Broadcast event.
            }
        }
    }

    private static func integer(_ value:Any?) -> Int64? {
        if let n=value as? Int64 { return n }
        if let string=value as? String { return Int64(string) }
        return nil
    }
}
