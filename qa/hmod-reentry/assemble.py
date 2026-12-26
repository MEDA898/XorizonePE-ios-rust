"""Reproduce the exact code-only Build71 native source outside the release checkout, then apply test-only deltas."""
from pathlib import Path
import sys,subprocess,hashlib,os,json,re,shutil,tomllib
q=Path(__file__).resolve().parent
def sh(p):return hashlib.file_digest(Path(p).open('rb'),'sha256').hexdigest()
BASE='49af54e1509336fb5d1b164261fa2b548943307c';F='.github/workflows/horizon-pe-rc40.yml';FW='10340e85a3a1d2c9a49c732cff517bbfaa024e41d0a1345583529e4243ba4e04'
def check(b,m):
 if not b:raise RuntimeError(m)
def lines(path,a,b):
 v=path.read_text().splitlines(True)[a-1:b];check(len(v)==b-a+1 and all(not x.strip() or x.startswith(' '*10) for x in v),'indent/production span changed');return ''.join(x[10:] for x in v)
def source_scripts(wf):
 check(sh(wf)==FW,'release workflow bytes differ')
 # Only the public host source overlays; the iOS operator's per-release HEAD^ gate remains untouched.
 host=lines(wf,67,154);check(host.count('git apply --check')==22 and host.startswith('patch="patches/hpe-build51-'),'unexpected host overlay chain')
 native=lines(wf,364,1642);r='rustup target add aarch64-apple-ios\n';check(native.count(r)==1,'native source span');native=native.replace(r,'')
 native+='python3 scripts/integrate.py engine\n'+lines(wf,1746,1750)+lines(wf,1757,1760)+lines(wf,1762,1918)
 native+='''python3 - <<'PY_SOURCE_ONLY'
from pathlib import Path
p=Path("engine/crates/horizon-client/src/game/orbital_preview.rs")
s=p.read_text()
for a,b in [('use horizon_client::{mod_list, text::{self, Text}};','use horizon_client::text::{self, Text};'),('Self::game_dir().join(mod_list::DIR).join("orbital.hmod")','Self::game_dir().join(".orbital-pe").join("orbital.hmod")'),('            if path.is_file() {','            if path.is_file() && super::voxel::verified_orbital_packages(&Self::game_dir()) {')]:
 assert s.count(a)==1; s=s.replace(a,b)
p.write_text(s)
PY_SOURCE_ONLY
'''
 for buf in (host,native):
  for bad in ['gh release','actions/upload','git push','cargo build','cargo run','plutil ','xcodebuild','security import','curl ']:check(bad not in buf,'unexpected command in exact source spans: '+bad)
 return host,native
def emit(cwd,text,env):
 p=subprocess.run(['bash','-eu','-o','pipefail','-s'],cwd=cwd,input=text,text=True,env=env);check(p.returncode==0,'source transformation failed')
def run(a,cwd=None,e=None):subprocess.run(list(map(str,a)),cwd=cwd,env=e,check=True)
def filehashes(tree,dict_):
 for f,h in dict_.items():
  p=tree/f;check((p.is_file() and not p.is_symlink() and sh(p)==h) if h is not None else not p.exists(),'native source digest mismatch '+f)
def layers(where):
 m=json.loads((q/'layers.json').read_text())
 for typ,n,h in m['layers']:
  dst=where/('hpe-sdk' if typ=='sdk' else 'engine');p=q/'layers'/n;check(sh(p)==h,'overlay SHA mismatch')
  if n=='08.native-proof.patch':filehashes(dst,m['proof_preimage'])
  # Strict forward, GNU patch with zero fuzz. Missing or divergent baselines fail, independent of git config.
  run(['patch','--batch','--forward','--fuzz=0','--no-backup-if-mismatch','-p1','-i',p],dst)
  if n=='08.native-proof.patch':filehashes(dst,m['proof_after'])
 manifest=where/'engine/crates/horizon-client/Cargo.toml';s=manifest.read_text();check(s.count('[features]\n')==1 and 'pe-original-proof =' not in s,'native feature drift')
 manifest.write_text(s.replace('[features]\n','[features]\npe-original-proof = ["pe-original-code-runtime","sdk_api/hpe-scoped-original","sdk_wasm/hpe-scoped-original"]\n',1))
 check('pe-original-code-runtime' in tomllib.loads(manifest.read_text())['features'],'runtime missing')
def main():
 if sys.argv[1]=='inspect':
  a,b=source_scripts(Path(sys.argv[2]));print('verified original host + native-only source spans',len(a),len(b));return
 base=Path(sys.argv[2]).resolve();s=base/'scripts/original-runtime';e=os.environ|{'GITHUB_WORKSPACE':str(base),'ORBITAL_WASMTIME':'36.0.25','PYTHONDONTWRITEBYTECODE':'1'}
 check(subprocess.check_output(['git','-C',str(base),'rev-parse','HEAD'],text=True).strip()==BASE,'immutable release base mismatch')
 host,native=source_scripts(base/F)
 if sys.argv[1]=='host':emit(base,host,e);return
 if sys.argv[1]=='native':
  emit(base,native,e);run([sys.executable,s/'stage_engine.py',base/'engine','--mode','release'],base,e)
  man=json.loads((s/'production-source.json').read_text());check(len(man['files'])==56,'Build71 source manifest mismatch');filehashes(base/'engine',man['files'])
  layers(base);print('BUILD71_56_FILES_AND_ALL_NATIVE_SIMULATION_LAYERS_VERIFIED');return
 raise ValueError('unknown stage')
if __name__=='__main__':main()
