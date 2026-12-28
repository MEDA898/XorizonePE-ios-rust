from pathlib import Path
import sys
r=Path(sys.argv[1]);a=(r/'ios/App.swift').read_text();u=(r/'ios/HPELogDiagnostics.swift').read_text();c=(r/'ios/HPELogDiagnosticsCore.swift').read_text()
assert 'chatModel.signedIn && chatModel.profileResolved && chatModel.managesPermissions' in a
assert 'chatModel.profile?.user_id == chatModel.myID && chatModel.myID != nil' in a
assert '.onChange(of:diagnosticOwnerVerified)' in a and 'offerDiagnosticsIfReady()' in a
assert 'diagnostics.offerOwnerRetest(active: appIsActive, hostReady: diagnosticPromptHostReady,' in a
assert 'HPELogLaunchOrder.consentReady(stable:startupPresentationHostStable' in a
assert 'Button(diagnosticCopy("Выключить", "Disable")) { diagnostics.resolveConsentPrompt(false, ownerVerified: diagnosticOwnerVerified) }' in a
assert 'Button(diagnosticCopy("Включить", "Enable")) { diagnostics.resolveConsentPrompt(true, ownerVerified: diagnosticOwnerVerified) }' in a
assert 'HORIZON_OWNER_DIAGNOSTICS_CONSENT_RETEST_B95' in c and 'privateFlag && installedBuild == "95"' in c
assert 'guard enabled && ownerVerified && active && hostReady && !choice.needsScopeChoice' in c
assert 'defaults.set(true, forKey: Self.seenKey)' in c and 'defaults.set(true, forKey: Self.resolvedKey)' in c
assert 'guard ownerVerified else { ownerRetestPrompt = false; promptVisible = false; return }' in u
assert 'ownerRetest.didChooseExplicitly()' in u and 'ownerRetest.deliveryAllowed, choice.permits(kind)' in u and 'ownerRetest.deliveryAllowed, choice.consented' in u
assert 'func dismissConsentPrompt() { promptVisible = false }' in u
assert 'prefs.setSwitch(value)' in u and 'prefs.setSwitch' not in c[c.index('struct HPELogOwnerRetest'):c.index('// Release metadata')]
# Verification is based on the production server-authenticated owner's role.
if (r/'ios/LauncherChatService.swift').exists() and (r/'ios/LauncherChatAdminService.swift').exists():
 service=(r/'ios/LauncherChatService.swift').read_text();admin=(r/'ios/LauncherChatAdminService.swift').read_text()
 assert 'var canModerate: Bool { signedIn && !adminDenied && profile?.is_admin == true && profile?.user_id == myID }' in service
 assert 'var managesPermissions: Bool { canModerate && profile?.is_owner == true }' in admin
 assert 'rpc("chat_get_profile"' in service
print('PASS: private B95-only flag/build, current authenticated owner gate and alert actions, ordinary launch order, no re-consent reset, queue/send pause until explicit choice')
