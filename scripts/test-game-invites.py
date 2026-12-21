"""Run actual 26.3 Swift button handlers with fake UI, FFI and authenticated RPCs.
With an optional clean engine path, also run the pinned transport on loopback.
"""
from pathlib import Path
import tempfile, subprocess, shutil, sys
root = Path(__file__).resolve().parents[1]
ios = root/'ios'
game = (ios/'GameFriends.swift').read_text()
social = (ios/'LauncherChatSocial.swift').read_text()
assert 'Button("Пригласить") { game.send(peer,model:model) }' in game
assert 'Button("Принять") { Task { await answer(invite,accept:true) } }' in social
stub = '''
import Foundation
enum UIApplication { static let shared=App() }
final class App { enum Phase { case active,background }; var applicationState=Phase.active }
final class Feedback { static let shared=Feedback(); var starting=false }
var state:Int32=4, reserved=false, submitted=false, revoked=false
func partyCommand(_ op:Int32,_ bytes:UnsafeMutablePointer<UInt8>)->Int32 {
    switch op {
    case 0:return state
    case 1: reserved=true
    case 2:
        guard reserved else { return 0 }
        for i in 0..<9 { bytes[i]=65 }
    case 3: submitted=true
    case 5: return submitted ? 1 : 0
    case 7: reserved=false; revoked=true
    case 9: return 1
    default:return 0
    }
    return 1
}
@MainActor final class LauncherChatModel {
    let host=UUID(), guest=UUID()
    var myID:UUID?, chatBlocked=false, ref:UUID?, cancelled=false, consumed=false
    func gameInvite<T>(_ action:String,ref:UUID,peer:UUID?=nil,kind:String?=nil,route:String?=nil,id:Int64?=nil) async throws -> T {
        if action=="send" {
            precondition(peer==guest && myID==host && kind=="world" && route?.count==9)
            self.ref=ref
            return ChatSocialSent(id:7,state:"pending") as! T
        }
        guard action=="consume", !consumed, !cancelled, myID==guest, self.ref==ref, id==7 else {
            throw HorizonInviteFailure.rejected
        }
        consumed=true
        return GameTicket(sender:host,recipient:guest,issued:Date(),expires:Date().addingTimeInterval(40),
              route:String(repeating:"A",count:9),reference:ref.uuidString,kind:"world",id:7) as! T
    }
    func cancelWorldInvite(_ ref:UUID) async throws { if ref==self.ref { cancelled=true } }
    func social(_ action:String,id:Int64,answer:String) async throws -> ChatSocialAnswer {
        precondition(action=="invite_answer" && id==7 && answer=="accepted")
        return ChatSocialAnswer(state:"accepted",kind:.world,reference:ref?.uuidString)
    }
    func refreshSocial() async throws {}
}
'''
stub+=social[social.index('enum ChatInviteKind'):social.index('struct ChatSocialPost')]
stub+=social[social.index('struct ChatSocialInvite'):social.index('struct ChatSocialSnapshot')]
stub+=social[social.index('struct ChatSocialAnswer'):social.index('struct ChatSocialAuthorStyle')]
stub+=game[game.index('@MainActor private enum Party'):game.index('    private func failureAlert')].replace(': ObservableObject','').replace('@Published ','').replace('private var panel:UIHostingController<FriendPanel>?','')
stub+='    private func failureAlert() {}\n    private func open(_ model:LauncherChatModel) {}\n    func close() {}\n'
stub+=game[game.index('    func monitor('):game.index('    func close()')]
stub+=game[game.index('    func send('):game.index('private struct FriendPanel')]
stub+='''
@MainActor final class Banner {
    let model:LauncherChatModel
    init(_ model:LauncherChatModel) { self.model=model }
    var working=false, dismissed=Set<Int64>(), response:String?
'''
stub+=social[social.index('    private func answer(_ invite:'):].split('\n}',1)[0]+ '\n'
stub+='''
    func accept() async {
        await answer(.init(id:7,nickname:"Host",kind:.world,outgoing:false,state:"pending",remaining:40),accept:true)
    }
}
@main enum Run {
    @MainActor static func main() async throws {
        let m=LauncherChatModel(), game=GameFriends.shared
        let peer=ChatSocialPeer(id:m.guest,nickname:"Guest",friends:true,outgoing:nil,thread:nil)
        m.myID=m.host
        Feedback.shared.starting=true
        game.monitor(m)
        try await Task.sleep(for:.milliseconds(100))
        game.send(peer,model:m)
        try await Task.sleep(for:.milliseconds(50))
        precondition(m.ref != nil && reserved && game.busy)
        game.cancelInvitation()
        try await Task.sleep(for:.milliseconds(50))
        precondition(revoked && m.cancelled && !game.busy)
        game.stop()
        Feedback.shared.starting=false
        m.myID=m.guest
        var launches=0
        game.install(m) { launches+=1; Feedback.shared.starting=true; state=1; return true }
        let banner=Banner(m)
        await banner.accept()
        precondition(launches==0 && !submitted)
        m.cancelled=false
        await banner.accept()
        precondition(launches==1 && submitted && banner.response=="Подключение подтверждено.")
        Feedback.shared.starting=false
        await banner.accept()
        precondition(launches==1)
        print("PASS 26.3 send, revoke, denied consume, accept, launch, admission, replay (mock RPC + FFI)")
    }
}
'''
with tempfile.TemporaryDirectory() as temp:
    d=Path(temp)
    (d/'Fixture.swift').write_text(stub)
    subprocess.run(['swiftc','-swift-version','5',ios/'HorizonInviteBridge.swift',d/'Fixture.swift','-o',d/'test'],check=True)
    subprocess.run([d/'test'],check=True)
    if len(sys.argv)>1:
        engine=Path(sys.argv[1]).resolve()
        for f in ['Cargo.toml','Cargo.lock']: shutil.copy(engine/f,d)
        shutil.copytree(engine/'crates',d/'crates')
        subprocess.run([sys.executable,root/'scripts/integrate.py',d],check=True)
        tests=d/'crates/horizon-relay/tests/tunnel.rs'
        with tests.open('a') as f: f.write((root/'scripts/bridge/pe_tunnel_test.rs').read_text())
        bridge=root/'scripts/bridge'
        with tests.open('a') as f: f.write((bridge/'pe_party_test.rs').read_text())
        shutil.copy(bridge/'pe_private_world.rs',tests.parent)
        # The loopback relay has a random local port. Inject it only in the test.
        party=(bridge/'pe_invites.rs').read_text().replace('const RELAY: Option<&str> = option_env!("HPE_SOCIAL_RELAY");','')
        (tests.parent/'pe_invites.rs').write_text(party.replace('RELAY.', 'RELAY_ADDR.get().map(String::as_str).'))
        # Build only the two upstream network crates, using the pinned lockfile versions.
        (d/'Cargo.toml').write_text("""[workspace]
members=["crates/horizon-friends","crates/horizon-relay"]
resolver="3"
[workspace.package]
edition="2024"
license="MIT"
rust-version="1.95"
[workspace.lints.rust]
""")
        subprocess.run(['cargo','test','--test','tunnel'],cwd=d,check=True)
