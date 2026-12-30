#!/usr/bin/env python3
"""Private B104 source stage. No source, secret or arbitrary compile logs emitted."""
from pathlib import Path
import os,sys,json,hashlib,subprocess,tempfile,shutil,re,stat,zipfile
HERE=Path(__file__).resolve().parent
META=json.loads((HERE/'input.json').read_text());ROOT=Path.cwd().resolve();RUNNER=Path(os.environ['RUNNER_TEMP']).resolve(strict=True);PRIVATE=RUNNER/'hpe104-private-overlay';KEY='HPE_PRIVATE_COMPANION_INPUT_KEY'
def need(ok):
 if not ok:raise RuntimeError('private stage integrity failure')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def member_check():
 need(PRIVATE.is_dir() and not PRIVATE.is_symlink() and PRIVATE.stat().st_mode&0o077==0)
 need(set(p.name for p in PRIVATE.iterdir() if p.is_file())==set(META['members']))
 for n,m in META['members'].items():
  p=PRIVATE/n;need(p.is_file() and not p.is_symlink() and p.stat().st_size==m['bytes'] and sha(p)==m['sha'])
def run(cmd,env=None):
 need(subprocess.run(cmd,cwd=ROOT,env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==0)
def prepare(age):
 secret=os.environ.pop(KEY,'');lines=[s for s in secret.strip().splitlines() if s and not s.startswith('#')]
 need(len(lines)==1 and re.fullmatch('AGE-SECRET-KEY-1[023456789ACDEFGHJKLMNPQRSTUVWXYZ]{58}',lines[0]) is not None)
 need(not PRIVATE.exists() and not PRIVATE.is_symlink());os.umask(0o077);cipher=HERE/'overlay.zip.age';need(cipher.stat().st_size==META['cipher_bytes'] and sha(cipher)==META['cipher_sha'])
 with tempfile.TemporaryDirectory(prefix='hpe104-in-',dir=RUNNER) as temp:
  temp=Path(temp);key=temp/'identity';key.write_text(lines[0]+'\n');key.chmod(0o600);del secret,lines
  decrypted=temp/'payload.zip';run([age,'--decrypt','-i',str(key),'-o',str(decrypted),str(cipher)],{k:v for k,v in os.environ.items() if k!=KEY});key.unlink();need(decrypted.stat().st_size==META['plain_bytes'] and sha(decrypted)==META['plain_sha'])
  with zipfile.ZipFile(decrypted) as z:
   names=z.namelist();need(len(names)==len(set(names))==len(META['members']) and set(names)==set(META['members']) and z.testzip() is None)
   PRIVATE.mkdir(mode=0o700)
   for i in z.infolist():
    row=META['members'][i.filename];need(not i.is_dir() and not stat.S_ISLNK(i.external_attr>>16) and i.file_size==row['bytes']);v=z.read(i);need(hashlib.sha256(v).hexdigest()==row['sha']);(PRIVATE/i.filename).write_bytes(v)
 member_check();print('HPE_BUILD104_PRIVATE_OVERLAY_CIPHERTEXT_AND_PLAINTEXT_SHA_PASS')
def overlay(mode):
 member_check();need(KEY not in os.environ);run([sys.executable,str(PRIVATE/'apply.py'),str(ROOT),mode]);print('HPE_BUILD104_PRIVATE_EXACT_122_'+mode.upper()+'_PASS')
def verify_ipa():
 overlay('verify');m=json.loads((PRIVATE/'manifest.json').read_text());mesh=ROOT/'engine/crates/horizon-client/src/game/visuals/companion/labubu.mesh';need(sha(mesh)==m['full_before'][str(mesh.relative_to(ROOT))]);
 with zipfile.ZipFile(ROOT/'dist/Horizon-PE.ipa') as z:
  need(len(z.namelist())==len(set(z.namelist())) and z.testzip() is None);b=z.read('Payload/HorizonPE.app/HorizonPE');need(mesh.read_bytes() in b and b'Labubu' in b)
 print('HPE_BUILD104_PRIVATE_COMPANION_ACTUAL_MESH_LINK_PASS')
def cleanup():
 os.environ.pop(KEY,None);need(os.environ.get('GITHUB_ACTIONS')=='true' and Path(os.environ['GITHUB_WORKSPACE']).resolve()==ROOT)
 if PRIVATE.is_dir() and not PRIVATE.is_symlink():
  p=PRIVATE/'manifest.json'
  if p.is_file() and sha(p)==META['members']['manifest.json']['sha']:
   m=json.loads(p.read_bytes())
   for n,row in m['changed'].items():
    q=ROOT/n;need(q.resolve()==q and q.is_relative_to(ROOT));
    # Only hosted ephemeral build source; remove any exact private postimage.
    if q.is_file() and sha(q)==row['after']:q.unlink()
  shutil.rmtree(PRIVATE)
 print('HPE_BUILD104_PRIVATE_OVERLAY_RUNNER_CLEANUP_PASS')
def main():
 op=sys.argv[1]
 if op=='prepare' and len(sys.argv)==3:prepare(sys.argv[2])
 elif op in ('check','apply','verify','reverse'):overlay(op)
 elif op=='verify-ipa':verify_ipa()
 elif op=='cleanup':cleanup()
 else:raise RuntimeError('invalid operation')
if __name__=='__main__':
 try: main()
 except BaseException:
  print('STOP private Build104 source gate failed; no plaintext diagnostic is published',file=sys.stderr);raise SystemExit(1)
