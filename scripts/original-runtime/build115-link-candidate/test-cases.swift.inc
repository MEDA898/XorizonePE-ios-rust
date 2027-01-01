    private func configure(linked: Bool=false, code: String=String(repeating:"a",count:48), expires: Int=300) throws {
        model.transport?.replies["app_status"] = try JSONSerialization.data(withJSONObject:["ok":true,"linked":linked,"tier":"free","premium":false,"lifetime":false,"expires_at":NSNull()])
        model.transport?.replies["issue_link_v2"] = try JSONSerialization.data(withJSONObject:["ok":true,"link_code":code,"expires_in":expires])
    }
    private func runTests() async throws -> Int {
        var count=0
        func expect(_ yes:Bool,_ why:String) { precondition(yes,why); count+=1 }
        let code=String(repeating:"a1",count:24), start=Date(timeIntervalSince1970:1_798_761_600)
        let link=HorizonTelegramDeepLink.make(code:code,expiresIn:300,requestedAt:start,now:start)!
        expect(link.url.absoluteString=="https://t.me/HorizonPE_bot?start=link_"+code,"exact Telegram deep link")
        let c=URLComponents(url:link.url,resolvingAgainstBaseURL:false)!
        expect(c.scheme=="https" && c.host=="t.me" && c.path=="/HorizonPE_bot" && c.queryItems == [URLQueryItem(name:"start",value:"link_"+code)],"one fixed host/path/query")
        expect(("link_"+code).utf8.count==53 && link.expiresAt==start.addingTimeInterval(300),"53-byte payload and expiry")
        for bad in [String(repeating:"a",count:47),String(repeating:"a",count:49),String(repeating:"A",count:48),String(repeating:"a",count:47)+"&",String(repeating:"a",count:47)+"#",String(repeating:"a",count:47)+"%",String(repeating:"a",count:47)+"é"] {
            expect(HorizonTelegramDeepLink.make(code:bad,expiresIn:300,requestedAt:start,now:start)==nil,"malformed token rejected")
        }
        expect(HorizonTelegramDeepLink.make(code:code,expiresIn:299,requestedAt:start,now:start)==nil,"TTL mismatch")
        expect(HorizonTelegramDeepLink.make(code:code,expiresIn:300,requestedAt:start,now:start.addingTimeInterval(-1))==nil,"backward clock")
        expect(HorizonTelegramDeepLink.make(code:code,expiresIn:300,requestedAt:start,now:start.addingTimeInterval(300))==nil,"expired")
        expect(HorizonTelegramDeepLink.make(code:code,expiresIn:300,requestedAt:start,now:start.addingTimeInterval(299.9)) != nil,"before expiry")
        let id=HorizonTelegramLinkSession(account:UUID(),generation:UUID())
        let flight=HorizonTelegramLinkFlight(session:id,id:UUID())
        expect(flight.isCurrent(operation:flight,session:id,visible:true),"current attempt")
        expect(!flight.isCurrent(operation:flight,session:id,visible:false),"hidden attempt")
        expect(!flight.isCurrent(operation:flight,session:HorizonTelegramLinkSession(account:UUID(),generation:id.generation),visible:true),"account change")
        expect(!flight.isCurrent(operation:flight,session:HorizonTelegramLinkSession(account:id.account,generation:UUID()),visible:true),"same actor new session")
        expect(!flight.isCurrent(operation:HorizonTelegramLinkFlight(session:id,id:UUID()),session:id,visible:true),"old operation")
        let ready=HorizonTelegramPending(flight:flight,expiresAt:start.addingTimeInterval(300))
        expect(ready.isCurrent(session:id,at:start),"pending valid")
        expect(!ready.isCurrent(session:id,at:start.addingTimeInterval(300)),"pending expired")
        expect(!ready.isCurrent(session:nil,at:start),"pending signed out")
        // Real issueAndOpen and real transport extension await two checked replies.
        try configure(code:code)
        await issueAndOpen()
        let tx=model.transport!
        expect(opened==[link.url] && awaitingConfirmation,"automatically opens once")
        expect(!model.telegramConnected,"issuing is never consent")
        expect(tx.requests.map{$0.op}==["app_status","issue_link_v2"],"only v2 issuance")
        expect(tx.requests.allSatisfy{$0.bearer=="fixture-bearer" && $0.path==["functions","v1","hpe-premium-bridge"]},"same authenticated endpoint, exactly op body")
        let oldCount=tx.requests.count
        await refreshStatus(afterReturn:true)
        expect(tx.requests.count-oldCount==3 && opened.count==1 && !model.telegramConnected,"bounded return refresh without re-opening")
        try configure(linked:true,code:code)
        await refreshStatus(afterReturn:true)
        expect(model.telegramConnected && pending==nil && opened.count==1,"server explicit confirmation updates shared status")
        let before=tx.requests.count
        await issueAndOpen()
        expect(tx.requests.count==before+1 && tx.requests.last?.op=="app_status" && opened.count==1,"already linked not reissued")
        // Fresh isolated sequences for stale actor/session, bad token, phase, failure and retry.
        let stale=LinkSheetFixture();try stale.configure(code:code)
        stale.model.transport?.onSend={ op in if op=="issue_link_v2" { stale.model.generation=UUID() } }
        await stale.issueAndOpen()
        expect(stale.opened.isEmpty && !stale.model.telegramConnected,"late response new account session cannot open")
        let changed=LinkSheetFixture();try changed.configure(code:code)
        changed.model.transport?.onSend={ op in if op=="issue_link_v2" { changed.model.myID=UUID() } }
        await changed.issueAndOpen()
        expect(changed.opened.isEmpty,"late response wrong account cannot open")
        let hidden=LinkSheetFixture();try hidden.configure(code:code)
        hidden.model.transport?.onSend={ op in if op=="issue_link_v2" { hidden.visible=false } }
        await hidden.issueAndOpen()
        expect(hidden.opened.isEmpty,"dismissed sheet cannot open")
        let background=LinkSheetFixture();try background.configure(code:code)
        background.model.transport?.onSend={ op in if op=="issue_link_v2" { background.phase = .background } }
        await background.issueAndOpen()
        expect(background.opened.isEmpty,"no background opening")
        let bad=LinkSheetFixture();try bad.configure(code:"wrong")
        await bad.issueAndOpen()
        expect(bad.opened.isEmpty && bad.pending==nil && bad.issue != nil,"malformed response")
        let ttl=LinkSheetFixture();try ttl.configure(code:code,expires:3600)
        await ttl.issueAndOpen()
        expect(ttl.opened.isEmpty,"bad server TTL")
        let offline=LinkSheetFixture();try offline.configure(code:code);offline.model.transport?.fail=true
        await offline.issueAndOpen()
        expect(offline.opened.isEmpty && offline.issue != nil,"network failure no open")
        let guest=LinkSheetFixture();try guest.configure(code:code);guest.model.signedIn=false;guest.model.myID=nil
        await guest.issueAndOpen()
        expect(guest.opened.isEmpty && guest.model.transport!.requests.isEmpty,"no guest requests")
        let rejectedOpen=LinkSheetFixture();try rejectedOpen.configure(code:code);rejectedOpen.acceptOpen=false
        await rejectedOpen.issueAndOpen()
        for _ in 0..<4 { await Task.yield() }
        try await Task.sleep(nanoseconds:5_000_000)
        expect(rejectedOpen.pending==nil && rejectedOpen.issue != nil,"failed URL open gives explicit fallback")
        let second=String(repeating:"b2",count:24);try rejectedOpen.configure(code:second);rejectedOpen.acceptOpen=true
        await rejectedOpen.issueAndOpen()
        expect(rejectedOpen.opened.last?.absoluteString=="https://t.me/HorizonPE_bot?start=link_"+second,"retry fresh challenge")
        expect(rejectedOpen.model.transport!.requests.map{$0.op}==["app_status","issue_link_v2","app_status","issue_link_v2"],"retry uses fresh v2 code once")
        return count
    }
    @MainActor static func run() async throws -> Int { try await LinkSheetFixture().runTests() }
}
@main struct DeepLinkTests {
    @MainActor static func main() async throws {
        let n=try await LinkSheetFixture.run()
        print("PASS \(n) Swift consent-v2 checks (real staged helper + flow + JWT transport; fixture backend/openURL)")
    }
}
