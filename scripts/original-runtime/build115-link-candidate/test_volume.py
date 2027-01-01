"""Check staged postimage, exact reversal, preservation of independent settings and neighboring controls."""
from pathlib import Path
import tempfile,subprocess,sys,hashlib,json
HERE=Path(__file__).resolve().parent
M=json.loads((HERE/'volume-manifest.json').read_text())
root=Path(sys.argv[1]).resolve() if len(sys.argv)==2 else Path.cwd().resolve()
def need(x,msg):
    if not x:raise RuntimeError(msg)
def sha(b):return hashlib.sha256(b).hexdigest()
staged=root/M['file'];new=staged.read_bytes()
need(sha(new)==M['after'],'test on exact staged source')
for hidden in ('Пауза по громкости','Volume pause','visuals-volume-pause','Toggle(isOn: $volumePause)','В игре быстро измените громкость'):
    need(hidden.encode() not in new,'visible row removed: '+hidden)
for retained in ('@AppStorage("hpe.visuals.volumePause.v1") private var volumePause = false','accessibilityIdentifier("visuals-master")','HorizonAccountPlanCard(model:chatModel)','identifier:"visuals-telegram-link"','guard access.canUse, LauncherUpdateGate.shared.permitsLaunch else { return }'):
    need(retained.encode() in new,'retained behavior and controls: '+retained)
with tempfile.TemporaryDirectory() as td:
    dest=Path(td)/M['file'];dest.parent.mkdir(parents=True);dest.write_bytes(new)
    for mode,digest in [('reverse',M['before']),('apply',M['after']),('verify',M['after'])]:
        subprocess.run([sys.executable,str(HERE/'stage_volume.py'),td,mode],check=True)
        need(sha(dest.read_bytes())==digest,'byte-exact '+mode)
    need(dest.read_bytes()==new,'exact restored source')
print('HPE_B115_HIDE_VOLUME_UI_SOURCE_TEST_PASS')
