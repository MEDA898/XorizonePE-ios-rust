"""Verify exact three QA-only commits and each hash, preserving shipping ancestors."""
import hashlib,json,subprocess,sys
from pathlib import Path
BASE='49af54e1509336fb5d1b164261fa2b548943307c';FIRST='7703ac7aca392dc55462a26d2f6330dcd71569ee';SECOND='ac5467c16694773f86b51d9b52ba4dfcb95ee559'
Q='qa/hmod-reentry/';WF='.github/workflows/hpe-original-mod-reentry-linux.yml';M=Q+'files.json';R=Q+'retry.json';D=Q+'docs-closure.json'
M_SHA='f541f871a0c0beb99c3c08314469673b6c6608eebdef5615652c1328d4b175f3'
R_SHA='2d85f95eb51436b21e597bad83286f047cfdde8c5ae7840c68db056270378120'
SECOND_M={WF,Q+'RUN',Q+'qa.sh',Q+'verify.py'}
SECOND_A={Q+'sources.py',Q+'RETRY.md',R}
CURRENT_M=SECOND_M|{Q+'sources.py'}
CURRENT_A={D,Q+'DOCS-INPUTS.md'}
def hash_(b):return hashlib.sha256(b).hexdigest()
def fail(ok,why):
 if not ok:raise ValueError(why)
def verify(r,base,first,second,manifest_sha,retry_sha):
 def git(*args):return subprocess.check_output(['git','-C',str(r),*args])
 h=git('rev-parse','HEAD').decode().strip()
 def single(ref,expected):
  fail(git('rev-list','--parents','-n1',ref).decode().split()==[ref,expected],'single parent mismatch')
 def changes(a,b):
  rows=git('diff','--name-status','--no-renames','-z',a,b,'--').decode().split('\0');fail(rows[-1]=='' and len(rows)%2==1,'git diff format');return dict(zip(rows[1:-1:2],rows[0:-1:2]))
 def data(ref,n):
  row=git('ls-tree','-z',ref,'--',n).decode().split('\t');fail(len(row)==2 and row[0].split()[:2]==['100644','blob'] and row[1]==n+'\0','source mode/path');return git('show',ref+':'+n)
 def manifest(ref,p,expected=None):
  raw=data(ref,p);fail(expected is None or hash_(raw)==expected,'immutable QA manifest mismatch');db=json.loads(raw);fail(all(n==WF or n.startswith(Q) for n in db),'manifest path');return db
 def contents(ref,db):
  for n,sha in db.items():fail(hash_(data(ref,n))==sha,'QA byte mismatch '+n)
 single(h,second);single(second,first);single(first,base)
 init=manifest(first,M,manifest_sha);initial=set(init)|{M}
 fail(len(initial)==23 and WF in initial and Q+'RUN' in initial,'first QA file set')
 fail(changes(base,first)==dict.fromkeys(initial,'A'),'first QA changed outside additions');contents(first,init)
 fail(changes(first,second)==(dict.fromkeys(SECOND_M,'M')|dict.fromkeys(SECOND_A,'A')),'second QA changed beyond exact paths')
 retry=manifest(second,R,retry_sha);fail(set(retry)==(SECOND_M|SECOND_A)-{R},'second manifest key set');contents(second,retry)
 for n in initial-SECOND_M:fail(data(second,n)==data(first,n),'unchanged first QA path')
 fail(changes(second,h)==(dict.fromkeys(CURRENT_M,'M')|dict.fromkeys(CURRENT_A,'A')),'third QA changed outside precise seven diagnostic paths')
 current=manifest(h,D);fail(set(current)==(CURRENT_M|CURRENT_A)-{D},'third manifest path set');contents(h,current)
 for n in (initial|SECOND_A)-CURRENT_M:fail(data(h,n)==data(second,n),'unchanged first/second QA path')
 for n in initial|SECOND_A|CURRENT_A:
  fail((r/n).is_file() and not (r/n).is_symlink() and (r/n).read_bytes()==data(h,n),'checkout byte mismatch '+n)
 for n in git('ls-tree','-r','--name-only',base,'.github/workflows').decode().splitlines():
  fail(git('rev-parse',base+':'+n)==git('rev-parse',h+':'+n),'production workflow changed')
 print('EXACT_THREE_QA_SOURCE_ONLY_DIFFS',len(initial),len(SECOND_M|SECOND_A),len(CURRENT_M|CURRENT_A))
if __name__=='__main__':
 fail(sys.argv[2]==SECOND,'unexpected approved immediate parent')
 verify(Path(sys.argv[1]).resolve(),BASE,FIRST,SECOND,M_SHA,R_SHA)
