"""Portable production-layout migration regressions. Temporary synthetic containers only."""
from pathlib import Path
import tempfile,unittest,os,ctypes,subprocess,shutil,errno,fcntl,sys
from host_toolchain import c_library,native_environment
ROOT=Path(__file__).resolve().parent
td=tempfile.TemporaryDirectory();so=Path(td.name)/'libstorage.so'
c_library(Path(sys.argv.pop(1)).resolve(),so)
lib=ctypes.CDLL(str(so));prep=lib.hpe_storage_prepare_v1;prep.argtypes=[ctypes.c_char_p,ctypes.c_int,ctypes.c_char_p,ctypes.c_size_t];prep.restype=ctypes.c_int
def run(h,cd=False):
 msg=ctypes.create_string_buffer(320);return prep(os.fsencode(h),int(cd),msg,len(msg)),msg.value.decode()
def runtime(h):return h/'Library/Application Support/HorizonRuntime-v1'
def cache(h):return h/'Library/Caches/HorizonPE-v1'
def put(p,b=b'unchanged user data'):p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b);return p
def seed(h):
 d=h/'Documents'
 for f in ['saves/A/level.dat','logs/latest.log','crash-reports/last.txt','horizon-mods/jade.hmod','resourcepacks/personal.zip','assets/foo','java-resources-26.3/assets/game.png','horizon-graphics.txt','options.txt','voxel-frame.txt','pe-touch.txt','touch-controls.txt','downloads/server-pack','servers.dat','horizon-pe-skin.json','horizon-pe-user-skin.png','config/jei.ini','horizon-mods.txt','backups/A.zip','my own notes.txt']:
  put(d/f)
 put(h/'Library/Application Support/HorizonRegistryV2/original-code-consent-v1/receipt')
 return d
class Tests(unittest.TestCase):
 def test_qa_cannot_inherit_iphone_target(self):
  mock={"IPHONEOS_DEPLOYMENT_TARGET":"17.0","MACOSX_DEPLOYMENT_TARGET":"99","SDKROOT":"/iPhone","SDK_NAME":"iphoneos","CFLAGS":"-target arm64-apple-ios17.0","CCC_OVERRIDE_OPTIONS":"# ^-target","ARCHFLAGS":"-arch arm64","DEVELOPER_DIR":"/chosen/Xcode","HOME":"/home","PATH":"/bin"}
  native=native_environment(mock)
  self.assertEqual(native,{"DEVELOPER_DIR":"/chosen/Xcode","HOME":"/home","PATH":"/bin"})
  self.assertEqual(mock["IPHONEOS_DEPLOYMENT_TARGET"],"17.0")
 def setUp(self):self.tmp=tempfile.TemporaryDirectory();self.h=Path(self.tmp.name).resolve();lib.hpe_test_stop_after(-1)
 def tearDown(self):self.tmp.cleanup()
 def ok(self,h=None):self.assertEqual(run(h or self.h),(0,''))
 def test_fresh_no_download(self):
  self.ok();d=self.h/'Documents';r=runtime(self.h)
  self.assertEqual(set(x.name for x in d.iterdir()),{'saves','logs','crash-reports','resourcepacks','screenshots','Skins','backups'})
  self.assertFalse(any(x.is_symlink() for x in d.iterdir()));self.assertFalse((r/'java-resources-26.3').exists());self.ok()
 def test_all_18_and_source_hash_receipt_stability(self):
  d=seed(self.h);f=d/'java-resources-26.3/assets/game.png';st=f.stat();receipt=self.h/'Library/Application Support/HorizonRegistryV2/original-code-consent-v1/receipt';rid=receipt.stat().st_ino;self.ok()
  r=runtime(self.h);self.assertEqual(st.st_ino,(r/'java-resources-26.3/assets/game.png').stat().st_ino)
  self.assertEqual(rid,receipt.stat().st_ino)
  for n in ('saves/A/level.dat','logs/latest.log','crash-reports/last.txt','resourcepacks/personal.zip','backups/A.zip'):
   self.assertTrue(os.path.samefile(r/n,d/n))
  for n in ('horizon-mods/jade.hmod','horizon-mods.txt','options.txt','horizon-graphics.txt','config/jei.ini','servers.dat','assets/foo','voxel-frame.txt','pe-touch.txt','touch-controls.txt','horizon-pe-skin.json'):
   self.assertTrue((r/n).is_file());self.assertFalse((d/n).exists())
  self.assertTrue((r/'Skins/custom.png').samefile(d/'Skins/custom.png'));self.assertFalse((d/'horizon-pe-user-skin.png').exists());self.assertTrue((d/'my own notes.txt').is_file())
  self.assertTrue((r/'downloads/server-pack').samefile(cache(self.h)/'downloads/server-pack'));self.ok()
 def test_restart_after_every_injected_enospc(self):
  hits=0
  for i in range(75):
   h=self.h/str(i);d=seed(h);old=(d/'java-resources-26.3/assets/game.png').stat().st_ino
   lib.hpe_test_stop_after(i);e,_=run(h)
   if e==0:break
   self.assertEqual(e,errno.ENOSPC);hits+=1;lib.hpe_test_stop_after(-1);self.ok(h)
   self.assertTrue((runtime(h)/'java-resources-26.3/assets/game.png').stat().st_ino==old);self.assertTrue((d/'saves/A/level.dat').is_file())
  self.assertGreater(hits,25);print('Interrupted migration checkpoints:',hits)
 def test_collision_preflights_everything(self):
  d=seed(self.h);r=runtime(self.h);put(r/'options.txt',b'new value');e,s=run(self.h);self.assertEqual(e,errno.EEXIST);self.assertIn('options.txt',s);self.assertTrue((d/'java-resources-26.3/assets/game.png').is_file());self.assertEqual((r/'options.txt').read_bytes(),b'new value')
 def test_links_outside_or_dangling_do_not_escape(self):
  for i,name in enumerate(['java-resources-26.3','saves','logs','assets','horizon-mods','resourcepacks','horizon-pe-skin.json','.horizon-cache']):
   h=self.h/str(i);d=h/'Documents';d.mkdir(parents=True);foreign=put(h/'elsewhere/guard',b'private');(d/name).symlink_to(foreign)
   self.assertNotEqual(run(h)[0],0);self.assertEqual(foreign.read_bytes(),b'private');self.assertTrue((d/name).is_symlink())
 def test_nested_link_blocks_all_move(self):
  d=seed(self.h);p=d/'assets/link';p.symlink_to(self.h/'not-present');self.assertNotEqual(run(self.h)[0],0);self.assertTrue(p.is_symlink());self.assertTrue((d/'java-resources-26.3').is_dir())
 def test_private_alias_substitution_and_lock(self):
  self.ok();r=runtime(self.h);(r/'logs').unlink();(r/'logs').symlink_to('/tmp');self.assertNotEqual(run(self.h)[0],0);(r/'logs').unlink();self.ok()
  with (r/'.migration-v1.lock').open() as fo:
   fcntl.flock(fo,fcntl.LOCK_EX);self.assertIn(run(self.h)[0],(errno.EAGAIN,errno.EWOULDBLOCK))
 def test_container_uuid_changes(self):
  h=self.h/'old-uuid';seed(h);self.ok(h);n=self.h/'different-uuid';h.rename(n);self.ok(n)
  self.assertTrue((n/'Documents/saves/A/level.dat').samefile(runtime(n)/'saves/A/level.dat'))
 def test_apple_cache_purged(self):
  seed(self.h);self.ok();shutil.rmtree(cache(self.h));self.ok();self.assertTrue((runtime(self.h)/'downloads').is_dir());self.assertTrue((runtime(self.h)/'java-resources-26.3/assets/game.png').is_file())
 def test_preserve_manual_extra_and_only_uuid_stage(self):
  d=seed(self.h);n='.voxel-import-12345678-0000-4abc-8000-000000000001';put(d/n/'old');put(d/'.voxel-import-my-document/file');self.ok()
  self.assertTrue((runtime(self.h)/n/'old').is_file());self.assertTrue((d/'.voxel-import-my-document/file').is_file())
 def test_existing_skin_conflict(self):
  d=seed(self.h);put(d/'Skins/custom.png',b'other');self.assertEqual(run(self.h)[0],errno.EEXIST);self.assertTrue((d/'horizon-pe-user-skin.png').is_file());self.assertEqual((d/'Skins/custom.png').read_bytes(),b'other')
 def test_after_first_launch_manual_files_are_not_seized(self):
  d=seed(self.h);self.ok();put(d/'options.txt',b'my export');self.ok();self.assertEqual((d/'options.txt').read_bytes(),b'my export');self.assertNotEqual((runtime(self.h)/'options.txt').read_bytes(),b'my export')
 def test_boot_cwd_matches_real_runtime(self):
  seed(self.h);fd=os.open('.',os.O_RDONLY)
  try:
   self.assertEqual(run(self.h,True),(0,''));self.assertEqual(Path.cwd(),runtime(self.h));put(Path('logs/latest.log'),b'visible');self.assertEqual((self.h/'Documents/logs/latest.log').read_bytes(),b'visible');put(Path('options.txt'),b'internal');self.assertFalse((self.h/'Documents/options.txt').exists())
  finally:os.fchdir(fd);os.close(fd)
if __name__=='__main__':unittest.main(verbosity=2)
