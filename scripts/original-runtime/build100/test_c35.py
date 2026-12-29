import hashlib,json,subprocess,sys
from pathlib import Path
root=Path(sys.argv[1]).resolve(); here=Path(__file__).resolve().parent
p=root/'engine/crates/horizon-client/src/game/visuals'
ui=(p/'ui.rs').read_text()
assert ui.count('self.tr("Panic Mode","Panic Mode")')==2
assert 'PauseVisuals => self.begin_pause()' in ui
assert 'let through = s.flags[0] && g.work_permitted();' in (p/'beacons.rs').read_text()
assert '|| !g.world.loaded(' in (p/'beacons.rs').read_text()
assert 'let saved = !g.reduced_debug_info()' in (p/'beacons.rs').read_text()
assert 'self.visuals.motion.companion=Some(follower);' in (p/'mod.rs').read_text()
subprocess.run([sys.executable,str(here/'visuals-c35/apply.py'),str(root),'verify'],check=True)
print('HPE_BUILD100_C34_C35_FINAL_EXACT_SOURCE_AND_LOCAL_VISIBILITY_PASS')
