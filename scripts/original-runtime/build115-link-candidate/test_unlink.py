"""Actual B115 Swift unlink methods and helper, with fixture auth/HTTP/OpenURL."""
from pathlib import Path
import os,subprocess,tempfile,hashlib,json,sys
root=Path(sys.argv[1]).resolve(); here=Path(__file__).resolve().parent
m=json.loads((here/'unlink-manifest.json').read_text())
for n,h in m['after'].items():assert hashlib.sha256((root/n).read_bytes()).hexdigest()==h,n
s=(root/'ios/TelegramLinkButton.swift').read_text()
model=(root/'ios/LauncherChatService.swift').read_text()
assert 'telegramRequest("issue_link_v2", as: HorizonTelegramLinkCode.self)' in model
assert 'unlinkRequest("app_unlink_prepare_v2", as: HorizonTelegramUnlinkPreparation.self)' in model
assert 'unlinkRequest("app_unlink_decide_v2",' in model
assert 'fields: ["unlink_id": unlinkID.uuidString.lowercased(), "decision": "accept"]' in model
assert 'UIPasteboard' not in s and 'Скопировать код' not in s
assert 'ViewThatFits(in: .horizontal)' in s and 'connectionStatus.fixedSize(horizontal: true, vertical: false)' in s
assert 'VStack(alignment: .leading, spacing: 6) {\n                        connectionStatus\n                        unlinkButton' in s
assert '"Telegram аккаунт"' in s and 'identifier + "-status"' in s and 'identifier + "-unlink"' in s
assert '.alert(ru ? "Отвязать Telegram?"' in s and 'Button(ru ? "Отмена" : "Cancel", role: .cancel) { clearUnlink() }' in s
assert s.count('await confirmUnlink()') == 1
assert s.count('model.confirmTelegramUnlink(intent.unlinkID)') == 1
assert 'guard !initiallyStarted else { return }' in s
assert 'request.initialOperation(session: session, connected: model.telegramConnected)' in s
assert 'openSheet(.connect)' in s and 'openSheet(.unlink)' in s
assert '.sheet(item: $sheetRequest)' in s
assert 'HorizonTelegramLinkSheet(model: model, request: request)' in s and 'private struct HorizonTelegramLinkSheet: View {\n    @ObservedObject var model: LauncherChatModel\n    let request: HorizonTelegramSheetRequest' in s
assert 'HorizonAccountPlanCard' in s and 'Ваш план: Free' in s
helpers=s[s.index('private struct HorizonTelegramLinkSession:'):s.index('private struct HorizonTelegramLinkSheet:')]
sheet=s[s.index('private struct HorizonTelegramLinkSheet:'):s.index('// Display-only.')]
props=sheet[sheet.index('    private var ru:'):sheet.index('    var body: some View')].replace('HPELocalize.language == "ru"','true')
methods=sheet[sheet.index('    @MainActor private func startFlight()'):sheet.index('    @MainActor private func googleThenLink()')]
methods+=sheet[sheet.index('    @MainActor private func issueAndOpen()'):].rstrip()
assert methods.endswith('}')
methods=methods[:-1]
extension=model[model.index('// The same already-authenticated account and no-redirect transport as Chat.'):].strip()
src=(here/'unlink-test-fixture.swift.inc').read_text()+'\n'+extension+'\n'+helpers+'\n'
src+='''@MainActor final class UnlinkSheetFixture {
    let model = LauncherChatModel()
    var phase = FixturePhase.active
    private var operation: HorizonTelegramLinkFlight?
    private var pending: HorizonTelegramPending?
    var googleAttempt: UUID?
    var visible = true
    var issue: String?
    private var unlinkIntent: HorizonTelegramUnlinkIntent?
    var showUnlink = false
    var unlinkNotice: String?
    var opened: [URL] = []
    func openURL(_ url: URL, completion: (Bool) -> Void) {
        opened.append(url); completion(true)
    }
'''
src+=props+methods+'\n'+(here/'unlink-test-cases.swift.inc').read_text()
with tempfile.TemporaryDirectory() as td:
    d=Path(td);fixture=d/'fixture.swift';fixture.write_text(src)
    swift=os.environ.get('SWIFTC','swiftc')
    subprocess.run([swift,'-frontend','-parse','-swift-version','5',str(root/'ios/TelegramLinkButton.swift'),str(root/'ios/LauncherChatService.swift')],check=True)
    subprocess.run([swift,'-swift-version','5','-parse-as-library',str(fixture),'-o',str(d/'test')],check=True)
    subprocess.run([str(d/'test')],check=True)
