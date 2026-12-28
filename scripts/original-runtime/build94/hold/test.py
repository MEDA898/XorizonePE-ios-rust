#!/usr/bin/env python3
"""Portable host test. Use paths to the materialized patched launcher and engine/touch/controls directory."""
import os,pathlib,re,shutil,subprocess,sys,tempfile,uuid
from pathlib import Path
app=Path(sys.argv[1]).resolve(); controls=Path(sys.argv[2]).resolve(); here=Path(__file__).resolve().parent
s=app.read_text(); get=lambda p:re.search(p,s).groups()
key,off=get(r'@AppStorage\("([^"]+)"\) var hold = (false)\b')
assert key=='hpe.touch.holdBreakOptIn' and '@AppStorage("hold")' not in s
assert 'guidedPublicToggle("Ломание удержанием",$hold,id:"holdBreak")' in s
launch,=get(r'feedback\.start\(nick,delay:(hold \? Int32\(delay\):0),landscape:')
with tempfile.TemporaryDirectory() as tmp:
 t=Path(tmp);(t/'prefs.swift').write_text((here/'preferences.swift.in').read_text().replace('__KEY__',key).replace('__DEFAULT__',off).replace('__LAUNCH__',launch))
 swift=os.environ.get('SWIFTC','swiftc')
 def run(*args,env=None):subprocess.run(list(map(str,args)),cwd=t,env=env,check=True)
 run(swift,'-frontend','-parse',app);run(swift,t/'prefs.swift','-o',t/'prefs')
 for seed in ['seedFresh','seedOldOn','seedOldOff']:
  suite='org.horizon.local.fixture.'+uuid.uuid4().hex;env={**os.environ,'HOME':str(t),'XDG_CONFIG_HOME':str(t/'config')}
  for step in [seed,'off','off','enable','on','on','disable','off','off','clean']:run(t/'prefs',suite,step,env=env)
  print(seed+': default off, restart, manual on, two launches, manual off + restarts; other settings unchanged',flush=True)
 shutil.copytree(controls,t/'touch');(t/'touch/mod.rs').write_text('mod controls;pub mod icons;pub use controls::*;')
 shutil.copy(here/'gesture.rs',t/'gesture.rs');run(os.environ.get('RUSTC','rustc'),'--edition=2024','--test','gesture.rs','-o','gestures');run(t/'gestures','--test-threads=1')
