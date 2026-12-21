"""Run the shipping chat model with synthetic responses and no OS services or network."""
from pathlib import Path
import tempfile
import subprocess

source = Path("ios/LauncherChatService.swift").read_text()


def section(start, end):
    return source[source.index(start):source.index(end)]


# Replace only the Apple-framework boundaries and the HTTP transport in the temporary test target.
fixture = r'''
import Foundation
protocol ObservableObject {}
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
enum LauncherChatSkinFace { static func selectedBase64() -> String? { nil } }

actor Wire {
    static let shared = Wire()
    var sockets = 0
    var revoked = false
    var modern = false
    var avatarMode = "skin"
    var failPage = false
    func setPageFailure(_ active:Bool) { failPage=active }
    var ban = false
    var role = "owner"
    var renamed = false
    var restricted = false
    var decorations = 0
    func changeDirectory(_ value:Bool) { renamed = value }
    func restrictTarget(_ value:Bool) { restricted = value }
    var visible = true
    let target = "d1030981-6ba0-4b13-9103-000000000089"
    func upgrade() { modern=true; revoked=false }
    func changeRole(_ next:String) { role=next }
    func restrict(_ active:Bool) { ban=active }
    func setVisible(_ active:Bool) { visible=active }
    func start() { sockets += 1 }
    func stop() { sockets -= 1 }
    func revoke() { revoked=true }
    func request(_ name:String,_ bearer:String?,_ data:Data) throws -> Data {
        let user = "d1030981-6ba0-4b13-9103-000000000081"
        let body = try JSONSerialization.jsonObject(with:data) as! [String:Any]
        var row:[String:Any] = ["id":1,"nickname":"Sample","created_at":"2026-12-10T00:01:02Z","body":"Public"]
        let value:Any
        switch name {
        case "token":
            precondition(bearer == nil && body["auth_code"] as? String == "sample")
            value = ["access_token":"fake","refresh_token":"fake-2","expires_in":3600,"user":["id":user]]
        case "chat_guest_page":
            precondition(bearer == nil)
            if !modern { throw ChatFailure.response(404,"PGRST202") }
            if failPage { return Data("{malformed".utf8) }
            value=["messages":[row],"avatars":[:],"avatar_refs":[:],"has_older":false]
        case "chat_list_public_messages":
            precondition(bearer == nil)
            value = [row]
        default:
            precondition(bearer == "fake")
            row["user_id"]=user
            var profile:[String:Any]=["user_id":user, "nickname":"Sample","avatar_mode":avatarMode,"is_admin":!revoked]
            if modern {
                profile["capabilities"]=role == "owner" ? ChatAdminRight.allCases.map(\.rawValue) :
                    (role == "reader" ? ["reports"] : [])
                profile["is_admin"]=role != "cosmetic"
                profile["is_owner"]=role == "owner"
                profile["prefix"]="Сооснователь"
                if ban { profile["chat_blocked"]=true }
            }
            switch name {
            case "chat_get_profile":
                value=profile
            case "chat_member_page":
                if !modern { throw ChatFailure.response(404,"PGRST202") }
                if failPage { throw ChatFailure.transport }
                row["user_id"]=target
                row["nickname"]="Target"
                row["chat_blocked"]=restricted
                var redacted=row
                redacted["id"]=2
                redacted["user_id"]=user
                redacted["body"]="Это сообщение скрыто модерацией"
                redacted["moderation_hidden"]=true
                if ban { redacted["chat_blocked"]=true }
                value=["profile":profile,"messages":visible ? [row,redacted] : [],
                       "avatars":[:],"avatar_refs":[:],"has_older":false]
            case "chat_send_public_message":
                if ban { throw ChatFailure.response(403,"chat_blocked") }
                row["id"]=3
                value=row
            case "chat_admin_page":
                switch body["p_section"] as? String {
                case "stats": value=["players":3,"visible":3,"hidden":1,"open_reports":1,"blocked":2]
                case "reports": value=[row]
                case "blocked": value=[["id":71,"nickname":"Target","created_at":"2026-12-10T00:01:02Z"]]
                default: fatalError("unexpected page")
                }
            case "chat_admin_people":
                precondition(["Tar","Target","target"].contains(body["p_query"] as? String ?? "") && body["p_staff_only"] as? Bool == false)
                value=[["id":renamed ? "d1030981-6ba0-4b13-9103-000000000088" : target,"nickname":"Target","capabilities":["reports"]]]
            case "chat_owner_set_prefix":
                precondition((body["p_user_id"] as? String)?.lowercased()==target && body["p_prefix"] as? String=="Создатель")
                decorations += 1
                value=true
            case "chat_owner_set_tester":
                precondition((body["p_user_id"] as? String)?.lowercased()==user && body["p_enabled"] as? Bool==true)
                decorations += 1
                value=true
            case "chat_admin_capability":
                precondition((body["p_user_id"] as? String)?.lowercased()==target)
                precondition(body["p_capability"] as? String=="reports" && body["p_enabled"] as? Bool == false)
                value=true
            case "chat_admin_action":
                let block = body["p_action"] as? String == "block" && body["p_id"] as? Int == 1
                let unblock = body["p_action"] as? String == "unblock" && body["p_id"] as? Int == 71
                precondition(body.count==2 && (block || unblock))
                value=true
            case "chat_list_messages":
                var historical=row
                historical["body"]="Private"
                historical["id"]=1
                row["id"]=2
                value = [row,historical]
            case "chat_admin_queue":
                if revoked { throw ChatFailure.response(403,"chat_admin_required") }
                value = ["players":2,"visible":2,"hidden":0,"open_reports":1,"reports":[row]]
            case "chat_admin_review":
                precondition(body["p_message_id"] as? Int == 2 && body["p_hide"] as? Bool == true)
                value = true
            case "chat_set_avatar":
                precondition(body["p_pixels"] is NSNull && body["p_mode"] as? String == "off")
                avatarMode = "off"
                profile["avatar_mode"] = avatarMode
                value = profile
            case "chat_list_hidden":
                precondition(body["p_before_id"] is NSNull)
                value = [row]
            case "chat_list_blocked":
                value = [["id":user,"nickname":"Sample"]]
            case "chat_restore_message","chat_set_block": value = true
            default: fatalError("unexpected RPC \(name)")
            }
        }
        return try JSONSerialization.data(withJSONObject:value,options:.fragmentsAllowed)
    }
}
private enum ChatKeychain {
    static func read(_ service:String) -> ChatSession? { nil }
    static func clear(_ service:String) {}
    static func write(_ value:ChatSession, service:String) throws {}
}
struct LauncherChatRealtime {
    let configuration:LauncherChatConfiguration
    func watch(_ invalidate:@escaping @Sendable ()->Void) async {
        await Wire.shared.start()
        do { try await Task.sleep(for:.seconds(60)) } catch {}
        await Wire.shared.stop()
    }
}
'''
appearance = Path("ios/LauncherChatAppearance.swift").read_text()
fixture += appearance[appearance.index("enum ChatBubbleShape:"):appearance.index("struct ChatBubbleSurface:")]
fixture += appearance[appearance.index("enum ChatPhotoAvatar {"):appearance.index("    static func prepare(")] + "}\n"
social = Path("ios/LauncherChatSocial.swift").read_text()
fixture += social[social.index("enum ChatSocialFailure:"):social.index("struct ChatSocialPane:")]
fixture += section("struct LauncherChatConfiguration", "private final class ChatNoRedirect")
fixture += '''
private struct ChatTransport: Sendable {
    let config: LauncherChatConfiguration
    func request(_ segments:[String], query:[URLQueryItem] = [], body:Data, bearer:String? = nil) async throws -> Data {
        try await Wire.shared.request(segments.last!,bearer,body)
    }
'''
fixture += section("    func decode<T:Decodable>", "private enum ChatKeychain")
fixture += section("@MainActor final class LauncherChatModel", "            var bytes = Data(count:32)")
fixture += '            let verifier="sample-verifier", challenge="sample-challenge"\n'
fixture += source[source.index("            guard var request = URLComponents(url:transport.config.project"):]
fixture += Path('ios/LauncherChatAdminService.swift').read_text()
profile_core = Path("ios/LauncherAssistantCore.swift").read_text()
fixture += profile_core[profile_core.index("enum AssistantPublicProfileIntent {"):profile_core.index("    static func requestedName")] + "}\n"
fixture += Path('ios/LauncherAssistantAdminIntent.swift').read_text()
fixture += Path('ios/LauncherAssistantAdmin.swift').read_text().split('#if canImport(SwiftUI)')[0]
fixture += r'''
@main struct ChatModelTests {
    @MainActor static func main() async throws {
        let model=LauncherChatModel(config:.init(project:URL(string:"https://fixture.invalid")!,publishableKey:"fake"))
        for pass in 1...2 {
            await model.refreshVisibleFeed()
            guard case .ready(let rows)=model.guestFeed, rows.map(\.body) == ["Public"] else { fatalError("guest feed") }
            await model.authenticateGoogle { url,scheme in
                precondition(url.host == "fixture.invalid" && scheme == "dev.horizonpe.chat")
                return URL(string:"dev.horizonpe.chat://oauth/callback?code=sample&extra=ok")!
            }
            await model.refreshVisibleFeed()
            precondition(model.signedIn && model.messages.map(\.body) == ["Private","Public"])
            precondition(model.canModerate)
            let queue=try await model.adminQueue(before:nil)
            precondition(queue.reports.first?.body == "Public" && queue.players == 2)
            let saved=await model.setAvatar("off",pixels:nil)
            precondition(saved && model.profile?.avatar_mode == "off")
            let hidden=try await model.hidden(before:nil)
            let blocked=try await model.blocked(before:nil)
            try await model.restore(hidden[0].id)
            try await model.unblock(blocked[0].id)
            let done=try await model.review(2,hide:true)
            precondition(done && model.messages.map(\.body) == ["Private"])
            model.draft="Unsent"
            let read=Task { await model.readWhileOpen() }
            for _ in 1...100 where await Wire.shared.sockets == 0 { try await Task.sleep(for:.milliseconds(5)) }
            let live=await Wire.shared.sockets
            precondition(live == 1)
            read.cancel()
            await read.value
            for _ in 1...100 where await Wire.shared.sockets != 0 { try await Task.sleep(for:.milliseconds(5)) }
            let closed=await Wire.shared.sockets
            precondition(closed == 0 && model.draft == "Unsent")
            if pass == 2 {
                await Wire.shared.revoke()
                do { _ = try await model.adminQueue(before:nil); fatalError("stale role") }
                catch ChatFailure.response(403,_) {}
                precondition(!model.canModerate)
            }
            model.signOut()
            precondition(!model.signedIn && !model.canModerate && model.messages.isEmpty && model.draft.isEmpty)
        }
        await Wire.shared.upgrade()
        await model.authenticateGoogle { _,_ in URL(string:"dev.horizonpe.chat://oauth/callback?code=sample")! }
        await model.refreshVisibleFeed()
        precondition(model.managesPermissions && model.allows(.block) && !model.legacyModeration)
        let actorID = model.myID!
        let mine = AssistantAdminIntent.parse("Выдай мне значок Тестер")!
        let other = AssistantAdminIntent.parse("Поставь игроку Target префикс Создатель")!
        let selfCheck = try await AssistantAdminService.check(mine,actor:actorID,model:model)
        precondition(selfCheck.target.user == actorID)
        var approval = AssistantAdminTicket(target:selfCheck.target)
        precondition(approval.consume(approval.id,actor:UUID(),input:"да",voice:true) == nil)
        precondition(approval.consume(UUID(),actor:actorID,input:"да",voice:true) == nil)
        precondition(approval.consume(approval.id,actor:actorID,input:"да",voice:false) == nil)
        precondition(approval.consume(approval.id,actor:actorID,input:"да потом",voice:true) == nil)
        precondition(approval.consume(approval.id,actor:actorID,input:"Да!",voice:true,now:approval.created+61) == nil)
        let approved = approval.consume(approval.id,actor:actorID,input:"Да!",voice:true)!
        precondition(approval.consume(approval.id,actor:actorID,input:"да",voice:true) == nil)
        try await AssistantAdminService.apply(approved,model:model)
        let target = try await AssistantAdminService.check(other,actor:actorID,model:model)
        var proof = AssistantAdminTicket(target:target.target)
        precondition(proof.consume(proof.id,actor:actorID,input:"target",voice:false) == nil)
        let approvedTarget = proof.consume(proof.id,actor:actorID,input:"Target",voice:false)!
        await Wire.shared.changeDirectory(true)
        do { try await AssistantAdminService.apply(approvedTarget,model:model); fatalError("target changed") }
        catch AssistantAdminFailure.changed {}
        await Wire.shared.changeDirectory(false)
        let newTarget = try await AssistantAdminService.check(other,actor:actorID,model:model)
        var newProof = AssistantAdminTicket(target:newTarget.target)
        try await AssistantAdminService.apply(newProof.consume(newProof.id,actor:actorID,input:"Target",voice:false)!,model:model)
        let writes = await Wire.shared.decorations
        precondition(writes == 2)
        for blocked in [false,true] {
            await Wire.shared.restrictTarget(blocked)
            let intent = AssistantAdminIntent.parse(blocked ? "Разблокируй Target" : "Админ заблокируй Target")!
            let resolved = try await AssistantAdminService.check(intent,actor:actorID,model:model)
            precondition(resolved.target.record == (blocked ? 71 : 1) && resolved.target.user == target.target.user)
            var ticket = AssistantAdminTicket(target:resolved.target)
            try await AssistantAdminService.apply(ticket.consume(ticket.id,actor:actorID,input:"Target",voice:false)!,model:model)
        }
        await Wire.shared.restrictTarget(false)
        await Wire.shared.changeRole("reader")
        do { try await AssistantAdminService.apply(approvedTarget,model:model); fatalError("revoked") }
        catch AssistantAdminFailure.denied {}
        await Wire.shared.changeRole("owner")
        try await model.refreshAdminAccess()
        print("PASS admin via fake RPC: actor and target UUID, changed target, expiry, voice, exact name, replay, crown and tester, ban IDs, revocation")
        let retained = model.messages.map(\.id)
        await Wire.shared.setPageFailure(true)
        await model.refreshVisibleFeed()
        precondition(model.messages.map(\.id) == retained && model.feedIssue != nil)
        await Wire.shared.setPageFailure(false)
        await model.refreshVisibleFeed()
        precondition(model.feedIssue == nil)
        let stats=try await model.adminStats()
        precondition(stats.blocked==2)
        let people=try await model.adminPeople(search:"Tar",staffOnly:false,before:nil)
        let revoked=try await model.moderate(.init(person:people[0],permission:.reports))
        precondition(revoked)
        let menu=ChatAdminAction(.block,message:model.messages[0])
        precondition(menu.explanation.contains("Target") && menu.explanation.contains("Public"))
        let fromMenu=try await model.moderate(menu)
        let reports=try await model.adminEntries(.reports,before:nil)
        let fromCard=try await model.moderate(.init(.block,entry:reports[0]))
        precondition(fromCard && fromMenu)
        await Wire.shared.changeRole("reader")
        await model.refreshVisibleFeed()
        precondition(model.canModerate && model.allows(.reports) && !model.managesPermissions && !model.allows(.block))
        await Wire.shared.changeRole("cosmetic")
        await model.refreshVisibleFeed()
        precondition(model.profile?.prefix=="Сооснователь" && !model.canModerate)
        await Wire.shared.restrict(true)
        let denied=await model.send("race")
        precondition(!denied && model.chatBlocked && model.pendingMessage==nil)
        precondition(model.messages[1].moderation_hidden==true && model.messages[1].chat_blocked==true)
        await Wire.shared.setVisible(false)
        await model.refreshVisibleFeed()
        precondition(model.messages.isEmpty && model.chatBlocked)
        await Wire.shared.restrict(false)
        await model.refreshVisibleFeed()
        precondition(!model.chatBlocked)
        let sent=await model.send("allowed")
        precondition(sent)
        model.signOut()
        precondition(!model.chatBlocked && !model.managesPermissions)
        await model.refreshVisibleFeed()
        await Wire.shared.setPageFailure(true)
        await model.refreshVisibleFeed()
        guard case .ready(let retainedGuest)=model.guestFeed,
              retainedGuest.map(\.id)==[1], model.feedIssue != nil else { fatalError("guest refresh removed page") }
        print("PASS member status, empty room, block race, grants, role refresh, menu and report actions")
        print("PASS model with fake transport, Google callback, relogin, guest/member feeds, avatar, restoration, role revocation, cancellation and draft")
    }
}
'''
with tempfile.TemporaryDirectory() as tmp:
    swift = Path(tmp) / "ChatModel.swift"
    binary = Path(tmp) / "ChatModel"
    # The model's release dashboard methods also reference these production DTOs.
    reporter = Path("ios/ReleaseInstallReporter.swift").read_text()
    swift.write_text(fixture + "\n" + reporter[reporter.index("struct ReleaseLaunchStats:"):])
    subprocess.run(["swiftc", "-swift-version", "5", "-parse-as-library", str(swift), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
