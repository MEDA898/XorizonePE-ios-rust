    private func configure(linked: Bool=true, decisionLinked: Bool=false, duplicate: Bool=false,
                           expires: Int=300, expiry: Date?=nil) throws -> UUID {
        model.telegramLinkedAccount = model.myID
        let nonce=UUID()
        let iso=ISO8601DateFormatter();iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        let horizon=expiry ?? Date().addingTimeInterval(TimeInterval(expires))
        model.transport?.replies["app_unlink_prepare_v2"] = try JSONSerialization.data(withJSONObject:["ok":true,"unlink_id":nonce.uuidString,"expires_at":iso.string(from:horizon),"expires_in":expires,"linked":true,"duplicate":false])
        model.transport?.replies["app_unlink_decide_v2"] = try JSONSerialization.data(withJSONObject:["ok":true,"linked":decisionLinked,"status":"accepted","duplicate":duplicate])
        model.transport?.replies["app_status"] = try JSONSerialization.data(withJSONObject:["ok":true,"linked":linked,"tier":"premium","premium":true,"lifetime":true,"expires_at":NSNull()])
        return nonce
    }
    private func runTests() async throws -> Int {
        var count=0
        func expect(_ yes:Bool,_ why:String) { precondition(yes,why); count+=1 }
        let now=Date(), id=HorizonTelegramLinkSession(account:UUID(),generation:UUID()), nonce=UUID()
        let iso=ISO8601DateFormatter();iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        func prep(_ ttl:Int=300, date:Date?=nil, linked:Bool=true) -> HorizonTelegramUnlinkPreparation {
            HorizonTelegramUnlinkPreparation(ok:true,unlink_id:nonce,
              expires_at:iso.string(from:date ?? now.addingTimeInterval(TimeInterval(ttl))),
              expires_in:ttl,linked:linked,duplicate:false)
        }
        let intent=HorizonTelegramUnlinkIntent.make(session:id,reply:prep(),requestedAt:now,now:now)
        expect(intent?.unlinkID==nonce,"exact UUID intent")
        expect(intent?.isCurrent(session:id,at:now)==true,"valid explicit confirmation")
        expect(intent?.isCurrent(session:HorizonTelegramLinkSession(account:UUID(),generation:id.generation),at:now)==false,"wrong actor blocked")
        expect(intent?.isCurrent(session:HorizonTelegramLinkSession(account:id.account,generation:UUID()),at:now)==false,"same actor new session blocked")
        expect(intent?.isCurrent(session:id,at:now.addingTimeInterval(301))==false,"expired intent blocked")
        expect(HorizonTelegramUnlinkIntent.make(session:id,reply:prep(0),requestedAt:now,now:now)==nil,"zero ttl")
        expect(HorizonTelegramUnlinkIntent.make(session:id,reply:prep(301),requestedAt:now,now:now)==nil,"oversized ttl")
        expect(HorizonTelegramUnlinkIntent.make(session:id,reply:prep(30,date:now.addingTimeInterval(-1)),requestedAt:now,now:now)==nil,"server deadline expired")
        expect(HorizonTelegramUnlinkIntent.make(session:id,reply:prep(30,linked:false),requestedAt:now,now:now)==nil,"unlinked prepare rejected")
        let connectTap=HorizonTelegramSheetRequest(action:.connect,sessionAtTap:id)
        let unlinkTap=HorizonTelegramSheetRequest(action:.unlink,sessionAtTap:id)
        expect(connectTap.initialOperation(session:id,connected:false) == .connect,"connect correct intent")
        expect(connectTap.initialOperation(session:id,connected:true)==nil,"connect does not auto unlink after status changed")
        expect(unlinkTap.initialOperation(session:id,connected:true) == .unlink,"unlink correct intent")
        expect(unlinkTap.initialOperation(session:id,connected:false)==nil,"unlink does not auto relink")
        expect(unlinkTap.initialOperation(session:HorizonTelegramLinkSession(account:UUID(),generation:id.generation),connected:true)==nil,"initial tap bound to account")
        expect(unlinkTap.initialOperation(session:HorizonTelegramLinkSession(account:id.account,generation:UUID()),connected:true)==nil,"initial tap bound to session")
        expect(HorizonTelegramSheetRequest(action:.connect,sessionAtTap:nil).initialOperation(session:nil,connected:false)==nil,"guest initial tap no auth request")
        // Real source prepare and explicit confirm methods, with captured operation bodies.
        let uuid=try configure(linked:false)
        await prepareUnlink()
        let tx=model.transport!
        expect(showUnlink && unlinkIntent != nil && model.telegramConnected,"prepare shows confirm but retains link")
        expect(tx.requests.map{$0.op}==["app_unlink_prepare_v2"] && tx.requests[0].fields.isEmpty,"prepare sends only operation")
        clearUnlink()
        expect(!showUnlink && unlinkIntent==nil && model.telegramConnected && tx.requests.count==1,"cancel local only; no decide")
        await confirmUnlink()
        expect(tx.requests.count==1 && model.telegramConnected,"no confirmation token no unlink")
        await prepareUnlink()
        await confirmUnlink()
        expect(tx.requests.map{$0.op}==["app_unlink_prepare_v2","app_unlink_prepare_v2","app_unlink_decide_v2","app_status"],"decision only after confirm + real status")
        expect(tx.requests[2].fields==["unlink_id":uuid.uuidString.lowercased(),"decision":"accept"],"only opaque nonce + accept, no target fields")
        expect(tx.requests.allSatisfy{$0.bearer=="fixture-bearer" && $0.path==["functions","v1","hpe-premium-bridge"]},"same authenticated endpoint")
        expect(!model.telegramConnected && unlinkNotice != nil && opened.isEmpty,"unlink shared label, not auto relink or redirect")
        let current = try await model.fetchHorizonAccountReport()
        expect(current.plan == .premiumLifetime && !current.linked,"Premium stays on Horizon account")
        let changed=UnlinkSheetFixture();_ = try changed.configure()
        await changed.prepareUnlink();changed.model.generation=UUID()
        await changed.confirmUnlink()
        expect(changed.model.transport!.requests.map{$0.op}==["app_unlink_prepare_v2"],"stale session before decision no request")
        let switched=UnlinkSheetFixture();_ = try switched.configure()
        await switched.prepareUnlink();switched.model.myID=UUID()
        await switched.confirmUnlink()
        expect(switched.model.transport!.requests.count==1,"changed account before decision no request")
        let raced=UnlinkSheetFixture();_ = try raced.configure(linked:false)
        await raced.prepareUnlink()
        raced.model.transport!.onSend = { op in if op=="app_unlink_decide_v2" { raced.model.generation=UUID() } }
        await raced.confirmUnlink()
        expect(raced.model.telegramConnected && raced.unlinkNotice==nil,"late response cannot clear changed session")
        let blocked=UnlinkSheetFixture();_ = try blocked.configure()
        blocked.model.transport!.failures["app_unlink_prepare_v2"]=(409,"pending_orders")
        await blocked.prepareUnlink()
        expect(!blocked.showUnlink && blocked.model.telegramConnected && (blocked.issue?.contains("незавершённый заказ")==true),"prepare pending order blocked")
        let during=UnlinkSheetFixture();_ = try during.configure()
        await during.prepareUnlink();during.model.transport!.failures["app_unlink_decide_v2"]=(409,"pending_orders")
        await during.confirmUnlink()
        expect(during.model.telegramConnected && during.unlinkNotice==nil && (during.issue?.contains("незавершённый заказ")==true),"pending order appeared during confirmation")
        let expired=UnlinkSheetFixture();_ = try expired.configure(expires:0)
        await expired.prepareUnlink()
        expect(!expired.showUnlink && expired.unlinkIntent==nil && expired.model.telegramConnected,"expired server response never prompts")
        let guest=UnlinkSheetFixture();_ = try guest.configure();guest.model.signedIn=false;guest.model.myID=nil
        await guest.prepareUnlink()
        expect(guest.model.transport!.requests.isEmpty && !guest.showUnlink,"guest cannot unlink")
        let hidden=UnlinkSheetFixture();_ = try hidden.configure()
        hidden.model.transport!.onSend={ op in if op=="app_unlink_prepare_v2" { hidden.visible=false } }
        await hidden.prepareUnlink()
        expect(!hidden.showUnlink && hidden.unlinkIntent==nil,"dismissed sheet no consent prompt")
        let already=UnlinkSheetFixture();_ = try already.configure(linked:false)
        already.model.transport!.failures["app_unlink_prepare_v2"]=(409,"not_linked")
        await already.prepareUnlink()
        expect(!already.showUnlink && !already.model.telegramConnected && already.model.transport!.requests.map{$0.op}==["app_unlink_prepare_v2","app_status"],"already unlinked refresh, no decision")
        let uncertain=UnlinkSheetFixture();_ = try uncertain.configure(linked:false)
        await uncertain.prepareUnlink()
        uncertain.model.transport!.failures["app_unlink_decide_v2"]=(503,"")
        await uncertain.confirmUnlink()
        expect(!uncertain.model.telegramConnected && uncertain.unlinkNotice != nil && uncertain.model.transport!.requests.filter{$0.op=="app_unlink_decide_v2"}.count==1,"uncertain send reads server rather than retry")
        let offline=UnlinkSheetFixture();_ = try offline.configure(linked:true)
        await offline.prepareUnlink()
        offline.model.transport!.failures["app_unlink_decide_v2"]=(503,"")
        offline.model.transport!.failures["app_status"]=(503,"")
        await offline.confirmUnlink()
        expect(offline.model.telegramConnected && offline.unlinkNotice==nil && offline.issue != nil,"network failure keeps last confirmed state")
        let successOffline=UnlinkSheetFixture();_ = try successOffline.configure(linked:false)
        await successOffline.prepareUnlink();successOffline.model.transport!.failures["app_status"]=(503,"")
        await successOffline.confirmUnlink()
        expect(!successOffline.model.telegramConnected && successOffline.unlinkNotice != nil && successOffline.issue != nil,"confirmed server unlink despite failed follow-up read")
        let rebound=UnlinkSheetFixture();_ = try rebound.configure(linked:true,decisionLinked:true,duplicate:true)
        await rebound.prepareUnlink();await rebound.confirmUnlink()
        expect(rebound.model.telegramConnected && rebound.unlinkNotice==nil && rebound.issue != nil,"accepted replay already rebound, fresh status prevails")
        // Preserve the actual B115 consent-v2 link flow after adding unlink.
        let relink=UnlinkSheetFixture();_ = try relink.configure(linked:false)
        relink.model.telegramLinkedAccount=nil
        let code=String(repeating:"ab",count:24)
        relink.model.transport!.replies["issue_link_v2"]=try JSONSerialization.data(withJSONObject:["ok":true,"link_code":code,"expires_in":300])
        await relink.issueAndOpen()
        expect(relink.opened.first?.absoluteString=="https://t.me/HorizonPE_bot?start=link_"+code,"relink still opens v2 deep link")
        expect(relink.model.transport!.requests.map{$0.op}==["app_status","issue_link_v2"] && relink.model.transport!.requests.allSatisfy{$0.fields.isEmpty},"existing link requests remain op-only")
        expect(!relink.model.telegramConnected,"issuing still not linking")
        return count
    }
    @MainActor static func run() async throws -> Int { try await UnlinkSheetFixture().runTests() }
}
@main struct UnlinkTests {
    @MainActor static func main() async throws {
        let n=try await UnlinkSheetFixture.run()
        print("PASS \(n) Swift unlink checks (real staged consent methods + flow + JWT transport; fixture backend/openURL)")
    }
}
