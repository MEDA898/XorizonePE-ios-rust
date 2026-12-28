"""Offline source structural check; not a claim of device UI behavior."""
from pathlib import Path
import sys
root=Path(sys.argv[1])
app=(root/"ios/App.swift").read_text()
ui=(root/"ios/HPELogDiagnostics.swift").read_text()
core=(root/"ios/HPELogDiagnosticsCore.swift").read_text()
assert '.alert("Horizon PE",\n               isPresented: Binding(get: { diagnostics.promptVisible }' in app
assert 'Отчёты об ошибках.' in app
assert app.count('Button(diagnosticCopy("Выключить", "Disable")) { diagnostics.resolveConsentPrompt(false) }')==1
assert app.count('Button(diagnosticCopy("Включить", "Enable")) { diagnostics.resolveConsentPrompt(true) }')==1
assert '.onChange(of:diagnosticPromptHostReady)' in app
assert 'didBecomeActiveNotification' in app
assert 'diagnostics.offerConsentPrompt(active: appIsActive, hostReady: diagnosticPromptHostReady)' in app
assert 'set: { if !$0 { diagnostics.dismissConsentPrompt() } }' in app
assert '&& !diagnostics.promptVisible' in app
assert 'HorizonVisualsIntroReleaseBuild' in app
assert 'HPELogLaunchOrder.introPending(eligible:visualsIntroEligible' in app
assert 'accessChecking:visualsAccess.status == .checking' in app
assert 'HPELogLaunchOrder.notesReady(stable:startupPresentationHostStable' in app
assert 'HPELogLaunchOrder.consentReady(stable:startupPresentationHostStable' in app
assert 'visualRoutePending:routeToVisuals, notesDue:installedNotesPending' in app
assert '.onChange(of:startupNotesHostReady)' in app
assert 'guard startupNotesHostReady else { return }' in app
assert '!visualsPresented && !launcherPageIsPresented && page == nil' in app
assert 'lastNotesBuild = max(lastNotesBuild, installedNotesBuild)' in app
assert 'hasSeenVisuals = true' in app
assert 'case .acceptedV2' not in app # all persisted choice logic remains in the core
assert 'func dismissConsentPrompt() { promptVisible = false }' in ui
assert 'guard choice.needsScopeChoice else { return }\n        setSwitch(enabled)' in ui
assert 'if enabled { retryOnLauncherAppearance() }' in ui
assert 'guard !attemptedThisLaunch, serviceReady, choice.consented' in ui
assert 'guard serviceReady, choice.permits(kind)' in ui
assert 'activeSession?.invalidateAndCancel()' in ui
settings=ui[ui.index("struct HPELogDiagnosticsControl"):]
assert settings.count('Toggle(')==1 and 'Button(' not in settings
assert 'model.serviceReady && model.choice.switchOn' in settings
assert '.acceptedV2 : HPELogChoice.offV2' in core
print("PASS: launcher-native alert actions, dismissal no consent, service/choice gating, one About toggle, no redirect, optional popup isolation, intro→notes→consent sequence wired")
