"""Usage: python3 bench.py PATH_TO_PINNED_ENGINE PATH_TO_PATCHED_ENGINE; RUSTC may be set."""
import argparse, os, re, subprocess, tempfile
from pathlib import Path
from itertools import chain
ap=argparse.ArgumentParser()
ap.add_argument("baseline",type=Path); ap.add_argument("candidate",type=Path)
ap.add_argument("--correctness-only",action="store_true")
a=ap.parse_args(); base=a.baseline.resolve(); new=a.candidate.resolve()
r=Path("crates/horizon-client-render/src"); core=Path("crates/horizon-core/src")
def src(root,file): return (root/file).read_text()
def fn(s, name):
    start=re.search(r"^[ \t]*(?:(?:pub(?:\([^)]*\))?) )?fn "+name+r"(?:\(|<)",s,re.M).start()
    cur=s.index("{",start)+1; depth=1
    while depth:
        depth+=int(s[cur]=='{')-int(s[cur]=='}'); cur+=1
    return s[start:cur].lstrip()
def module(name, code): return "mod "+name+" {\n"+code+"\n}\n"
bi=src(base,r/'biome.rs'); oldmesh=src(base,r/'mesher.rs'); newmesh=src(new,r/'mesher.rs')
def build_mesh(s): return "const ALL_VISIBLE:u64=(1<<36)-1;\n"+fn(s,"fill_row")+"\n"+"pub "+fn(s,"visibility_rows")
frame=src(new,r/'frame_biome.rs').replace('//!','//')
program='#![allow(dead_code)]\n'
for k in ['storage','paletted','fast_hash']:
    program+=module(k,src(base,core/(k+'.rs')).replace('//!','//'))
s=src(base,r/'chunk.rs')
program+=module('chunk',"""
use crate::paletted::PalettedContainer; use std::sync::Arc;
pub struct Section { pub biomes: PalettedContainer }
pub struct Chunk { pub sections: Vec<Arc<Section>>, pub min_y:i32 }
impl Chunk {pub fn min_y(&self)->i32{self.min_y}
"""+fn(s,'biome')+"}")
program+=module('biome',re.search(r'^const GAUSSIAN_KERNEL:.*;$',bi,re.M).group(0)+'\n'+fn(bi,'gaussian_weights')+'\n'+fn(bi,'blend_rgb'))
program+=module('frame_biome',frame)+module('oldmesh',build_mesh(oldmesh))+module('newmesh',build_mesh(newmesh))
program+=Path(__file__).with_name('bench.rs').read_text()
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'probe.rs'; p.write_text(program)
    exe=Path(d)/'probe'; rustc=os.environ.get('RUSTC','rustc')
    subprocess.run([rustc,'-Vv'])
    subprocess.run([rustc,'--edition=2024','-C','opt-level=3','-C','codegen-units=1',str(p),'-o',str(exe)],check=True)
    subprocess.run([str(exe)]+(['--correctness-only'] if a.correctness_only else []),check=True)
