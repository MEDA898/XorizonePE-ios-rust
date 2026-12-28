import Foundation
@main struct OrdinaryConsentFixture {
 static func main() {
  let name="HPE-B96-"+UUID().uuidString
  let d=UserDefaults(suiteName:name)!
  defer { d.removePersistentDomain(forName:name) }
  let prefs=HPELogPreferences(defaults:d)
  for before in [HPELogChoice.waitingConsent,.acceptedV1,.off,.acceptedV2,.offV2] {
   for enable in [false,true] {
    if before == .waitingConsent { d.removeObject(forKey:HPELogPreferences.key) }
    else { d.set(before.rawValue,forKey:HPELogPreferences.key) }
    // Old owner test metadata must be inert, even if left behind in preferences.
    d.set(true,forKey:"hpe.anonymousDiagnostics.ownerRetest.B95.seen")
    d.set(false,forKey:"hpe.anonymousDiagnostics.ownerRetest.B95.resolved")
    var session=HPELogConsentPromptSession()
    precondition(!session.offer(choice:prefs.choice,active:false,hostReady:true))
    precondition(!session.offer(choice:prefs.choice,active:true,hostReady:false))
    let pending=before.needsScopeChoice
    precondition(session.offer(choice:prefs.choice,active:true,hostReady:true)==pending)
    precondition(!session.offer(choice:prefs.choice,active:true,hostReady:true))
    precondition(prefs.choice==before)
    precondition(prefs.choice.consented==(before == .acceptedV2))
    if pending { prefs.setSwitch(enable) }
    let next=HPELogPreferences(defaults:UserDefaults(suiteName:name)!)
    var later=HPELogConsentPromptSession()
    precondition(!later.offer(choice:next.choice,active:true,hostReady:true))
    precondition(next.choice.consented==(pending ? enable : before == .acceptedV2))
   }
  }
  print("PASS ordinary B96 consent: fresh/V1 prompt once, existing B93 ON/OFF saved, B95 test marker irrelevant, explicit decision persists")
 }
}
