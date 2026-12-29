import os,subprocess,sys
from pathlib import Path
assert os.environ.get('HPE_RELEASE_BUILD')=='102' and os.environ.get('HPE_RELEASE_VERSION')=='0.24.38'
here=Path(__file__).resolve().parent
subprocess.run([sys.executable,str(here.parent/'build99/stage.py'),'identity',str(Path.cwd())],env={**os.environ,'HPE_RELEASE_BUILD':'99'},check=True)
print('HPE_BUILD102_RELEASE_IDENTITY_PASS')
