"""Both exact test-only commits and per-file hashes; no release ancestry shortcuts."""
import hashlib,json,subprocess,sys
from pathlib import Path
BASE='49af54e1509336fb5d1b164261fa2b548943307c';FIRST='7703ac7aca392dc55462a26d2f6330dcd71569ee'
Q='qa/hmod-reentry/';WF='.github/workflows/hpe-original-mod-reentry-linux.yml';M=Q+'files.json';R=Q+'retry.json'
M_SHA='f541f871a0c0beb99c3c08314469673b6c6608eebdef5615652c1328d4b175f3'
CHANGED={WF,Q+'RUN',Q+'qa.sh',Q+'verify.py'}
ADDED={Q+'sources.py',Q+'RETRY.md',R}
def hash_(b):return hashlib.sha256(b).hexdigest()
def fail(ok,why):
 if not ok:raise ValueError(why)
def verify(r,base,first,manifest_sha):
 def git(*args):return subprocess.check_output(['git','-C',str(r),*args])
 h=git('rev-parse','HEAD').decode().strip()
 def single(ref,expected):
  fail(git('rev-list','--parents','-n1',ref).decode().split()==[ref,expected],'single parent mismatch')
 def changes(a,b):
  rows=git('diff','--name-status','--no-renames','-z',a,b,'--').decode().split('\0');fail(rows[-1]=='' and len(rows)%2==1,'git diff format');return dict(zip(rows[1:-1:2],rows[0:-1:2]))
 def data(ref,n):
  row=git('ls-tree','-z',ref,'--',n).decode().split('\t');fail(len(row)==2 and row[0].split()[:2]==['100644','blob'] and row[1]==n+'\0','source mode/path');return git('show',ref+':'+n)
 single(h,first);single(first,base)
 prior=data(first,M);fail(hash_(prior)==manifest_sha,'prior exact manifest differs');db=json.loads(prior);want=set(db)|{M}
 fail(len(want)==23 and WF in want and Q+'RUN' in want and all(x==WF or x.startswith(Q) for x in want),'prior allowed file set')
 fail(changes(base,first)==dict.fromkeys(want,'A'),'prior QA changed outside permitted additions')
 for n,sha in db.items():fail(hash_(data(first,n))==sha,'prior QA byte mismatch')
 fail(changes(first,h)==(dict.fromkeys(CHANGED,'M')|dict.fromkeys(ADDED,'A')),'retry changed outside precise seven diagnostic paths')
 retry=json.loads(data(h,R));fail(set(retry)==(CHANGED|ADDED)-{R},'retry manifest key set')
 for n,sha in retry.items():fail(hash_(data(h,n))==sha and (r/n).is_file() and not (r/n).is_symlink() and (r/n).read_bytes()==data(h,n),'retry bytes')
 for n in want-CHANGED:fail(data(h,n)==data(first,n) and (r/n).read_bytes()==data(h,n),'unchanged first QA path')
 for n in git('ls-tree','-r','--name-only',base,'.github/workflows').decode().splitlines():
  fail(git('rev-parse',base+':'+n)==git('rev-parse',h+':'+n),'production workflow changed')
 print('EXACT_TWO_QA_SOURCE_ONLY_DIFFS',len(want),len(CHANGED|ADDED))
if __name__=='__main__':
 fail(sys.argv[2]==FIRST,'unexpected approved immediate parent')
 verify(Path(sys.argv[1]).resolve(),BASE,FIRST,M_SHA)
