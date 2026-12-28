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
        // A missing value is not consent, and the sole switch accurately shows OFF.
        precondition(prefs.choice == .waitingConsent && !prefs.choice.switchOn && !prefs.choice.consented)
        for kind in HPELogKind.allCases { precondition(!prefs.choice.permits(kind)) }
        prefs.setSwitch(false)
        precondition(HPELogPreferences(defaults:UserDefaults(suiteName:suite)!).choice == .offV2)
        // Explicit new interaction is itself consent (no separate button).
        prefs.setSwitch(true)
        precondition(prefs.choice == .acceptedV2 && prefs.choice.switchOn)
        for kind in HPELogKind.allCases { precondition(prefs.choice.permits(kind)) }
        precondition(HPELogPreferences(defaults:UserDefaults(suiteName:suite)!).choice.switchOn)
        prefs.setSwitch(false)
        precondition(prefs.choice == .offV2 && !prefs.choice.switchOn && !prefs.choice.retainQueue)
        // Exact old persisted V1 value cannot silently opt into the new scope.
        defaults.set("acceptedV1",forKey:HPELogPreferences.key)
        precondition(prefs.choice == .acceptedV1 && !prefs.choice.switchOn && prefs.choice.retainQueue)
        for kind in HPELogKind.allCases { precondition(!prefs.choice.permits(kind)) }
        prefs.setSwitch(true)
        precondition(prefs.choice == .acceptedV2 && prefs.choice.permits(.serverPackHTTPError))
        // A new/old-scope decision is offered only on a stable active launcher.
        for old in [HPELogChoice.waitingConsent, .acceptedV1, .off] {
            defaults.set(old.rawValue,forKey:HPELogPreferences.key)
            var process = HPELogConsentPromptSession()
            precondition(!process.offer(choice:prefs.choice,active:false,hostReady:true))
            precondition(!process.offer(choice:prefs.choice,active:true,hostReady:false))
            precondition(process.offer(choice:prefs.choice,active:true,hostReady:true))
            // Dismissed/no button: no decision and absolutely no permission.
            precondition(!prefs.choice.consented && prefs.choice.needsScopeChoice)
            precondition(!process.offer(choice:prefs.choice,active:true,hostReady:true))
            var nextLaunch = HPELogConsentPromptSession()
            precondition(nextLaunch.offer(choice:prefs.choice,active:true,hostReady:true))
            prefs.setSwitch(false)
            precondition(prefs.choice == .offV2 && !prefs.choice.switchOn && !prefs.choice.needsScopeChoice)
            var afterDisable = HPELogConsentPromptSession()
            precondition(!afterDisable.offer(choice:prefs.choice,active:true,hostReady:true))
            defaults.set(old.rawValue,forKey:HPELogPreferences.key)
            prefs.setSwitch(true)
            precondition(prefs.choice == .acceptedV2 && prefs.choice.switchOn && !prefs.choice.needsScopeChoice)
            var afterEnable = HPELogConsentPromptSession()
            precondition(!afterEnable.offer(choice:prefs.choice,active:true,hostReady:true))
            precondition(HPELogPreferences(defaults:UserDefaults(suiteName:suite)!).choice == .acceptedV2)
        }
        // Pure predicate shared with the actual launcher: first approved
        // introduction, then auto What's New, then consent after dismissal.
        precondition(HPELogLaunchOrder.introBuildAllowed(installed:93,approvedIntroBuild:nil))
        precondition(HPELogLaunchOrder.introBuildAllowed(installed:105,approvedIntroBuild:105))
        precondition(!HPELogLaunchOrder.introBuildAllowed(installed:106,approvedIntroBuild:105))
        precondition(!HPELogLaunchOrder.introBuildAllowed(installed:106,approvedIntroBuild:0))
        precondition(!HPELogLaunchOrder.introBuildAllowed(installed:0,approvedIntroBuild:0))
        precondition(HPELogLaunchOrder.introPending(eligible:true,accessChecking:true,accessAllowed:false))
        precondition(HPELogLaunchOrder.introPending(eligible:true,accessChecking:false,accessAllowed:true))
        precondition(!HPELogLaunchOrder.introPending(eligible:false,accessChecking:true,accessAllowed:true))
        precondition(!HPELogLaunchOrder.introPending(eligible:true,accessChecking:false,accessAllowed:false))
        var launchSequence=HPELogConsentPromptSession()
        func phase(_ stable:Bool,_ update:Bool,_ intro:Bool,_ route:Bool,_ notes:Bool) -> (Bool,Bool) {
            (HPELogLaunchOrder.notesReady(stable:stable,updateReady:update,introPending:intro,visualRoutePending:route,notesDue:notes),
             HPELogLaunchOrder.consentReady(stable:stable,updateReady:update,introPending:intro,visualRoutePending:route,notesDue:notes))
        }
        precondition(phase(true,false,false,false,true).0 == false && phase(true,false,false,false,true).1 == false) // Update unresolved.
        precondition(phase(true,true,true,false,true)==(false,false)) // Intro checking/displayed.
        precondition(phase(true,true,false,true,true)==(false,false)) // Intro requested Visuals home.
        precondition(phase(true,true,false,false,true)==(true,false)) // Notes first.
        precondition(phase(false,true,false,false,false)==(false,false)) // Notes seen but sheet still open/dismissing.
        precondition(phase(true,true,false,false,false)==(false,true)) // Both dismissed.
        precondition(launchSequence.offer(choice:.waitingConsent,active:true,hostReady:phase(true,true,false,false,false).1))
        precondition(!launchSequence.offer(choice:.acceptedV2,active:true,hostReady:true))
        var laterUpdate=HPELogConsentPromptSession()
        precondition(phase(true,true,false,false,true)==(true,false)) // Future normal update notes only.
        precondition(!laterUpdate.offer(choice:.offV2,active:true,hostReady:phase(true,true,false,false,false).1))
        let m = HPELogMetadata.make(version:"0.24.38",buildText:"95")!
        precondition(HPELogMetadata.make(version:"0.24.38",buildText:"90a") == nil)
        let now:Int64 = 1766890000
        // A decoded old derived event is invalid even under the new key; the
        // previous queue is deleted without reading original logs or crash files.
        let redacted = HPELogEvent.make(kind:.serverPackHTTPError,metadata:m,now:now,httpStatus:400)
        var old = try JSONSerialization.jsonObject(with:JSONEncoder().encode(redacted)) as! [String:Any]
        var oldMeta = old["metadata"] as! [String:Any]; oldMeta["model"]="iPhone17,1"; oldMeta["ios"]="27.3"; old["metadata"]=oldMeta
        let oldData=try JSONSerialization.data(withJSONObject:old)
        let oldEvent=try JSONDecoder().decode(HPELogEvent.self,from:oldData)
        precondition(!oldEvent.valid && oldEvent.wireData()==nil && HPELogRequest.challenge(event:oldEvent)==nil)
        defaults.set(try JSONSerialization.data(withJSONObject:[old]),forKey:HPELogQueue.retiredKey)
        queue.retireLegacy();precondition(defaults.object(forKey:HPELogQueue.retiredKey)==nil)
        defaults.set(try JSONSerialization.data(withJSONObject:[old]),forKey:HPELogQueue.key)
        precondition(queue.read(now:now).isEmpty)
        queue.save([oldEvent]);precondition(defaults.object(forKey:HPELogQueue.key)==nil)
        let typed=try JSONSerialization.jsonObject(with:redacted.wireData()!) as! [String:Any]
        precondition(typed["model"] as? String == "iPhone0,0" && typed["ios"] as? String == "0.0")
        precondition(typed["version"] as? String == "0.24.38" && typed["build"] as? Int == 95 && typed["http_status"] as? Int == 400)
        let mockToken=String(repeating:"A",count:60)+"."+String(repeating:"B",count:43)
        precondition(HPELogRequest.make(event:oldEvent,challenge:mockToken,proof:"00000000")==nil)
        let typedRequest=HPELogRequest.make(event:redacted,challenge:mockToken,proof:"00000000")!
        precondition(typedRequest.value(forHTTPHeaderField:"User-Agent")=="HorizonPE-Diagnostics")
        precondition(HPELogRequest.challenge(event:redacted)!.value(forHTTPHeaderField:"User-Agent")=="HorizonPE-Diagnostics")
        if CommandLine.arguments.count==2 {try typedRequest.httpBody!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))}
        // Existing V1 queue survives migration but cannot be sent until consent.
        queue.record(kind:.launcherPreparationFailed,metadata:m,now:now)
        let oldBytes=defaults.data(forKey:HPELogQueue.key)!
        defaults.set("acceptedV1",forKey:HPELogPreferences.key)
        if !prefs.choice.retainQueue { queue.clear() }
        precondition(defaults.data(forKey:HPELogQueue.key)==oldBytes)
        precondition(queue.read(now:now).filter{prefs.choice.permits($0.kind)}.isEmpty)
        prefs.setSwitch(true)
        precondition(queue.read(now:now).filter{prefs.choice.permits($0.kind)}.count==1)
        prefs.setSwitch(false)
        if !prefs.choice.retainQueue { queue.clear() }
        precondition(defaults.data(forKey:HPELogQueue.key)==nil)
        prefs.setSwitch(true)

        for kind in HPELogKind.allCases {
            let code = kind.requiresHTTPStatus ? 400 : nil
            let e = HPELogEvent.make(kind:kind, metadata:m, now:now,httpStatus:code)
            precondition(e.valid)
            let wire = try JSONSerialization.jsonObject(with:e.wireData()!) as! [String:Any]
            precondition(wire["http_status"] as? Int == code)
            precondition(wire["model"] as? String==HPELogMetadata.omittedModel && wire["ios"] as? String==HPELogMetadata.omittedOS)
            precondition(!HPELogEvent.make(kind:kind,metadata:m,now:now,httpStatus:kind.requiresHTTPStatus ? 399 : 400).valid)
            precondition(!HPELogEvent.make(kind:kind,metadata:m,now:now,httpStatus:600).valid)
        }
        queue.record(kind:.serverPackHTTPError,metadata:m,now:now,httpStatus:400)
        queue.record(kind:.serverPackHTTPError,metadata:m,now:now,httpStatus:400)
        queue.record(kind:.serverPackHTTPError,metadata:m,now:now,httpStatus:401)
        queue.record(kind:.serverPackHTTPError,metadata:m,now:now)
        precondition(queue.read(now:now).count == 2)
        queue.clear()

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
            let other=HPELogMetadata.make(version:"0.24.38",buildText:String(i))!
            queue.record(kind:.engineReportedFailure,metadata:other,now:now+2)
        }
        precondition(queue.read(now:now+2).count==HPELogQueue.limit)
        precondition(queue.read(now:now+HPELogQueue.lifetime+5).isEmpty)
        prefs.setSwitch(false);queue.clear()
        precondition(prefs.choice == .offV2 && defaults.object(forKey:HPELogQueue.key)==nil)
        precondition(HPELogPreferences(defaults:UserDefaults(suiteName:suite)!).choice == .offV2)
        for name in names {
            let actual=try Data(contentsOf:root.appendingPathComponent(name))
            precondition(actual==original)
        }
        defaults.set(Data(repeating:1,count:HPELogQueue.maxBytes+1),forKey:HPELogQueue.key)
        precondition(queue.read(now:now).isEmpty)
        print("PASS: minimized metadata with fixed placeholders, legacy derived queue retired, strict rejection on all HTTP paths and fixed User-Agent; one native-alert scope decision per explicit choice; fresh/V1 ON/V1 OFF, inactive/deferred/dismissed/relaunch/ordinary update, effective switch default OFF, explicit V2 enable, V1-scope pause, durable OFF/re-enable, strict metadata/wire/URL, duplicate collapse, queue cap/expiry, delivery mark and opt-out preserve original log/crash files byte-for-byte")
    }
}
