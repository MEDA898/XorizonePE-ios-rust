"""One diagnostic-only delta AFTER all eight immutable prior source layers."""
from pathlib import Path
import sys,json,hashlib,subprocess
q=Path(__file__).resolve().parent;tree=Path(sys.argv[1]).resolve();p=q/'fresh-transport.patch';m=json.loads((q/'fresh-transport-files.json').read_text())
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
want={'crates/horizon-client/src/pe_registry_install.rs','crates/horizon-client/src/main.rs'};assert set(m['before'])==set(m['after'])==want
prior=json.loads((q/'layers.json').read_text())['proof_after'];assert all(prior[n]==h for n,h in m['before'].items())
assert sha(p)==m['patch_sha256'] and all(sha(tree/n)==h for n,h in m['before'].items())
subprocess.run(['patch','--batch','--forward','--fuzz=0','--no-backup-if-mismatch','-p1','-i',p],cwd=tree,check=True)
assert all(sha(tree/n)==h for n,h in m['after'].items())
print('FRESH_TRANSPORT_TEST_ONLY_LAYER_VERIFIED')
