"""Offline source and exact reversible-overlay verification; no network or private token."""
from pathlib import Path
import hashlib, json, re, subprocess, sys
root=Path(sys.argv[1]).resolve(); here=Path(__file__).resolve().parent
manifest=json.loads((here/'manifest.json').read_bytes());sha=lambda data: hashlib.sha256(data).hexdigest()
assert sha((here/'host.patch').read_bytes())==manifest['patch_sha256']
paths=set(manifest['files'])
assert paths=={'ios/App.swift','ios/HPEInternalDiagnosticsTest.swift','ios/HPEInternalDiagnosticsTestCore.swift'}
assert {v.split('\t',2)[2] for v in subprocess.check_output(['git','apply','--numstat',str(here/'host.patch')],text=True).splitlines()}==paths
for path,row in manifest['files'].items():
 p=root/path; assert p.is_file() and not p.is_symlink() and sha(p.read_bytes())==row['after'],path
app=(root/'ios/App.swift').read_text(); ui=(root/'ios/HPEInternalDiagnosticsTest.swift').read_text();core=(root/'ios/HPEInternalDiagnosticsTestCore.swift').read_text()
assert app.count('HPEInternalDiagnosticsCheck()')==1
assert '#if HORIZON_INTERNAL_DIAGNOSTICS_TEST && os(iOS)\n            HPEInternalDiagnosticsCheck()\n            #endif' in app
assert 'private var about: some View' in app[:app.index('HPEInternalDiagnosticsCheck()')]
assert ui.startswith('#if HORIZON_INTERNAL_DIAGNOSTICS_TEST && os(iOS)\n') and ui.rstrip().endswith('#endif')
assert core.startswith('#if HORIZON_INTERNAL_DIAGNOSTICS_TEST\n') and core.rstrip().endswith('#endif')
payload=core[core.index('struct HPEDiagnosticsTestPayload'):core.index('    private init')]
assert re.findall(r'let (\w+): (\w+)',payload)==[('version','String'),('build','Int'),('model','String'),('ios','String')]
assert '"iPhone17,1": "iPhone 16 Pro"' in core
assert 'https://horizon-pe-logs.akulicevt.workers.dev/v1/test' in core and '/v1/report' not in app+ui+core
assert 'configuration.build == payload.build' in core and 'guard !sending, let payload, let configuration, configuration.build == payload.build' in ui
assert '.buttonStyle(.borderedProminent)' in ui and '.disabled(!ready || sending)' in ui
assert 'URLSessionConfiguration.ephemeral' in core and 'completionHandler(nil)' in core
assert all(x in core for x in ['sessionConfiguration.httpCookieStorage = nil','sessionConfiguration.urlCache = nil','sessionConfiguration.urlCredentialStorage = nil','request.httpShouldHandleCookies = false'])
assert 'Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")' in ui and 'UIDevice.current.systemVersion' in ui
assert 'identifierForVendor' not in ui+core and 'UserDefaults' not in ui+core and 'Keychain' not in ui+core
assert ui.count('HPEDiagnosticsTestTransport.send(')==1 and 'onAppear' not in re.sub(r'//[^\n]*','',ui) and 'task {' not in ui
assert 'HPEInternalDiagnosticsTest", withExtension: "plist"' in core and 'Data(contentsOf: url)' in core
assert 'log(' not in ui+core and 'print(' not in ui+core
# The About insertion is the only App.swift change; the original analytics preferences remain byte-for-byte unchanged.
strip=app.replace('            #if HORIZON_INTERNAL_DIAGNOSTICS_TEST && os(iOS)\n            HPEInternalDiagnosticsCheck()\n            #endif\n','',1).encode()
assert sha(strip)==manifest['files']['ios/App.swift']['before']
print('HPE_INTERNAL_DIAGNOSTICS_TEST_OFFLINE_SOURCE_GATE_PASS')
