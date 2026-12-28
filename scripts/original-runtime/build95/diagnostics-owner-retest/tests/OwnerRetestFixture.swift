import Foundation
@main struct OwnerRetestFixture {
    static func main() {
        let suite="HPE-owner-retest-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let prefs=HPELogPreferences(defaults:defaults)
        precondition(HPELogOwnerRetest.applies(privateFlag:true,installedBuild:"95"))
        for b in [nil,"93","94","96","999"] as [String?] { precondition(!HPELogOwnerRetest.applies(privateFlag:true,installedBuild:b)) }
        precondition(!HPELogOwnerRetest.applies(privateFlag:false,installedBuild:"95"))
        #if HORIZON_OWNER_DIAGNOSTICS_CONSENT_RETEST_B95
        precondition(HPELogOwnerRetest.privateBuildFlag)
        #else
        precondition(!HPELogOwnerRetest.privateBuildFlag)
        #endif
        func reset(_ old:HPELogChoice) {
            defaults.removeObject(forKey:HPELogOwnerRetest.seenKey)
            defaults.removeObject(forKey:HPELogOwnerRetest.resolvedKey)
            defaults.set(old.rawValue,forKey:HPELogPreferences.key)
        }
        for old in [HPELogChoice.acceptedV2,.offV2] {
            for choice in [true,false] {
                reset(old)
                let retest=HPELogOwnerRetest(defaults:defaults,enabled:true)
                precondition(prefs.choice==old && !retest.deliveryAllowed)
                precondition(!retest.offer(choice:prefs.choice,ownerVerified:false,active:true,hostReady:true))
                precondition(!retest.offer(choice:prefs.choice,ownerVerified:true,active:false,hostReady:true))
                precondition(!retest.offer(choice:prefs.choice,ownerVerified:true,active:true,hostReady:false))
                precondition(!defaults.bool(forKey:HPELogOwnerRetest.seenKey))
                precondition(retest.offer(choice:prefs.choice,ownerVerified:true,active:true,hostReady:true))
                precondition(prefs.choice==old && !retest.deliveryAllowed)
                // Dismissed/no explicit choice: old consent unchanged, but no send
                // in the private candidate, and the owner test does not repeat.
                let next=HPELogOwnerRetest(defaults:UserDefaults(suiteName:suite)!,enabled:true)
                precondition(!next.offer(choice:prefs.choice,ownerVerified:true,active:true,hostReady:true))
                precondition(!next.deliveryAllowed && prefs.choice==old)
                // Explicit choice through either the retest or the About switch.
                prefs.setSwitch(choice);next.didChooseExplicitly()
                precondition(next.deliveryAllowed && prefs.choice.consented==choice)
                precondition(!next.offer(choice:prefs.choice,ownerVerified:true,active:true,hostReady:true))
                let future=HPELogOwnerRetest(defaults:defaults,enabled:false)
                precondition(future.deliveryAllowed && prefs.choice.consented==choice)
                precondition(!future.offer(choice:prefs.choice,ownerVerified:true,active:true,hostReady:true))
            }
        }
        for old in [HPELogChoice.waitingConsent,.acceptedV1,.off] {
            reset(old)
            let privateBuild=HPELogOwnerRetest(defaults:defaults,enabled:true)
            precondition(!privateBuild.deliveryAllowed)
            precondition(!privateBuild.offer(choice:prefs.choice,ownerVerified:true,active:true,hostReady:true))
            var normal=HPELogConsentPromptSession()
            precondition(normal.offer(choice:prefs.choice,active:true,hostReady:true))
            precondition(!prefs.choice.consented)
            prefs.setSwitch(true);privateBuild.didChooseExplicitly()
            precondition(privateBuild.deliveryAllowed && prefs.choice.consented)
            precondition(!privateBuild.offer(choice:prefs.choice,ownerVerified:true,active:true,hostReady:true))
        }
        reset(.acceptedV2)
        let later=HPELogOwnerRetest(defaults:defaults,enabled:false)
        precondition(later.deliveryAllowed && prefs.choice.consented)
        precondition(!later.offer(choice:prefs.choice,ownerVerified:true,active:true,hostReady:true))
        later.didChooseExplicitly();precondition(!defaults.bool(forKey:HPELogOwnerRetest.resolvedKey))
        print("PASS: private B95 exact-build gate; verified owner only; B93 ON/OFF preserving canonical choice; no send pending decision; no repeat after dismissal/relaunch; explicit choices saved; fresh/V1 ordinary decision; future builds ignore markers")
    }
}
