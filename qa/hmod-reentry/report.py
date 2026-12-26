"""Require ordered observations from one actual running Game. No raw resources or guest data leave the machine."""
import json,re,sys
from pathlib import Path
J='jade_horizon';E='jei_horizon';W='gearbox_waila'
ARCH={J:(3394322,'d6b2738f4410564941aff263f8f552b2fa22805f3bb45051a0bb5a5da84520ad'),E:(3866586,'30e9d7532e99ca50617d391f623fb956cc17bcabd3e4d0fdce14eedcd81e309f'),W:(3210168,'53b5b8fe0e52a6f57b424a4178cd8560ecc28eed7decd149b75403c3730774ad')}
SCENES=[('vanilla',[],None),('jade',[J],J),('jei',[E],E),('mixed',[W,J,E],W),('remove',[],None),('re-enter',[J],J)]
def check(ok,label):
 if not ok:raise ValueError(label)
def verify(raw):
 lines=[x.rstrip() for x in raw if x.startswith(('B9_','B11_','B14_','HPE_PROOF_SIGNED_INSTALL_','HPE_PROOF_GAME_REFUSED'))]
 def take(pattern):
  check(bool(lines),'expected '+pattern);m=re.fullmatch(pattern,lines.pop(0));check(bool(m),'unexpected event, wanted '+pattern);return m
 cat=take(r'B14_VERIFIED_CATALOG epoch=([1-9][0-9]*) seq=([0-9]+) index_sha256=([0-9a-f]{64}) issued_unix=([0-9]+) capture_unix=([0-9]+) exact=jade_horizon@0\.1\.4,jei_horizon@0\.4\.9,gearbox_waila@0\.1\.1')
 epoch,seq,issued,capture=int(cat[1]),int(cat[2]),int(cat[4]),int(cat[5])
 check(1<=epoch<=64 and -60<=capture-issued<=86520,'native signed catalog age or epoch invalid')
 catalog={'epoch':epoch,'seq':seq,'index_sha256':cat[3],'issued_unix':issued,'capture_unix':capture,'verified_originals':[{'id':k,'size':n,'sha256':h} for k,(n,h) in ARCH.items()],'native_signature_and_selection_verified':True}
 scenes=[];pid=None
 for i,(name,owners,install) in enumerate(SCENES,1):
  if i==5:
   for item in (W,E,J):take('B11_REAL_CATALOG_REMOVED '+item)
  if install:
   n,h=ARCH[install];take(f'HPE_PROOF_SIGNED_INSTALL_OK bytes={n} sha256={h}')
  p=int(take(rf'B9_LAUNCH {i} {name} pid=([1-9][0-9]*)')[1]);check(pid is None or pid==p,'changed process');pid=p
  # The first genuine Post can also occur before the active title click in mods with early activation.
  early=lines[:1] and lines[0].startswith('B9_GENUINE_FIRST_POST')
  if early:
   check(bool(owners),'vanilla delivered guest Post');take(rf'B9_GENUINE_FIRST_POST step={i} private=(true|false)')
  take('B9_REAL_TITLE_PLAY_EXISTING')
  if i==1:take('B11_CREATE_FRESH_WORLD')
  if owners and not early:take(rf'B9_GENUINE_FIRST_POST step={i} private=(true|false)')
  m=take(rf'B9_REAL_WORLD {name} participants=(\[.*\]) posts=([0-9]+) private=([0-9]+) real_player_present=true')
  posts,private=int(m[2]),int(m[3]);check(json.loads(m[1])==owners,'real registered set differs')
  check((posts>=3 and (private==1 if E in owners else private in (0,1))) if owners else (posts,private)==(0,0),'invalid actual Post count')
  take(rf'B9_ACTUAL_APP_DROPPED step={i}');scenes.append(dict(scene=name,registered=owners,posts=posts,private_commits=private,actual_player=True,actual_drop=True))
 take(rf'B9_COMPLETE actual_Play=6 same_pid={pid}');check(not lines,'unexpected trailing lifecycle event')
 return {'platform':'Linux: actual Rust Game, test presenter','base':'49af54e1509336fb5d1b164261fa2b548943307c','result':'pass','one_game_pid':pid,'scenes':scenes,'official_installs':[J,E,W,J],'removed':[W,E,J],'iphone_verified':False,'verified_catalog':catalog}
if __name__=='__main__':
 with Path(sys.argv[1]).open(errors='replace') as f: r=verify(f)
 Path(sys.argv[2]).write_text(json.dumps(r,sort_keys=True,indent=2)+'\n')
