#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
export HERE="$here"
python3 - <<'PY'
from pathlib import Path
import os,subprocess,shutil,tempfile
home=Path(os.environ["HERE"])
src=Path("engine/crates/horizon-client/src/game/visuals")
deps=Path(os.environ["CARGO_TARGET_DIR"]).resolve()/"release/deps"
with tempfile.TemporaryDirectory() as directory:
    d=Path(directory)
    for name in ("host.rs","session.rs","lua.wasm","api.lua"):
        shutil.copy2(src/'scripts'/name,d/name)
    shutil.copy2(src/'config.rs',d/'config.rs')
    shutil.copy2(src/"editor_bar.rs",d/"editor_bar.rs")
    shutil.copy2(home/'check40.rs',d/'check40.rs')
    # Insert tests inside the private module to exercise the failure injection path.
    (d/'under-test.rs').write_text((src/'scripts/catalog.rs').read_text().replace('//!','//'))
    opts=['rustc','-C','opt-level=2','-C','debug-assertions=no','-C','strip=debuginfo','--test','--edition','2024','check40.rs','-L','dependency='+str(deps)]
    for name in ('tempfile','glam','serde','serde_json','wasmi'):
        lib=max(deps.glob("lib"+name+"-*.rlib"),key=lambda p:p.stat().st_mtime)
        opts+=['--extern',('pe_registry_tempfile'if name=='tempfile'else name)+'='+str(lib)]
    subprocess.run(opts,cwd=d,check=True)
    subprocess.run([d/'check40','--skip','config::tests','--test-threads=1'],check=True)
PY
