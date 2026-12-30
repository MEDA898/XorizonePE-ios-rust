"""Compile and run the actual off-device Rust tests for the shipped local-only journal."""
import pathlib,subprocess,sys,tempfile
root=pathlib.Path(sys.argv[1]).resolve()
source=root/'engine/crates/horizon-client-render/src/logging/hpe_stability.rs'
with tempfile.TemporaryDirectory() as d:
    exe=pathlib.Path(d)/'journal_tests'
    subprocess.run(['rustc','--edition=2024','--test',str(source),'-o',str(exe)],check=True)
    subprocess.run([str(exe),'--test-threads=1'],check=True)
