#!/bin/bash
# Run from the prepared stage root. Dependencies are reused locally.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
export HERE="$here"
python3 - <<'PY'
from pathlib import Path
import os,subprocess,shutil,tempfile
home=Path(os.environ['HERE'])
src=Path('engine/crates/horizon-client/src/game/visuals/scripts')
with tempfile.TemporaryDirectory() as directory:
    root=Path(directory)
    shutil.copytree(src,root/'src')
    (root/'src/lib.rs').write_text('pub mod host;\npub mod session;\n')
    for key in ('tests','examples'):
        shutil.copytree(home/key,root/key)
    subprocess.run(['bash',home/'release38.sh',directory,'host','session','extended'],cwd=root,check=True)
PY
