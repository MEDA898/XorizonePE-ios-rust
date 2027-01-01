"""Actual B115 Swift deep-link helper and live sheet flow logic with fixture auth/HTTP/OpenURL."""
from pathlib import Path
import os,subprocess,tempfile,hashlib,json,sys
root=Path(sys.argv[1]).resolve(); here=Path(__file__).resolve().parent
m=json.loads((here/'manifest.json').read_text())
for n,h in m['after'].items():assert hashlib.sha256((root/n).read_bytes()).hexdigest()==h,n
s=(root/'ios/TelegramLinkButton.swift').read_text()
model=(root/'ios/LauncherChatService.swift').read_text()
assert 'telegramRequest("issue_link_v2", as: HorizonTelegramLinkCode.self)' in model
assert 'telegramRequest("issue_link", as: HorizonTelegramLinkCode.self)' not in model
assert 't.me/HorizonPE_bot?start=link_' in s
assert 'UIPasteboard' not in s and 'Скопировать код' not in s and 'Text(verbatim: value)' not in s
assert 'openURL(link.url)' in s and 'model.telegramConnected' in s
assert 'if model.signedIn && !model.telegramConnected { await issueAndOpen() }' in s
assert 'afterReturn && awaitingConfirmation ? [0, 400_000_000, 900_000_000] : [0]' in s
assert 'HorizonAccountPlanCard' in s and 'Ваш план: Free' in s
# Real helper and operation functions from staged files, not a rewritten model.
helpers=s[s.index('private struct HorizonTelegramLinkSession:'):s.index('private struct HorizonTelegramLinkSheet:')]
sheet=s[s.index('private struct HorizonTelegramLinkSheet:'):s.index('// Display-only.')]
props=sheet[sheet.index('    private var ru:'):sheet.index('    var body: some View')].replace('HPELocalize.language == "ru"','true')
methods=sheet[sheet.index('    @MainActor private func startFlight()'):sheet.index('    @MainActor private func googleThenLink()')]
methods+=sheet[sheet.index('    @MainActor private func issueAndOpen()'):].rstrip()
assert methods.endswith('}')
methods=methods[:-1]  # remove original View's closing brace
extension=model[model.index('// The same already-authenticated account and no-redirect transport as Chat.'):].strip()
src=(here/'test-fixture.swift.inc').read_text()+'\n'+extension+'\n'+helpers+'\n'
src+='''@MainActor final class LinkSheetFixture {
    let model = LauncherChatModel()
    var phase = FixturePhase.active
    private var operation: HorizonTelegramLinkFlight?
    private var pending: HorizonTelegramPending?
    var googleAttempt: UUID?
    var visible = true
    var issue: String?
    var opened: [URL] = []
    var acceptOpen = true
    func openURL(_ url: URL, completion: (Bool) -> Void) {
        opened.append(url); completion(acceptOpen)
    }
'''
src+=props+methods+'\n'+(here/'test-cases.swift.inc').read_text()
with tempfile.TemporaryDirectory() as td:
    d=Path(td);fixture=d/'fixture.swift';fixture.write_text(src)
    swift=os.environ.get('SWIFTC','swiftc')
    subprocess.run([swift,'-frontend','-parse','-swift-version','5',str(root/'ios/TelegramLinkButton.swift'),str(root/'ios/LauncherChatService.swift')],check=True)
    subprocess.run([swift,'-swift-version','5','-parse-as-library',str(fixture),'-o',str(d/'test')],check=True)
    subprocess.run([str(d/'test')],check=True)
