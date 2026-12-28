import json,hashlib,subprocess,sys,tempfile
from pathlib import Path
root=Path(sys.argv[1]).resolve(); here=Path(__file__).resolve().parent
rustc=sys.argv[2] if len(sys.argv)>2 else 'rustc'
m=json.loads((here.parent/'manifest.json').read_text())
for n,row in m['files'].items(): assert hashlib.sha256((root/n).read_bytes()).hexdigest()==row['after'],n
p=root/'engine/crates/horizon-client-render/src/packs.rs'
s=p.read_text();a=s.index('pub mod hpe_diagnostics {');b=s.index('\nfn server_metadata(',a)
native=s[a:b];fixture=(here/'native.rs').read_text();test=fixture[fixture.index('#[test]'):]
assert native.strip()==fixture[fixture.index('pub mod hpe_diagnostics {'):fixture.index('#[test]')].strip()
f=(root/'engine/crates/horizon-client/src/ios_ffi.rs').read_text()
assert 'horizon_client::packs::hpe_diagnostics::install(report_diagnostic)' in f
assert 'unsafe extern "C" { fn hpe_diagnostic_event(kind:u32,status:u32); }' in f
ui=(root/'ios/HPELogDiagnostics.swift').read_text()
assert '@_cdecl("hpe_diagnostic_event")' in ui
assert 'DispatchQueue.main.async' in ui and 'kind.accepts(status == 0 ? nil : Int(status))' in ui
assert 'HPELogDiagnostics.shared.record(kind, httpStatus:' in ui
assert '#![forbid(unsafe_code)]' in (root/'engine/crates/horizon-client/src/lib.rs').read_text()
assert ui.count('Toggle(copy("Отчёты о логах", "Diagnostic reports")')==1
assert 'Разрешить отправку отчётов' not in ui and 'approveDisclosedConsent' not in ui
assert 'model.serviceReady && model.choice.switchOn' in ui
assert 'guard serviceReady, choice.permits(kind), kind.accepts(httpStatus)' in ui
assert 'HORIZON_INTERNAL_DIAGNOSTICS_TEST' not in ui and '/v1/test' not in ui
with tempfile.TemporaryDirectory() as td:
 path=Path(td)/'native.rs';path.write_text(native+'\n'+test);exe=Path(td)/'native'
 subprocess.run([rustc,'--edition=2024','--test',str(path),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
print('HPE_BUILD93_V5_TYPED_NATIVE_BOUNDARY_AND_EFFECTIVE_CONSENT_PASS')
