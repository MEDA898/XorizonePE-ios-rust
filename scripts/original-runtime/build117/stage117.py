"""Reversible B117 overlay, after the exact B116 compact stage."""
from pathlib import Path
import hashlib,json,subprocess,sys
here=Path(__file__).resolve().parent
root=Path.cwd().resolve()
v='engine/crates/horizon-client/src/game/visuals/'
paths={v+f for f in ('mod.rs','ui.rs','utility.rs','world_panel.rs','scripts.rs','premium.rs','premium-keys.json')}|{
 'engine/crates/horizon-client/src/ios_ffi.rs','engine/crates/horizon-client/src/game/visual_text.rs','ios/LauncherChatService.swift'}
m=json.loads((here/'manifest.json').read_text())
def need(ok,msg):
 if not ok: raise RuntimeError(msg)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
def verify(stage):
 need(set(m[stage])==paths,'B117 scope')
 for n,h in m[stage].items():
  p=root/n
  need(p.resolve()==p and not p.is_symlink() and (p.is_file() or not p.exists()) and sha(p)==h,'B117 '+stage+' mismatch '+n)
need(m['base_commit']=='b5fc9d5e5e8de0944792817c6a18a21b44c891c9' and m['base_tree']=='c2e2f6e47cd73a06cb59b14ca4c57351e2ba69a6','B116 compact identity')
patch=here/'premium.patch'
need(not patch.is_symlink() and sha(patch)==m['patch_sha256'],'B117 diff')
cmd=['git','apply','--no-index','--whitespace=error-all']
data=subprocess.check_output(cmd+['--numstat','-z',str(patch)],cwd=root)
seen=set()
for line in data.rstrip(b'\0').split(b'\0'):
 a,b,n=line.decode().split('\t')
 need(a.isdecimal() and b.isdecimal() and n not in seen,'B117 ordinary files')
 seen.add(n)
need(seen==paths,'B117 diff scope')
mode=sys.argv[1]
if mode=='verify':verify('after')
elif mode in ('apply','reverse'):
 back=mode=='reverse'
 verify('after' if back else 'before')
 for check in (['--check'],[]):
  subprocess.run(cmd+(['--reverse'] if back else [])+check+[str(patch)],cwd=root,check=True)
 verify('before' if back else 'after')
else:raise RuntimeError('stage117.py apply|verify|reverse')
print('B117',mode,'OK')
