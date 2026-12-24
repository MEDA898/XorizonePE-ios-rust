"""Portable crash regression: production journal and real Anvil RegionFile, synthetic player state."""
from pathlib import Path
import tempfile, subprocess, sys, os
host,engine=map(Path,sys.argv[1:3])
read=lambda base,rel:(base/rel).read_text()
src=engine/'crates/horizon-client/src'; journal=(src/'save/checkpoint.rs').resolve()
region=read(engine,'crates/horizon-world/src/region.rs')
# Exercise production sector IO including external sidecar behavior. The test
# uses Raw records and a primitive stand-in for ChunkPos, not the full game.
region=region[region.index('pub struct RegionFile {'):region.index('    /// Export all chunks')]+ '}'
header='''
#![allow(dead_code)]
use std::{fs, path::{Path,PathBuf}};
#[path="'''+str(journal)+'''"] mod checkpoint;
mod region {
 use std::{fs::{self, File,OpenOptions},io::{self,Read,Write,Seek,SeekFrom},path::{Path,PathBuf}};
 const SECTOR:usize=4096; const HEADER:usize=SECTOR*2; const MAX_COMPRESSED:usize=64*1024*1024;
 fn invalid(s:impl Into<String>)->io::Error {io::Error::new(io::ErrorKind::InvalidData,s.into())}
 #[derive(Clone,Copy,Debug,Eq,PartialEq)] pub struct ChunkPos{pub x:i32,pub z:i32}
 impl ChunkPos{pub const fn new(x:i32,z:i32)->Self{Self{x,z}} pub fn region(self)->Self{Self::new(self.x>>5,self.z>>5)} pub fn region_local(self)->(u8,u8){((self.x&31)as u8,(self.z&31)as u8)}}
 #[derive(Clone,Copy)] pub enum Compression {Raw=3}
 impl TryFrom<u8> for Compression{type Error=io::Error;fn try_from(v:u8)->io::Result<Self>{if v==3{Ok(Self::Raw)}else{Err(invalid("unexpected compression"))}}}
 pub struct ChunkRecord{pub compressed:Vec<u8>,pub timestamp:u32,pub compression:Compression}
'''+region+'''
}
use region::*;
fn root()->PathBuf { PathBuf::from(std::env::var("HPE_FIXTURE").unwrap()) }
fn player(r:&Path,items:u32,pos:&str,dead:bool){ let p=r.join("players/data/owner.dat");assert!(checkpoint::before_write(&p).is_ok());fs::create_dir_all(p.parent().unwrap()).unwrap();fs::write(p,format!("{items} {pos} {dead}")).unwrap();}
fn entity(r:&Path,items:u8,external:bool){let p=r.join("entities/r.0.0.mca");checkpoint::before_write(&p).unwrap();fs::create_dir_all(p.parent().unwrap()).unwrap();let mcc=r.join("entities/c.0.0.mcc");if external||mcc.exists(){checkpoint::before_write(&mcc).unwrap();}
 let mut f=RegionFile::open_writable(p,true).unwrap();let b=vec![items;if external{256*4096}else{1}];let rec=ChunkRecord{compressed:b,timestamp:100,compression:Compression::Raw};
 f.write(ChunkPos::new(0,0),&rec).unwrap();f.sync().unwrap();}
fn state(r:&Path,items:u8,drops:u8,pos:&str,dead:bool){let p=r.join("players/data/owner.dat");assert_eq!(fs::read_to_string(p).unwrap(),format!("{items} {pos} {dead}"));
 let mut f=RegionFile::open(r.join("entities/r.0.0.mca")).unwrap();let rec=f.read(ChunkPos::new(0,0)).unwrap().unwrap();assert_eq!(rec.compressed[0],drops);assert_eq!(u16::from(items)+u16::from(drops),7);}
fn remove_temp(root:&Path){ if root.exists(){fs::remove_dir_all(root).unwrap();}}
fn initial(r:&Path){fs::create_dir_all(r).unwrap();player(r,7,"old",false);entity(r,0,false);state(r,7,0,"old",false);}
fn child(mode:&str){let r=root();let _s=checkpoint::begin(&r).unwrap();match mode{
 "entities"=>{entity(&r,7,true);}
 "owner"=>{player(&r,0,"death",true);}
 "commit"=>{entity(&r,7,true);player(&r,0,"death",true);checkpoint::commit(&r).unwrap();}
 "after-death"=>{entity(&r,7,true);player(&r,0,"death",true);checkpoint::commit(&r).unwrap();entity(&r,0,false);}
 "respawn"=>{entity(&r,7,true);player(&r,0,"death",true);checkpoint::commit(&r).unwrap();player(&r,0,"spawn",false);checkpoint::commit(&r).unwrap();}
 "new-region"=>{let p=r.join("entities/r.3.0.mca");checkpoint::before_write(&p).unwrap();fs::write(p,b"new uncommitted").unwrap();}
 _=>panic!(),
}std::process::exit(42);}
#[test] fn terminated_checkpoint_fixture(){
 if let Ok(mode)=std::env::var("HPE_CHILD"){child(&mode);}
 for mode in ["entities","owner","commit","after-death","respawn","new-region"]{
  let r=root().join(mode);initial(&r);
  let status=std::process::Command::new(std::env::current_exe().unwrap()).args(["--exact","terminated_checkpoint_fixture","--nocapture"]).env("HPE_FIXTURE",&r).env("HPE_CHILD",mode).status().unwrap();
  assert_eq!(status.code(),Some(42));checkpoint::recover(&r).unwrap();checkpoint::recover(&r).unwrap();
  match mode {"commit"|"after-death"=>state(&r,0,7,"death",true),"respawn"=>state(&r,0,7,"spawn",false),_=>state(&r,7,0,"old",false)}
  if mode=="entities" {assert!(!r.join("entities/c.0.0.mcc").exists());assert!(r.join(".horizon-checkpoint-v1/recovered-0/interrupted/entities/c.0.0.mcc").exists());}
  if mode=="new-region"{assert!(!r.join("entities/r.3.0.mca").exists());assert!(r.join(".horizon-checkpoint-v1/recovered-0/interrupted/entities/r.3.0.mca").exists());}
 }
}
#[test] fn repeated_updates_keep_last_complete_checkpoint(){
 let r=root().join("repeat");initial(&r);{let _s=checkpoint::begin(&r).unwrap();entity(&r,7,false);player(&r,0,"death",true);checkpoint::commit(&r).unwrap();}
 {let _s=checkpoint::begin(&r).unwrap();player(&r,0,"spawn",false);checkpoint::commit(&r).unwrap();player(&r,3,"moved",false);entity(&r,4,false);player(&r,7,"moved",false);entity(&r,0,false);}
 checkpoint::recover(&r).unwrap();state(&r,0,7,"spawn",false);
 {let _s=checkpoint::begin(&r).unwrap();player(&r,7,"spawn",false);entity(&r,0,false);checkpoint::commit(&r).unwrap();}
 state(&r,7,0,"spawn",false);assert!(!checkpoint::enabled(&r));
}
#[test] fn failure_is_not_a_successful_checkpoint(){
 let r=root().join("error");initial(&r);{let _s=checkpoint::begin(&r).unwrap();player(&r,0,"death",true);checkpoint::write_failed(&r.join("entities/r.0.0.mca"),"disk I/O error");assert!(checkpoint::commit(&r).is_err());}
 checkpoint::recover(&r).unwrap();state(&r,7,0,"old",false);
}
#[test] #[cfg(unix)] fn journal_does_not_follow_symbolic_links(){
 let r=root().join("unsafe");initial(&r);let external=root().join("outside");fs::write(&external,b"untouched").unwrap();
 {let _s=checkpoint::begin(&r).unwrap();let link=r.join("link");std::os::unix::fs::symlink(&external,&link).unwrap();assert!(checkpoint::before_write(&link).is_err());assert!(checkpoint::commit(&r).is_err());}
 assert_eq!(fs::read(&external).unwrap(),b"untouched");
}
'''
with tempfile.TemporaryDirectory() as d:
 d=Path(d);(d/'test.rs').write_text(header)
 rust=os.getenv('RUSTC','rustc');swift=os.getenv('SWIFTC','swiftc')
 subprocess.run([rust,'--edition=2024','--test',str(d/'test.rs'),'-o',str(d/'test')],check=True)
 env=os.environ.copy();env['HPE_FIXTURE']=str(d/'world-fixtures')
 subprocess.run([str(d/'test'),'--test-threads=1'],env=env,check=True)
 subprocess.run([swift,'-frontend','-parse',str(host/'ios/Host.swift')],check=True)
 save=(src/'save.rs').read_text();game=(src/'game.rs').read_text();local=(src/'game/integrated.rs').read_text();launch=(src/'game/world_loading.rs').read_text();life=(src/'game/lan_actions.rs').read_text();player=(src/'lan/playerdata.rs').read_text();joins=(src/'game/lan.rs').read_text();ios=(host/'ios/Host.swift').read_text()
 checks=[
 ('region backup before writable handle',save.index('checkpoint::before_write(&path)?;')<save.index('cached_region(cache, (rx, rz), &path, create)?')),
 ('external region sidecar protected','checkpoint::before_write(&external)?' in save),
 ('player NBT protected','checkpoint::before_write(path)?' in save and 'checkpoint::before_write(&old)?' in save),
 ('errors retained','checkpoint::write_failed(path' in save),
 ('read recovery before level','checkpoint::recover(&save_root)?' in launch and launch.index('checkpoint::recover(&save_root)?')<launch.index('let existing = Level::read')),
 ('lock owns journal','self.1.take();' in save and 'session_lock.enable_checkpoint' in launch),
 ('force complete region and player writer','let wait = wait || protected;' in game and game.index('self.finish_player_autosaves(true)?;')<game.index('checkpoint::commit(&self.world_root)')),
 ('death completed marker', 'HorizonDeathProcessed' in player and 'guest.dead = level.health <= 0.0' in player),
 ('restored death screen only', 'g.dead) {' in joins and 'id, message: horizon_protocol::text::literal("")' in joins),
 ('owner checkpoint after dying and respawn',life.count('self.request_death_checkpoint();')==2),
 ('pause path waits', 'if entering_pause' in local and 'saved?;\n                    flags.checkpoint_done.store' in local),
 ('pause/respawn safe barrier','requested != flags.checkpoint_done.load(Ordering::Acquire) && self.server_trips.is_empty()' in local),
 ('iOS grace window','UIApplication.didEnterBackgroundNotification' in ios and 'beginBackgroundTask(withName:' in ios and 'endBackgroundTask(task)' in ios),
 ('generation barrier', 'while !self.streaming.poll_save(&mut self.world)' in game),
 ('non-iOS unchanged','cfg!(target_os = "ios")' in local and 'cfg!(target_os = "ios")' in launch),
 ]
 for name,ok in checks: assert ok,name
 print(f"{len(checks)} source-wiring checks and Swift lifecycle parse passed.")
