
@main struct ReportTests {
    @MainActor static func main() async throws {
        let tm = LauncherChatModel(), tx = tm.transport!
        let id = tm.myID!
        let now = Date(timeIntervalSince1970: 1_798_761_600)
        let base: [String:Any] = ["ok":true,"linked":true,"tier":"free","premium":false,"lifetime":false,"expires_at":NSNull()]
        var count = 0
        func encode(_ add:[String:Any], omit:String? = nil) throws -> Data {
            var o = base.merging(add) { _,r in r }; if let omit {o.removeValue(forKey:omit)}
            return try JSONSerialization.data(withJSONObject:o)
        }
        func expect(_ result:Bool, _ label:String) {
            precondition(result,label); count += 1
        }
        func status(_ add:[String:Any], omit:String? = nil) throws -> HorizonPlanReport {
            try JSONDecoder().decode(HorizonTelegramStatus.self,from:encode(add,omit:omit)).report(at:now)
        }
        let paid: [String:Any] = ["tier":"premium","premium":true,"lifetime":true]
        let paidTerm = ["tier":"premium","premium":true,"lifetime":false,"expires_at":"2037-01-03T00:00:00.123Z"] as [String:Any]
        let mixed: ([String:Any],[String:Any]) -> [String:Any] = { lhs,rhs in lhs.merging(rhs){_,r in r} }
        expect(try status([:]) == .free,"free")
        expect(try status(["linked":false]) == .free,"unlinked free")
        expect(try status(paid) == .premiumLifetime,"server lifetime")
        expect(try status(mixed(paid,["expires_at":"2037-01-03T00:00:00Z"])) == .unknown,"contradictory lifetime")
        expect(try status(paid,omit:"expires_at") == .unknown,"incomplete lifetime")
        expect(try status(mixed(paid,["expires_at":17])) == .unknown,"ill-typed expiry")
        expect(try status(mixed(paid,["premium":"true"])) == .unknown,"reject string bool")
        expect(try status(mixed(paid,["tier":"admin"])) == .unknown,"unknown tier")
        expect(try status(mixed(paid,["ok":false])) == .unknown,"server reject")
        expect(try status(paid,omit:"premium") == .unknown,"missing marker")
        guard case .premiumUntil(let exp) = try status(paidTerm) else { fatalError("fractional deadline") }
        expect(exp > now,"fractional deadline")
        guard case .premiumUntil = try status(mixed(paidTerm,["expires_at":"2037-01-03T00:00:00Z"])) else { fatalError("whole seconds deadline") }
        count += 1
        expect(try status(mixed(paidTerm,["expires_at":"2020-01-03T00:00:00Z"])) == .free,"expired")
        expect(try status(mixed(paidTerm,["expires_at":"oops"])) == .unknown,"invalid date")
        tx.reply = try encode(paid)
        let a = try await tm.fetchHorizonAccountReport()
        expect(a.account == id && a.linked && a.plan == .premiumLifetime,"one-shot account bound")
        expect(tx.requests.count == 1 && tx.requests[0].op == "app_status" && tx.requests[0].path == ["functions","v1","hpe-premium-bridge"] && tx.requests[0].bearer == "fixture-token","same RPC, no user ID")
        let linked = try await tm.refreshTelegramConnection()
        expect(linked && tm.telegramLinkedAccount == id && tx.requests.count == 2,"existing link flow one request")
        tx.reply = try encode(["linked":false])
        let b = try await tm.fetchHorizonAccountReport()
        expect(!b.linked && b.plan == .free,"recheck downgrade; no old cache")
        tx.afterSend = { tm.myID=UUID(); tm.generation=UUID() }
        do { _ = try await tm.refreshTelegramConnection(); fatalError("switched identity") }
        catch is CancellationError { count += 1 }
        tx.afterSend = { tm.generation=UUID() }
        do { _ = try await tm.fetchHorizonAccountReport(); fatalError("new session same identity") }
        catch is CancellationError { count += 1 }
        tx.afterSend = nil; tx.fail = true
        do { _ = try await tm.fetchHorizonAccountReport(); fatalError("network grant") }
        catch ChatFailure.response(503,_) { count += 1 }
        let reads = tx.requests.count; tm.myID=nil
        do { _ = try await tm.fetchHorizonAccountReport(); fatalError("signed out") }
        catch ChatFailure.response(401,_) { count += 1 }
        expect(tx.requests.count == reads,"no request when signed out")
        print("PASS \(count) Swift status checks (real decoder + methods; fixture auth/transport)")
    }
}
