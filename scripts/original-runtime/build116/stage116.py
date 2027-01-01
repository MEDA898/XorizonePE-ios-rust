"""Checked reversible Swift-only consent-v2 overlay for exact staged B116 consent-v2 host."""
from pathlib import Path
import hashlib,json,re,subprocess,sys
here=Path(__file__).resolve().parent
root=Path.cwd().resolve()
m=json.loads((here/'manifest.json').read_text())
members={'ios/TelegramLinkButton.swift','ios/LauncherChatService.swift','ios/LauncherChatPanel.swift'}
def need(x,msg):
    if not x:raise RuntimeError(msg)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def safe(n):
    need(n in members,'B116 scope')
    p=root/n
    need(p.resolve()==p and not p.is_symlink() and p.is_file(),'B116 nonregular path '+n)
    return p
def verify(side):
    need(set(m[side])==members,'B116 manifest members')
    for n,h in m[side].items():need(sha(safe(n))==h,'B116 '+side+' mismatch '+n)
need(m['base_commit']=='e27ff43798b77a1d65ecf349eb70555c19a4e641','B116 exact base')
patch=here/'bridge.patch'
need(patch.is_file() and not patch.is_symlink() and sha(patch)==m['patch_sha256'],'B116 patch identity')
need(not re.search(rb'(?m)^(rename from|rename to|copy from|copy to|GIT binary patch|old mode|new mode|new file mode|deleted file mode) ',patch.read_bytes()),'B116 ordinary source diff')
cmd=['git','apply','--no-index','--whitespace=error-all']
data=subprocess.check_output(cmd+['--numstat','-z',str(patch)],cwd=root)
seen=set()
for raw in data.split(b'\0'):
    if not raw:continue
    a,b,n=raw.decode().split('\t',2)
    need(a.isdecimal() and b.isdecimal() and n not in seen,'B116 exact ordinary file patch')
    safe(n);seen.add(n)
need(seen==members,'B116 scope changed')
mode=sys.argv[1]
if mode=='verify':verify('after')
elif mode in ('apply','reverse'):
    back=mode=='reverse';verify('after' if back else 'before')
    args=cmd+(['--reverse'] if back else [])
    for check in (['--check'],[]):subprocess.run(args+check+[str(patch)],cwd=root,check=True)
    verify('before' if back else 'after')
else:raise RuntimeError('usage: stage116.py apply|verify|reverse')
print('HPE116_BRIDGE_'+mode.upper()+'_PASS')
