"""Verify the actual existing card's exact copy and unchanged UI; execute the
pure data properties via a real Swift host compiler, not a mock rendering."""
from pathlib import Path
import hashlib,subprocess,tempfile,sys,json
root=Path(sys.argv[1]).resolve();s=(root/'ios/PanelDesign.swift').read_text()
expected={'rows': [['eye', 'Добавлен Horizon Visuals с игровым меню, визуальными эффектами, настройкой HUD, косметикой и компаньонами.', 'Added Horizon Visuals with an in-game menu, visual effects, HUD customization, cosmetics and companions.'], ['person.crop.circle.badge.checkmark', 'В Horizon Visuals доступны тарифы Free и Premium. Аккаунт Horizon PE можно привязать к Telegram.', 'Horizon Visuals offers Free and Premium plans. Your Horizon PE account can be linked to Telegram.'], ['gyroscope', 'Добавлено управление камерой с помощью гироскопа и настройка чувствительности.', 'Added gyroscope camera controls and adjustable sensitivity.'], ['speedometer', 'Улучшены плавность игры, поддержка ProMotion и производительность на iPhone.', 'Improved game smoothness, ProMotion support and performance on iPhone.'], ['memorychip', 'Оптимизирована работа шейдеров и снижена нагрузка на память.', 'Optimized shader operation and reduced memory usage.'], ['server.rack', 'Улучшено подключение к серверам. Исправлены ошибки загрузки и применения серверных наборов ресурсов.', 'Improved server connectivity. Fixed downloading and applying server resource packs.'], ['puzzlepiece', 'Доработана поддержка оригинальных модов. Добавлены импорт локальных дополнений и улучшения каталога.', 'Improved support for original mods, added local add-on import and improved the catalog.'], ['magnifyingglass', 'Исправлены поиск предметов и рецептов в JEI, включая русские названия.', 'Fixed item and recipe searches in JEI, including Russian names.'], ['tray.and.arrow.down', 'Исправлены ошибки повторного входа в мир, загрузки ресурсов и отображения игрового интерфейса.', 'Fixed re-entering worlds, resource loading and in-game interface display.'], ['bubble.left', 'Добавлены публичные ID игроков и поиск пользователей по имени или ID в чате.', 'Added public player IDs and user search by name or ID in chat.'], ['cursorarrow.click', 'Доработан Horizon Assistant: улучшены точность курсора, распознавание запросов и управление лаунчером.', 'Improved Horizon Assistant cursor accuracy, request recognition and launcher controls.'], ['keyboard', 'Исправлены ошибки сенсорного управления и экранной клавиатуры.', 'Fixed touch controls and the on-screen keyboard.'], ['checkmark.shield', 'Повышена общая стабильность приложения.', 'Improved overall application stability.']], 'subtitle': ['Horizon Visuals, гироскоп и улучшения игры', 'Horizon Visuals, gyroscope and gameplay improvements'], 'body_sha256': '8d4de351a7d9e94b21be182189c68405118e0e190b64a1820c6119daa054743d'}
start=s.index('    private var lines:',s.index('struct ReleaseNotesCard: View'))
end=s.index('    var body: some View {',start)
data=s[start:end]
assert hashlib.sha256(s[end:].encode()).hexdigest()==expected['body_sha256'],'card UI changed'
assert s.count('struct ReleaseNotesCard: View')==1
assert s.count(r'HPELocalize.text("Что нового · \(PanelLook.version)")')==1
assert s.count('PanelLook.isRelease ? HPELocalize.text("Релиз")')==1
assert s.count('PanelLook.version == "0.25.0", PanelLook.isRelease, PanelLook.approvedReleaseNotes')==2
assert data.count('let entries: [(String, String, String)]')==1
assert all(data.count(row[1])==1 and data.count(row[2])==1 for row in expected['rows'])
assert all(data.count(q)==1 for q in expected['subtitle'])
# Run exact production computed properties, replacing only private access and
# the global OS locale/bundle seams for deterministic RU/EN/version tests.
swift='\n'.join([
'enum PanelLook { static var version = "0.25.0"; static var build = 114; static var isRelease = true; static var isAlpha = false; static var approvedReleaseNotes = true }',
'enum HPELocalize { static var language = "ru" }',
'struct Card {',data.replace('private var lines','var lines',1).replace('private var summary','var summary',1),'}',
'let card = Card()',
'let rows: [(String,String,String)] = ['+','.join('('+','.join(json.dumps(a,ensure_ascii=False) for a in row)+')' for row in expected['rows'])+']',
'precondition(card.lines.count == 13)',
'for (index,row) in rows.enumerated() { precondition(card.lines[index].0 == row.0 && card.lines[index].1 == row.1) }',
'precondition(card.summary == '+json.dumps(expected['subtitle'][0],ensure_ascii=False)+')',
'HPELocalize.language = "en"',
'for (index,row) in rows.enumerated() { precondition(card.lines[index].0 == row.0 && card.lines[index].1 == row.2) }',
'precondition(card.summary == '+json.dumps(expected['subtitle'][1],ensure_ascii=False)+')',
'PanelLook.approvedReleaseNotes = false; precondition(card.lines.count != 13)',
'PanelLook.approvedReleaseNotes = true; PanelLook.isRelease = false; precondition(card.lines.count != 13)',
'PanelLook.isRelease = true; PanelLook.version = "0.24.38"; PanelLook.build = 68; precondition(card.lines.count == 12)',
'print("HPE_0250_WHATS_NEW_13_RU_EN_ITEMS_AND_LEGACY_GATES_PASS")',
])
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'main.swift';p.write_text(swift);exe=p.with_suffix('')
 subprocess.run(['swiftc','-swift-version','5',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)

access=(root/'ios/VisualsTestAccess.swift').read_text()
assert hashlib.sha256(access.split('    var notice: String {')[0].encode()).hexdigest()=='32b432aa63df994e229c593d60b9d6539d91cc6cad9cf270fbd2f61ff5a6dab7'
assert hashlib.sha256(access.split('    var title: String {')[1].encode()).hexdigest()=='1ec1a367f373a7d73b854facd41959db6f2dd2e2cc5f8175cc4a906982a9c999'
notice=access.split('    var notice: String {')[1].split('    var title: String {')[0]
assert 'тест' not in notice.lower() and 'test ' not in notice.lower()
assert 'status == .allowed' in access
print('HPE114_RELEASE_ACCESS_COPY_ONLY_LEASE_UNCHANGED_PASS')
