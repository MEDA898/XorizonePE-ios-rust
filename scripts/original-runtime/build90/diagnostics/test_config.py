"""Offline config-helper tests; all tokens here are synthetic and never sent."""
import os, pathlib, plistlib, subprocess, sys, tempfile
helper=pathlib.Path(__file__).with_name('prepare_diagnostics_config.py')
with tempfile.TemporaryDirectory() as d:
 p=pathlib.Path(d)/'HPEInternalDiagnosticsTest.plist'; env={**os.environ,'HPE_INTERNAL_DIAGNOSTICS_TEST':'1','HPE_OWNER_ENCRYPTED_INTERNAL_TEST':'1','HPE_RELEASE_VERSION':'0.24.38','HPE_RELEASE_BUILD':'90'};env.pop('HPE_DIAGNOSTICS_TEST_TOKEN',None)
 def run(overrides):return subprocess.run([sys.executable,str(helper),str(p)],env={**env,**overrides},text=True,capture_output=True)
 assert run({}).returncode==0 and not p.exists()
 placeholder='X'*40
 assert run({'HPE_OWNER_ENCRYPTED_INTERNAL_TEST':'0','HPE_DIAGNOSTICS_TEST_TOKEN':placeholder}).returncode!=0 and not p.exists()
 assert run({'HPE_DIAGNOSTICS_TEST_TOKEN':placeholder+'\n'}).returncode==0 and not p.exists()
 assert run({'HPE_RELEASE_BUILD':'bad','HPE_DIAGNOSTICS_TEST_TOKEN':placeholder}).returncode!=0 and not p.exists()
 r=run({'HPE_DIAGNOSTICS_TEST_TOKEN':placeholder});assert r.returncode==0 and placeholder not in r.stdout+r.stderr
 assert plistlib.loads(p.read_bytes())=={'build':90,'token':placeholder};assert p.stat().st_mode&0o777==0o600
 assert run({'HPE_DIAGNOSTICS_TEST_TOKEN':placeholder}).returncode!=0 # no stale overwrite
 print('HPE_DIAGNOSTICS_TEST_CONFIG_OFFLINE_PASS (6 assertions, no network)')
