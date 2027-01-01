"""Focused source contract for linked glass and unchanged guest/consent routes."""
from pathlib import Path
import hashlib, json, sys
root = Path(sys.argv[1]).resolve() if len(sys.argv) == 2 else Path.cwd()
here = Path(__file__).resolve().parent
m = json.loads((here / 'manifest.json').read_text())
p = root / m['base_source_path']
assert hashlib.sha256(p.read_bytes()).hexdigest() == m['patches'][-1]['after']
s = p.read_text()
status = s[s.index('private var connectionStatus:'):s.index('private var unlinkButton:')]
unlink = s[s.index('private var unlinkButton:'):s.index('private func connectTapped()')]
visuals = s[s.index('@ViewBuilder private var visualsControls:'):s.index('private func compactButton(')]
linked, unlinked = visuals.split('        } else {\n            if session == nil {', 1)
chat = s[s.index('private func compactButton('):s.index('var body: some View', s.index('private func compactButton('))]
assert 'Telegram подключён' in status and 'checkmark.circle.fill' in status
assert 'Text(ru ? "Отвязать" : "Unlink")' in unlink and 'frame(minHeight: 44)' in unlink
assert 'await prepareUnlink()' in unlink and 'guard tapped == session' in unlink
assert 'accessibilityLabel(Text(ru ? "Отвязать Telegram"' in unlink
assert 'ViewThatFits(in: .horizontal)' in linked and 'VStack(alignment: .leading' in linked
assert '.ultraThinMaterial' in linked and '.strokeBorder(.white.opacity(0.13)' in linked
assert '.allowsHitTesting(false)' in linked
assert 'Сначала войдите в Horizon PE' in unlinked and 'Продолжить с Google' in unlinked
assert '.disabled(session == nil)' in unlinked and 'Вход через Telegram' in unlinked
assert 'guard session != nil else { return }' in unlinked and 'guard session == nil else { return }' in unlinked
assert 'await prepareUnlink()' in chat and 'accessibilityIdentifier("launcher-chat-own-identity")' in chat
assert '.alert(ru ? "Отвязать Telegram?"' in s and 'await confirmUnlink()' in s
assert 'preferences/plan' not in s and 'await model.authenticateGoogle' in s
assert 'func googleThenLink()' in s and 'if active { await issueAndOpen() }' in s
assert 'deferredLogin = session' in s and 'UIApplication.shared.open(link.url' in s
print('HPE118_LINKED_GLASS_SOURCE_PASS (linked card, 44pt unlink, guest Google/Telegram guard, chat, explicit confirmation)')
