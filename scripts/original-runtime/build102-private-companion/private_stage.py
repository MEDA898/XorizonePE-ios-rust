#!/usr/bin/env python3
"""Private input, no logging of input key, plaintext source or build output.
Only fixed encrypted bytes are present in public checkout. Hosted runner temp
and app build intermediates are removed in the always() cleanup step.
"""
import hashlib,json,os,re,stat,subprocess,sys,tempfile,zipfile,shutil
from pathlib import Path
HERE=Path(__file__).resolve().parent
META=json.loads((HERE/'input.json').read_text())
ROOT=Path.cwd().resolve()
RUNNER=Path(os.environ['RUNNER_TEMP']).resolve(strict=True)
PRIVATE=RUNNER/'hpe102-private-input'
KEY_ENV='HPE_PRIVATE_COMPANION_INPUT_KEY'
MESH=ROOT/'engine/crates/horizon-client/src/game/visuals/companion/labubu.mesh'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def need(condition):
 if not condition:raise RuntimeError('private input integrity failure')
def run(cmd,env=None):
 r=subprocess.run(cmd,cwd=ROOT,env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL);need(r.returncode==0)
def check_members():
 need(PRIVATE.is_dir() and not PRIVATE.is_symlink() and PRIVATE.stat().st_mode&0o077==0)
 need(set(p.name for p in PRIVATE.iterdir() if p.is_file())>=set(META['members']))
 for name,row in META['members'].items():
  p=PRIVATE/name;need(p.is_file() and not p.is_symlink() and p.stat().st_size==row['bytes'] and sha(p)==row['sha'])
def prepare(age):
 # Pop before child processes. Only one key line, optional age-keygen comments.
 secret=os.environ.pop(KEY_ENV,'');lines=[s for s in secret.strip().splitlines() if s and not s.startswith('#')]
 need(len(lines)==1 and re.fullmatch('AGE-SECRET-KEY-1[023456789ACDEFGHJKLMNPQRSTUVWXYZ]{58}',lines[0]) is not None)
 need(not PRIVATE.exists() and not PRIVATE.is_symlink())
 os.umask(0o077);cipher=HERE/'private-input.zip.age';need(cipher.stat().st_size==META['cipher_bytes'] and sha(cipher)==META['cipher_sha'])
 with tempfile.TemporaryDirectory(prefix='hpe102-in-',dir=RUNNER) as temp:
  temp=Path(temp);key=temp/'identity';key.write_text(lines[0]+'\n');key.chmod(0o600);del secret,lines
  decrypted=temp/'payload.zip'; run([age,'--decrypt','-i',str(key),'-o',str(decrypted),str(cipher)],{k:v for k,v in os.environ.items() if k!=KEY_ENV}); key.unlink();need(decrypted.stat().st_size==META['plain_bytes'] and sha(decrypted)==META['plain_sha'])
  with zipfile.ZipFile(decrypted) as z:
   names=z.namelist();need(len(names)==len(set(names))==len(META['members']) and set(names)==set(META['members']) and z.testzip() is None)
   PRIVATE.mkdir(mode=0o700)
   for i in z.infolist():
    row=META['members'][i.filename];need(not i.is_dir() and not stat.S_ISLNK(i.external_attr>>16) and i.file_size==row['bytes'])
    content=z.read(i);need(hashlib.sha256(content).hexdigest()==row['sha']);(PRIVATE/i.filename).write_bytes(content)
 check_members();print('HPE_BUILD102_PRIVATE_INPUT_CIPHERTEXT_AND_PLAINTEXT_SHA_PASS')
def overlay(mode):
 check_members();need(KEY_ENV not in os.environ)
 run([sys.executable,str(PRIVATE/'apply.py'),str(ROOT),mode]);print('HPE_BUILD102_PRIVATE_COMPANION_EXACT_121_'+mode.upper()+'_PASS')
def run_sensitive(mode):
 check_members();need(KEY_ENV not in os.environ);os.umask(0o077)
 if mode=='check-ios':cmd=['cargo','check','--locked','--manifest-path','engine/Cargo.toml','--target','aarch64-apple-ios','-p','horizon-client','--features','pe-orbital-preview,pe-original-code-runtime','--lib','--bin','horizon-client']
 elif mode=='package':cmd=[sys.executable,'scripts/original-runtime/build102/packaging.py','package']
 else:raise RuntimeError('Invalid private compiler mode')
 # No compiler source fragments or private names/paths emitted on success or error.
 log=PRIVATE/(mode+'.log');env={**os.environ,'HPE_INTERNAL_LEGACY':'0'}
 with log.open('wb') as f:r=subprocess.run(cmd,cwd=ROOT,env=env,stdout=f,stderr=subprocess.STDOUT)
 need(r.returncode==0)
 if mode=='package':
  # Retain exact historical gate markers only, never arbitrary log lines.
  b=log.read_bytes();markers=[b'HPE_BUILD102_ACTIVE_GYRO_SENSOR_LINK_GATE',b'HPE_BUILD102_CONSENT_DIAGNOSTICS_PACKAGE_FLAG_PASS']
  for marker in markers:
   n=[l for l in b.splitlines() if l==marker or re.fullmatch(marker+b' [a-f0-9]{64}',l)]
   need(len(n)==1);print(n[0].decode('ascii'))
 print('HPE_BUILD102_PRIVATE_'+mode.upper().replace('-','_')+'_PASS')
def verify_ipa():
 overlay('verify');need(MESH.stat().st_size==META['mesh_bytes'] and sha(MESH)==META['mesh_sha']);mesh=MESH.read_bytes()
 with zipfile.ZipFile(ROOT/'dist/Horizon-PE.ipa') as z:
  need(len(z.namelist())==len(set(z.namelist())) and z.testzip() is None)
  b=z.read('Payload/HorizonPE.app/HorizonPE');need(mesh in b and b'Labubu' in b)
 print('HPE_BUILD102_PRIVATE_COMPANION_EXACT_EMBEDDED_MESH_PASS')
def cleanup():
 os.environ.pop(KEY_ENV,None)
 # This is only this workflow's new hosted runner, never user files.
 need(os.environ.get('GITHUB_ACTIONS')=='true' and Path(os.environ['GITHUB_WORKSPACE']).resolve()==ROOT)
 if PRIVATE.is_dir() and not PRIVATE.is_symlink():
  # If an earlier gate failed before reversing, remove exact private postimages.
  m=PRIVATE/'manifest.json'
  if m.is_file() and sha(m)==META['members']['manifest.json']['sha']:
   for name,row in json.loads(m.read_text())['files'].items():
    p=ROOT/name;need(p.resolve()==p and p.is_relative_to(ROOT))
    if p.is_file() and sha(p)==row[1]:p.unlink()
  shutil.rmtree(PRIVATE)
 for p in (MESH,MESH.with_suffix('.rs')):
  if p.is_file() and not p.is_symlink():p.unlink()
 # The app packaging directory and target intermediates may contain the embedded
 # private mesh. Retain only the authenticated owner-encrypted IPA path.
 dist=ROOT/'dist';name='Horizon-PE-0.24.38-build102.ipa.age'
 if dist.is_dir() and not dist.is_symlink():
  for p in dist.iterdir():
   if p.name==name:
    need(p.is_file() and not p.is_symlink())
    with p.open('rb') as f:need(f.read(22)==b'age-encryption.org/v1\n')
   elif p.is_symlink() or p.is_file():p.unlink()
   elif p.is_dir():shutil.rmtree(p)
 target=ROOT/'engine/target'
 if target.is_dir() and not target.is_symlink():shutil.rmtree(target)
 print('HPE_BUILD102_PRIVATE_INPUT_RUNNER_CLEANUP_PASS')
def main():
 op=sys.argv[1]
 if op=='prepare' and len(sys.argv)==3:prepare(sys.argv[2])
 elif op in ('check','apply','verify','reverse'):overlay(op)
 elif op in ('check-ios','package'):run_sensitive(op)
 elif op=='verify-ipa':verify_ipa()
 elif op=='cleanup':cleanup()
 else:raise RuntimeError('Invalid private source operation')
if __name__=='__main__':
 try: main()
 except BaseException:
  # Deliberately omit exception detail and source paths (also on missing secret).
  print('STOP private companion verification failed; no plaintext diagnostic is published',file=sys.stderr)
  raise SystemExit(1)
