#!/usr/bin/env python3
"""Actual iOS host C startup function on a synthetic app container."""
import ctypes, os, pathlib, tempfile, unittest, sys
from host_toolchain import c_library
SOURCE=pathlib.Path(sys.argv.pop(1)).resolve()
td=tempfile.TemporaryDirectory()
so=pathlib.Path(td.name)/"storage.so"
c_library(SOURCE,so)
lib=ctypes.CDLL(str(so));prep=lib.hpe_storage_prepare_v1;prep.argtypes=[ctypes.c_char_p,ctypes.c_int,ctypes.c_char_p,ctypes.c_size_t];prep.restype=ctypes.c_int
def run(home):
 m=ctypes.create_string_buffer(320);return prep(os.fsencode(home),0,m,len(m)),m.value
class Tests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.h=pathlib.Path(self.tmp.name).resolve()
  self.docs=self.h/"Documents";self.folder=self.docs/"server-resourcepacks"
  self.runtime=self.h/"Library/Application Support/HorizonRuntime-v1"
 def tearDown(self): self.tmp.cleanup()
 def ok(self):self.assertEqual(run(self.h),(0,b""))
 def test_fresh_folder_physical_no_runtime_alias(self):
  self.ok();self.assertTrue(self.folder.is_dir());self.assertFalse(self.folder.is_symlink())
  self.assertFalse((self.runtime/"server-resourcepacks").exists())
  self.assertEqual(list(self.folder.iterdir()),[])
 def test_update_marker_exists_keep_existing_exports_and_saves(self):
  self.ok(); (self.docs/"saves/world").mkdir(); (self.docs/"saves/world/level.dat").write_bytes(b"world")
  item=self.folder/"pack-user.zip";item.write_bytes(b"saved pack")
  self.ok();self.assertEqual(item.read_bytes(),b"saved pack")
  self.assertEqual((self.docs/"saves/world/level.dat").read_bytes(),b"world")
 def test_deleted_folder_recreated(self):
  self.ok();self.folder.rmdir();self.ok();self.assertTrue(self.folder.is_dir())
 def test_user_file_collision_not_overwritten_or_block_launch(self):
  self.docs.mkdir();self.folder.write_bytes(b"user");self.ok()
  self.assertEqual(self.folder.read_bytes(),b"user")
 def test_user_symlink_collision_not_followed(self):
  self.docs.mkdir();outside=self.h/"outside";outside.mkdir();self.folder.symlink_to(outside,target_is_directory=True)
  self.ok();self.assertTrue(self.folder.is_symlink());self.assertEqual(list(outside.iterdir()),[])
 def test_legacy_migration_preserves_world_and_hides_downloads(self):
  (self.docs/"saves/World").mkdir(parents=True);world=self.docs/"saves/World/level.dat";world.write_bytes(b"world")
  (self.docs/"downloads/pack").mkdir(parents=True);cache=self.docs/"downloads/pack/hash";cache.write_bytes(b"cache")
  ino=cache.stat().st_ino;self.ok()
  self.assertEqual(world.read_bytes(),b"world");self.assertFalse((self.docs/"downloads").exists())
  self.assertEqual((self.runtime/"downloads/pack/hash").stat().st_ino,ino)
  self.assertEqual(list(self.folder.iterdir()),[])
if __name__=="__main__":unittest.main(verbosity=2)
