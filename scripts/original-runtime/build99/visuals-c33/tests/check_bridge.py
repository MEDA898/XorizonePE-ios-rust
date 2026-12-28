"""Source-level contract for ordinary opt-in volume pause; no Apple runtime claim."""
from pathlib import Path
import sys
stage=Path(sys.argv[1])
host=(stage/'ios/Host.swift').read_text()
home=(stage/'ios/HorizonVisuals.swift').read_text()
skin=(stage/'ios/PlayerSkins.swift').read_text()
rust=(stage/'engine/crates/horizon-client/src/ios_ffi.rs').read_text()
assert '@_silgen_name("hpe_visuals_volume_step")' in host
assert 'hpe_visuals_volume_step(direction: i32)' in rust
assert 'observe(\.outputVolume' in host
watch=host.split('class VisualsVolumeInput')[1].split('@_silgen_name')[0]
for forbidden in ('MPVolumeView','setActive(','setCategory(','setVolume(','outputVolume =','UIApplication.shared.sendAction'):
 assert forbidden not in watch
for req in ('UIApplication.willResignActiveNotification','AVAudioSession.routeChangeNotification','observation?.invalidate()','self.generation == token','visualsVolumeStep(0)'):
 assert req in watch
assert 'VisualsRecoveryLink()' in skin and 'HorizonVisualsHome()' in home
assert 'guard access.canUse, LauncherUpdateGate.shared.permitsLaunch' in home
assert 'VisualsVolumeInput.shared.stop()' in host
assert '@AppStorage("hpe.visuals.volumePause.v1") private var volumePause = false' in home
print("HPE_BUILD99_C31_EXPLICIT_PAUSE_BRIDGE_SOURCE_PASS")
