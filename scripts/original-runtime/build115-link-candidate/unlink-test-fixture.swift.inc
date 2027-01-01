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
    func access() async throws -> String { "fixture-bearer" }
}
@MainActor final class TestTransport {
    var replies: [String:Data] = [:]
    var failures: [String:(Int,String)] = [:]
    var requests: [(path:[String],op:String,fields:[String:String],bearer:String)] = []
    var onSend: ((String)->Void)?
    func request(_ path: [String], body: Data, bearer: String) async throws -> Data {
        guard var raw = try JSONSerialization.jsonObject(with: body) as? [String:String], let op = raw.removeValue(forKey:"op") else { throw ChatFailure.signature }
        requests.append((path,op,raw,bearer))
        onSend?(op)
        if let fail = failures[op] { throw ChatFailure.response(fail.0, fail.1) }
        guard let reply = replies[op] else { throw ChatFailure.response(400, "") }
        return reply
    }
    func decode<T:Decodable>(_ type:T.Type, from data:Data) throws -> T { try JSONDecoder().decode(type, from:data) }
}
