import Foundation
enum ChatFailure: Error { case response(Int, String), signature }
enum FixturePhase { case active, background }
@MainActor final class LauncherChatModel {
    var generation = UUID()
    var myID: UUID? = UUID()
    var signedIn = true
    var working = false
    var telegramLinkedAccount: UUID?
    var telegramConnected: Bool { myID != nil && telegramLinkedAccount == myID }
    var transport: TestTransport? = TestTransport()
    var onAccess: (() -> Void)?
    func access() async throws -> String { onAccess?(); return "fixture-bearer" }
}
@MainActor final class TestTransport {
    var replies: [String:Data] = [:]
    var requests: [(path:[String],op:String,bearer:String)] = []
    var onSend: ((String)->Void)?
    var fail = false
    func request(_ path: [String], body: Data, bearer: String) async throws -> Data {
        guard let raw = try JSONSerialization.jsonObject(with: body) as? [String:String], raw.count == 1, let op = raw["op"] else { throw ChatFailure.signature }
        requests.append((path,op,bearer))
        onSend?(op)
        if fail { throw ChatFailure.response(503, "") }
        guard let reply = replies[op] else { throw ChatFailure.response(400, "") }
        return reply
    }
    func decode<T:Decodable>(_ type:T.Type, from data:Data) throws -> T { try JSONDecoder().decode(type, from:data) }
}
