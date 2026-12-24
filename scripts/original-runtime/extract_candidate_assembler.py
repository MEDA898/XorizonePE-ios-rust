#!/usr/bin/env python3
"""Extract exact existing Orbital source-only spans. Never execute workflow or HMOD stages."""
from pathlib import Path
import sys,hashlib
if len(sys.argv)!=3:raise SystemExit('usage: extract_candidate_assembler.py WORKFLOW /fresh/output-dir')
w,out=map(Path,sys.argv[1:]);s=w.read_text();assert "HPE_RC60_JEI_GATE: 'PENDING'" in s and not out.exists();out.mkdir()
begin='          cd orbital-engine\n';end='          cat > "$RUNNER_TEMP/pe-orbital-packager.py"';assert s.count(begin)==1 and s.count(end)==1
source=begin+s.split(begin,1)[1].split(end,1)[0];assert source.count('          rustup target add aarch64-apple-ios\n')==1
source=source.replace('          rustup target add aarch64-apple-ios\n','');block=''.join(l[10:] for l in source.splitlines(True));assert block.startswith('cd orbital-engine\n') and block.endswith('cd ..\n') and not any(x in block for x in ('urllib','cargo run','curl','git push','gh release','upload-artifact'))
(out/'legacy-orbital-source.sh').write_text('#!/usr/bin/env bash\nset -euo pipefail\nexport ORBITAL_WASMTIME=36.0.25\n'+block)
lines=s.splitlines(True);i=next(i for i,l in enumerate(lines) if "<<'PE_TOUCH_HUD'" in l);j=next(i for i in range(i+1,len(lines)) if lines[i].strip()=='PE_TOUCH_HUD');inline=''.join(l[10:] for l in lines[i+1:j]);(out/'pe-touch-hud-full.py').write_text(inline)
(out/'last-engine-edit.py').write_text('''from pathlib import Path\nimport sys\nroot=Path(sys.argv[1]);p=root/"crates/horizon-client/src/game/orbital_preview.rs"\ndef edit(path,a,b):\n s=path.read_text();assert s.count(a)==1,(path,a);path.write_text(s.replace(a,b,1))\nedit(p,'use horizon_client::{mod_list, text::{self, Text}};','use horizon_client::text::{self, Text};')\nedit(p,'Self::game_dir().join(mod_list::DIR).join("orbital.hmod")','Self::game_dir().join(".orbital-pe").join("orbital.hmod")')\nedit(p,'            if path.is_file() {','            if path.is_file() && super::voxel::verified_orbital_packages(&Self::game_dir()) {')\n''')
print('Exact legacy source-only assembler extracted, no package/precompiler/IPA')
