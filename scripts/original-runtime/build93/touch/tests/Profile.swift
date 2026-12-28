import Foundation
@main struct RoundTrip {
    static func main() throws {
        let p = URL(fileURLWithPath:CommandLine.arguments[1])
        let old = "jump=0.2,0.3,2.5,0.2,0\nsneak=0.65,0.85,1.15,0.8,0\n"
        try old.write(to:TouchProfile.horizon.file(in:p), atomically:true, encoding:.utf8)
        var draft = try HUDDraft(.horizon,in:p)
        precondition(draft["friends"].opacity == 0.9)
        draft["friends"].size = 5; draft["friends"].opacity = 0; draft["friends"].hidden = true; draft["friends"].custom = true; draft["friends"].x = 0.5; draft["friends"].y = 0.6
        precondition(draft["jump"].size == 2.5 && draft["jump"].opacity == 0.2)
        draft["jump"].size = 5; draft["jump"].opacity = 0
        var key=HUDKey(); key.placement.size=4.75;key.placement.opacity=0
        draft.put(key);try HUDDraft.apply([.horizon:draft], selected:.horizon,speed:100,in:p)
        let saved=try HUDDraft(.horizon,in:p);precondition(saved["jump"].size==5 && saved["jump"].opacity==0 && !saved["jump"].hidden)
        precondition(saved["friends"].size == 5 && saved["friends"].opacity == 0 && saved["friends"].hidden && saved["friends"].custom && saved["friends"].x == 0.5 && saved["friends"].y == 0.6)
        precondition(saved["sneak"].size==1.15 && saved["sneak"].opacity==0.8)
        precondition(saved[key.id].size==4.75 && saved[key.id].opacity==0 && !saved[key.id].hidden)
        let invalid=TouchPlacement("jump",in:"jump=-,-,99,-9,0");precondition(invalid.size==5 && invalid.opacity==0)
        let tiny=TouchPlacement("jump",in:"jump=-,-,-12,9,0");precondition(tiny.size==0.5 && tiny.opacity==1)
        print("PASS Swift native/custom disk round-trip, old rows, bounds")
    }
}
