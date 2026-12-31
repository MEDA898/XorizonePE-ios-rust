"""Exact post-B111 launcher/cache and signed metadata overlays. Reverse
before the unmodified B111 and all historical verification layers."""
from pathlib import Path
import hashlib,json,re,subprocess,sys,tempfile,shutil
here=Path(__file__).resolve().parent
root=Path.cwd().resolve()
manifest=json.loads((here/'manifest.json').read_bytes())
steps=manifest['steps']
catalog='engine/crates/horizon-client/src/pe_registry_install.rs'
expected={'engine/crates/horizon-client/src/game/pe_original_launch.rs','engine/crates/horizon-client/src/game/voxel.rs','engine/crates/horizon-core/src/prepared_files.rs',catalog}
def need(x,m):
 if not x:raise RuntimeError(m)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def safe(n,base=root):
 p=base/n
 need(p.is_file() and p.resolve()==p and p.is_relative_to(base) and not p.is_symlink(),'B112 file scope '+n)
 return p
def verify(rows,side,base=root):
 for n,h in rows.items():need(sha(safe(n,base))==h[side],'B112 '+side+' mismatch '+n)
def unchanged():
 for n,h in manifest['unchanged_test_inputs'].items():need(sha(safe(n))==h,'B112 unchanged source '+n)
def targets(step):
 p=here/step['patch'];need(p.parent==here and p.is_file() and sha(p)==step['sha256'],'B112 patch identity')
 pref=step['prefix']
 need(pref in ('','engine'),'B112 patch path prefix')
 opts=['--directory=engine'] if pref else []
 raw=p.read_bytes()
 need(not re.search(rb'(?m)^(rename from|rename to|copy from|copy to|GIT binary patch|old mode|new mode|new file mode|deleted file mode) ',raw),'B112 diff type')
 out=subprocess.check_output(['git','apply',*opts,'--numstat','-z',str(p)],cwd=root)
 names=set()
 for row in out.split(b'\0'):
  if not row:continue
  a,b,n=row.decode().split('\t',2)
  need(a.isdecimal() and b.isdecimal() and n in step['files'] and n not in names,'B112 exact patch members')
  names.add(n)
 need(names==set(step['files']),'B112 patch scope mismatch')
 return p,opts
def patch(step,back=False,base=root):
 p,opts=targets(step)
 verify(step['files'],'after' if back else 'before',base)
 args=['git','apply','--whitespace=error-all',*opts]+(['--reverse'] if back else [])
 for check in (['--check'],[]):subprocess.run(args+check+[str(p)],cwd=base,check=True)
 verify(step['files'],'before' if back else 'after',base)
def verify_all(side):
 unchanged()
 for step in steps:verify(step['files'],side)
def run(t,*args):subprocess.run([sys.executable,str(here/t),*map(str,args)],cwd=root,check=True)
need(manifest['schema']==1 and manifest['base_commit']=='90c3f755b70172aeeaca7a7aef1ae375ebfcd32e','B112 exact B111 source anchor')
need([s['patch'] for s in steps]==['launcher-reentry-cache-cancel.patch','catalog-metadata-routes-b112.patch'],'B112 ordered overlays')
need(len(expected)==sum(len(i['files']) for i in steps) and set().union(*(set(s['files']) for s in steps))==expected,'B112 reviewed change scope')
mode=sys.argv[1]
if mode=='apply':
 verify_all('before')
 for step in steps:patch(step)
 verify_all('after')
elif mode=='test':
 verify_all('after')
 run('test_reentry.py',root/'engine')
 # Reconstruct only the catalog's exact previous bytes in an isolated tree;
 # no revert or temporary mutation of the actual source under test.
 with tempfile.TemporaryDirectory() as d:
  base=Path(d).resolve()
  dst=base/catalog;dst.parent.mkdir(parents=True)
  shutil.copyfile(root/catalog,dst)
  patch(steps[1],True,base)
  run('check_catalog_b112.py',base/'engine',root/'engine')
 run('test_catalog_routes.py',root/'engine')
elif mode=='verify':verify_all('after')
elif mode=='reverse':
 verify_all('after')
 for step in reversed(steps):patch(step,True)
 verify_all('before')
else:raise RuntimeError('usage: stage112.py apply|test|verify|reverse')
print('HPE112_REVIEWED_OVERLAYS_'+mode.upper()+'_PASS')
