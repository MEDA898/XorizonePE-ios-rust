"""Reviewed transfer overlays on the exact successful B112. Only regular source
files. Pre/post images plus reverse gates; no changes to historical B112 tests.
"""
from pathlib import Path
import hashlib,json,re,subprocess,sys
here=Path(__file__).resolve().parent
root=Path.cwd().resolve()
m=json.loads((here/'notes-manifest.json').read_bytes())
def need(x,msg):
 if not x:raise RuntimeError(msg)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def safe(n,base=root):
 need(isinstance(n,str) and n.startswith(('ios/','engine/')) and '..' not in n.split('/') and n.endswith(('.rs','.swift')),'B114 path scope '+n)
 p=base/n
 need(p.is_relative_to(base) and p.resolve()==p and not p.is_symlink(),'B114 canonical scope '+n)
 return p
def verify(rows,side):
 for n,v in rows.items():
  expected=v[side];p=safe(n)
  if expected is None:need(not p.exists(),'B114 source unexpectedly exists '+n)
  else:need(p.is_file() and sha(p)==expected,'B114 '+side+' mismatch '+n)
def identity(name,h):
 p=here/name;need(p.parent==here and p.is_file() and not p.is_symlink() and sha(p)==h,'B114 reviewed input identity '+name)
 return p
def targets(step):
 p=identity(step['patch'],step['sha256'])
 raw=p.read_bytes()
 need(not re.search(rb'(?m)^(rename from|rename to|copy from|copy to|GIT binary patch|old mode|new mode|deleted file mode) ',raw),'B114 ordinary source diff')
 need(all(mode==b'100644' for mode in re.findall(rb'(?m)^new file mode (\S+)$',raw)),'B114 new file mode')
 out=subprocess.check_output(['git','apply','--numstat','-z',str(p)],cwd=root)
 names=set()
 for row in out.split(b'\0'):
  if not row:continue
  a,b,n=row.decode().split('\t',2)
  need(a.isdecimal() and b.isdecimal() and n in step['files'] and n not in names,'B114 exact patch members')
  safe(n);names.add(n)
 need(names==set(step['files']),'B114 patch scope mismatch')
 return p
def patch(step,back=False):
 p=targets(step)
 verify(step['files'],'after' if back else 'before')
 args=['git','apply','--whitespace=error-all']+(['--reverse'] if back else [])
 for check in (['--check'],[]):subprocess.run(args+check+[str(p)],cwd=root,check=True)
 verify(step['files'],'before' if back else 'after')
need(m['schema']==1 and m['base_commit']=='a331ad78226a3b7104a17140623b2ae5fab52269','B114 exact successful B112')
steps=m['steps'];need(len(steps)==2 and [(s['patch'],set(s['files'])) for s in steps]==[('whats-new-0250.patch',{'ios/PanelDesign.swift'}),('release-access-copy.patch',{'ios/VisualsTestAccess.swift'})],'B114 exact release notes and visible copy scope')
# The exact manifest itself is pinned in the workflow before detaching B102.
# Compose pre/post receipts in reviewed order; repeated paths must chain exactly.
rows={}
for step in steps:
 for n,v in step['files'].items():
  safe(n);need(v['after'] is not None,'B114 no removal')
  if n in rows:
   need(v['before']==rows[n]['after'],'B114 overlay chain mismatch '+n)
   rows[n]['after']=v['after']
  else:rows[n]=v.copy()
need(rows==m['combined'],'B114 exact combined receipt')
for n,h in m.get('unchanged',{}).items():
 p=safe(n);need(p.is_file() and sha(p)==h,'B114 unchanged protected input '+n)
mode=sys.argv[1]
if mode=='apply':
 verify(rows,'before')
 for step in steps:patch(step)
 verify(rows,'after')
elif mode=='verify':
 for step in steps:targets(step)
 verify(rows,'after')
elif mode=='test':
 verify(rows,'after')
 for t in m['tests']:
  p=identity(t['name'],t['sha256'])
  need(p.suffix=='.py','B114 test runner')
  subprocess.run([sys.executable,str(p),str(root),*t.get('args',[])],cwd=root,check=True)
 verify(rows,'after')
elif mode=='reverse':
 verify(rows,'after')
 for step in reversed(steps):patch(step,True)
 verify(rows,'before')
else:raise RuntimeError('usage: stage114.py apply|verify|test|reverse')
print('HPE114_TRANSFER_OVERLAYS_'+mode.upper()+'_PASS')
