"""Bound compiler stages; leave the runner healthy and never signal any other task."""
import os,signal,subprocess,sys,time,shutil
from pathlib import Path
assert len(sys.argv)>1
def capacity():
 return min(int(next(x.split()[1] for x in Path('/proc/meminfo').read_text().splitlines() if x.startswith('MemAvailable:')))*1024,shutil.disk_usage(os.environ['RUNNER_TEMP']).free)
def stop(p):
 if p.poll() is not None:return
 try:os.killpg(p.pid,signal.SIGTERM)
 except ProcessLookupError:return
 try:p.wait(7)
 except subprocess.TimeoutExpired:
  try:os.killpg(p.pid,signal.SIGKILL)
  except ProcessLookupError:pass
  p.wait()
if capacity()<1536*1024**2:raise SystemExit('PRE_BUILD_RESOURCE_GUARD')
p=subprocess.Popen(sys.argv[1:],start_new_session=True)
start=time.monotonic()
def shutdown(sig,_):stop(p);raise SystemExit(128+sig)
signal.signal(signal.SIGTERM,shutdown);signal.signal(signal.SIGINT,shutdown)
try:
 while p.poll() is None:
  if capacity()<1408*1024**2:raise SystemExit('NATIVE_BUILD_RESOURCE_GUARD')
  if time.monotonic()-start>8400:raise SystemExit('NATIVE_BUILD_DEADLINE')
  time.sleep(0.35)
 sys.exit(p.returncode)
finally:stop(p)
