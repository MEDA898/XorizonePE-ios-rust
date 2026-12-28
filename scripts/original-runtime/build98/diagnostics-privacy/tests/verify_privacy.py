from pathlib import Path
import sys
root=Path(sys.argv[1]);app=(root/'ios/App.swift').read_text();ui=(root/'ios/HPELogDiagnostics.swift').read_text();core=(root/'ios/HPELogDiagnosticsCore.swift').read_text()
assert app.count('Отчёты об ошибках. Разрешить отправку разработчику технических сведений об ошибках и версии Horizon PE?')==1
assert app.count('Error reports. Allow sending technical error details and the Horizon PE version to the developer?')==1
assert '.alert("Horizon PE",' in app
assert 'private Telegram channel' in ui and 'закрытом Telegram-канале' in ui
assert 'Модель iPhone и версия iOS не считываются и не отправляются' in ui
assert 'UIDevice.current' not in ui and 'uname(' not in ui and 'utsname()' not in ui and 'systemVersion' not in ui
assert 'queue.retireLegacy()' in ui and 'hpe.anonymousDiagnostics.queue.v2.redacted' in core
assert 'static let omittedModel = "iPhone0,0"' in core and 'static let omittedOS = "0.0"' in core
assert '"model": HPELogMetadata.omittedModel, "ios": HPELogMetadata.omittedOS' in core
assert 'Self.make(version: version, buildText: String(build)) == self' in core
assert 'request.setValue("HorizonPE-Diagnostics", forHTTPHeaderField: "User-Agent")' in core
assert 'guard event.valid, let body' in core and 'let body = event.wireData()' in core
assert 'queue.record(kind:' in ui and 'HPELogRequest.challenge(event:event)' in ui and 'HPELogRequest.make(event:event' in ui
print('PASS: exact short disclosure, About destination detail, no actual device/OS reads, fixed legacy placeholders and User-Agent, revised queue and typed report paths')
