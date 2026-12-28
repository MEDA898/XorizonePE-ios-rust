import hashlib,json,sys
from pathlib import Path
base=Path(sys.argv[1]).resolve()
m=json.loads(Path(__file__).resolve().parents[1].joinpath("manifest.json").read_text())
sha=lambda p: hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
for name,row in m["host_files"].items():
 assert sha(base/name)==row["after"],name
app=(base/"ios/App.swift").read_text()
section=app[app.index("@ViewBuilder private var about"):app.index("@ViewBuilder private func flightRows")]
assert section.index("ReleaseAccountConsentControl") < section.index("HPELogDiagnosticsControl()")
assert section.index("Отдельно учитывать гостевой код") < section.index("HPELogDiagnosticsControl()")
assert "HORIZON_INTERNAL_DIAGNOSTICS_TEST" not in app and "HPEInternalDiagnosticsCheck()" not in app
assert app.count("HPELogDiagnostics.shared.record(")==1
host=(base/"ios/Host.swift").read_text()
assert "HPELogDiagnostics.shared.record(.engineRejectedStart)" in host
assert "HPELogDiagnostics.shared.record(.engineReportedFailure)" in host
core=(base/"ios/HPELogDiagnosticsCore.swift").read_text()
ui=(base/"ios/HPELogDiagnostics.swift").read_text()
assert "#if HORIZON_ANONYMOUS_DIAGNOSTICS" in ui and "#else\n        return false" in ui
assert "guard serviceReady, choice.consented" in ui and "guard !attemptedThisLaunch, serviceReady, choice.consented" in ui
assert "queue.clear()" in ui and "queue.markDelivered" in ui
assert "Отчёты о логах" in ui and "Diagnostic reports" in ui
assert "HPELogChoice.waitingConsent" in core and "HPELogChoice.off.rawValue" in core
for token in ("FileManager", "Data(contentsOf:", "latest.log", "crash-reports", "URLSession.shared", "UIDevice.current.name", "identifierForVendor"):
 assert token not in core and token not in ui,token
assert "https://horizon-pe-logs.akulicevt.workers.dev/v1/report" in core and "https://horizon-pe-logs.akulicevt.workers.dev/v1/challenge" in core
assert "/v1/test" not in core and "/v1/test" not in ui
assert "SHA256.hash(data:data)" in ui and "deadline" in ui and "withTaskCancellationHandler" in ui
assert "RELEASE_SIGNING_KEY" not in core+ui and "TEST_TOKEN" not in core+ui
print("PASS: exact About row, old test absent, compile gate fail-closed, cancellable bounded work, no admission secret or original log access")
