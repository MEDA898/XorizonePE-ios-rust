"""Run exact status/link host semantics against a verified staged source."""
from pathlib import Path
import subprocess,sys,os
root=Path(sys.argv[1]).resolve();here=Path(__file__).resolve().parent
subprocess.run([sys.executable,str(here/'stage_link.py'),str(root),'verify'],check=True)
subprocess.run([sys.executable,str(here/'tests/run_visible.py'),'--payload-dir',str(here)],check=True)
subprocess.run([sys.executable,str(here/'stage_link.py'),str(root),'verify'],check=True)
