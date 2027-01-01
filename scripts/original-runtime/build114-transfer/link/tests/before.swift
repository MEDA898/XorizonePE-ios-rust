import Foundation
enum ChatFailure: Error { case response(Int, String), signature }
@MainActor final class LauncherChatModel {
    var generation = UUID()
    var myID: UUID? = UUID()
    var telegramLinkedAccount: UUID?
    var transport: TestTransport? = TestTransport()
    func access() async throws -> String { "fixture-token" }
}
@MainActor final class TestTransport {
    var reply = Data()
    var afterSend: (() -> Void)?
    var requests: [(path:[String],op:String,bearer:String)] = []
    var fail = false
    func request(_ path: [String], body: Data, bearer: String) async throws -> Data {
        guard let raw = try JSONSerialization.jsonObject(with: body) as? [String:String], raw.count == 1, let op = raw["op"] else { throw ChatFailure.signature }
        requests.append((path,op,bearer))
        afterSend?()
        if fail { throw ChatFailure.response(503, "") }
        return reply
    }
    func decode<T:Decodable>(_ type:T.Type, from data:Data) throws -> T { try JSONDecoder().decode(type, from:data) }
}
