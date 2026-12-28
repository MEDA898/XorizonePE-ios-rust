import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@main struct DiagnosticCoreFixture {
    static func main() throws {
        let suite = "HPE-offline-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let prefs = HPELogPreferences(defaults:defaults)
        let queue = HPELogQueue(defaults:defaults)
        precondition(prefs.choice == .waitingConsent && prefs.choice.switchOn && !prefs.choice.consented)
        prefs.setSwitch(false)
        precondition(HPELogPreferences(defaults:UserDefaults(suiteName:suite)!).choice == .off)
        prefs.approveDisclosedV1()
        precondition(prefs.choice == .off)
        prefs.setSwitch(true)
        precondition(prefs.choice == .waitingConsent && !prefs.choice.consented)
        prefs.approveDisclosedV1()
        precondition(prefs.choice == .acceptedV1)
        let m = HPELogMetadata.make(version:"0.24.38",buildText:"90",model:"iPhone17,1",ios:"27.3")!
        precondition(HPELogMetadata.make(version:"0.24.38",buildText:"90",model:"private@name",ios:"27.3") == nil)
        precondition(HPELogMetadata.make(version:"0.24.38",buildText:"90",model:"iPhone17,1",ios:"27.3 https://secret") == nil)
        precondition(HPELogMetadata.make(version:"0.24.38",buildText:"90a",model:"iPhone17,1",ios:"27.3") == nil)
        let now:Int64 = 1766890000
        // Sensitive synthetic fixtures simulate a player's original logs/crash
        // reports. Neither capture, delivery marking, nor opt-out opens them.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hpe-offline-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let names = ["latest.log","archived.log.gz","crash-2026-12-28.txt"]
        let original = Data("private user log\nBearer ABCDEFG\nworld /home/user\nserver https://example.invalid\nsecret@name".utf8)
        for name in names { try original.write(to:root.appendingPathComponent(name)) }
        queue.record(kind:.launcherPreparationFailed,metadata:m,now:now)
        queue.record(kind:.launcherPreparationFailed,metadata:m,now:now+1)
        queue.record(kind:.engineRejectedStart,metadata:m,now:now+1)
        let events=queue.read(now:now+1)
        precondition(events.count == 2)
        let event=events[0]
        let bytes=event.wireData()!
        let wire=try JSONSerialization.jsonObject(with:bytes) as! [String:Any]
        precondition(Set(wire.keys)==Set(["id","kind","symbol","version","build","model","ios"]))
        precondition(wire["symbol"] as? String == "Launcher.launchGame")
        precondition(!String(decoding:bytes,as:UTF8.self).contains("secret"))
        let token=String(repeating:"A",count:60)+"."+String(repeating:"B",count:43)
        precondition(HPELogWork.proofString(0) == "00000000")
        precondition(HPELogWork.proofString((1<<20)-1) == "000fffff")
        precondition(HPELogWork.proofString(1<<20) == nil)
        precondition(HPELogWork.meets([0,0,63]+Array(repeating:0,count:29)))
        precondition(!HPELogWork.meets([0,0,64]+Array(repeating:0,count:29)))
        precondition(String(decoding:HPELogWork.prefix(token),as:UTF8.self)=="HPE-release-pow-v1:"+token+":")
        let challengeBody=try JSONSerialization.data(withJSONObject:["ok":true,"challenge":token,"bits":18,"expires":now+120])
        precondition(HPELogChallenge.decode(challengeBody)?.challenge==token)
        let challengeRequest=HPELogRequest.challenge(event:event)!
        let challengeWire=try JSONSerialization.jsonObject(with:challengeRequest.httpBody!) as! [String:String]
        precondition(challengeWire==["id":event.id] && challengeRequest.url==HPELogRequest.challengeEndpoint)
        precondition(challengeRequest.value(forHTTPHeaderField:"Authorization")==nil)
        precondition(HPELogRequest.make(event:event,challenge:"invalid",proof:"00000000") == nil)
        precondition(HPELogRequest.make(event:event,challenge:token,proof:"00100000") == nil)
        let request=HPELogRequest.make(event:event,challenge:token,proof:"00000000")!
        precondition(request.value(forHTTPHeaderField:"Authorization")=="HPE-PoW "+token)
        precondition(request.value(forHTTPHeaderField:"X-HPE-Proof")=="00000000")
        precondition(request.url==HPELogRequest.endpoint && request.httpMethod=="POST" && !request.httpShouldHandleCookies && request.httpBody!.count<=1024)
        queue.markDelivered(id:event.id,now:now+1)
        precondition(queue.read(now:now+1).count==1)
        for i in 1...15 {
            let other=HPELogMetadata.make(version:"0.24.38",buildText:String(i),model:"iPhone17,1",ios:"27.3")!
            queue.record(kind:.engineReportedFailure,metadata:other,now:now+2)
        }
        precondition(queue.read(now:now+2).count==HPELogQueue.limit)
        precondition(queue.read(now:now+HPELogQueue.lifetime+5).isEmpty)
        prefs.setSwitch(false);queue.clear()
        precondition(prefs.choice == .off && defaults.object(forKey:HPELogQueue.key)==nil)
        precondition(HPELogPreferences(defaults:UserDefaults(suiteName:suite)!).choice == .off)
        for name in names {
            let actual=try Data(contentsOf:root.appendingPathComponent(name))
            precondition(actual==original)
        }
        defaults.set(Data(repeating:1,count:HPELogQueue.maxBytes+1),forKey:HPELogQueue.key)
        precondition(queue.read(now:now).isEmpty)
        print("PASS: default preference pending consent, durable OFF/re-enable, strict metadata/wire/URL, duplicate collapse, queue cap/expiry, delivery mark and opt-out preserve original log/crash files byte-for-byte")
    }
}
