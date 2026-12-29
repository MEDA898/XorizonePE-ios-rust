import subprocess,sys
from pathlib import Path
root=Path(sys.argv[1]).resolve(); here=Path(__file__).resolve().parent
p=root/'engine/crates/horizon-client/src/game/visuals'
assert (p/'ui.rs').read_text().count('self.tr("Panic Mode","Panic Mode")')==2
assert 'if !g.work_permitted()' in (p/'wardrobe.rs').read_text()
assert 'module.imports().next().is_some()' in (p/'scripts/host.rs').read_text()
assert 'set_fuel' in (p/'scripts/host.rs').read_text()
subprocess.run([sys.executable,str(here/'visuals-c40/apply.py'),str(root),'verify'],check=True)
print('HPE_BUILD101_C36_C40_EXACT_SOURCE_AND_LOCAL_PERMISSION_PASS')
