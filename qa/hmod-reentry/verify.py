"""Verify all four isolated QA commits; explicitly preserve original release ancestry."""
import hashlib,json,subprocess,sys
from pathlib import Path
BASE='49af54e1509336fb5d1b164261fa2b548943307c';FIRST='7703ac7aca392dc55462a26d2f6330dcd71569ee';SECOND='ac5467c16694773f86b51d9b52ba4dfcb95ee559';THIRD='9f66cb3e93d2a8d08ea01cf8a92d08deaaca5b68'
Q='qa/hmod-reentry/';WF='.github/workflows/hpe-original-mod-reentry-linux.yml';M=Q+'files.json';R=Q+'retry.json';D=Q+'docs-closure.json';F=Q+'fresh-catalog.json'
M_SHA='f541f871a0c0beb99c3c08314469673b6c6608eebdef5615652c1328d4b175f3'
R_SHA='2d85f95eb51436b21e597bad83286f047cfdde8c5ae7840c68db056270378120'
D_SHA='6573dedfa410b7e041a2f031b51a814bd91ae4f65a4f4dd5bc4316bc824736d5'
SECOND_M={WF,Q+'RUN',Q+'qa.sh',Q+'verify.py'}
SECOND_A={Q+'sources.py',Q+'RETRY.md',R}
THIRD_M=SECOND_M|{Q+'sources.py'}
THIRD_A={D,Q+'DOCS-INPUTS.md'}
CURRENT_M=SECOND_M|{Q+'fetch.py',Q+'report.py'}
CURRENT_A={F,Q+'FRESH-CATALOG.md',Q+'apply-fresh.py',Q+'fresh-transport.patch',Q+'fresh-transport-files.json'}
def hash_(b):return hashlib.sha256(b).hexdigest()
def fail(ok,why):
 if not ok:raise ValueError(why)
def verify(r,base,first,second,third,msha,rsha,dsha):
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
 single(h,third);single(third,second);single(second,first);single(first,base)
 init=manifest(first,M,msha);current=set(init)|{M}
 fail(len(current)==23 and WF in current and Q+'RUN' in current,'first QA file set')
 fail(changes(base,first)==dict.fromkeys(current,'A'),'first QA changed outside additions');contents(first,init)
 for prev,ref,modified,added,mp,mp_sha in [
 (first,second,SECOND_M,SECOND_A,R,rsha),(second,third,THIRD_M,THIRD_A,D,dsha),(third,h,CURRENT_M,CURRENT_A,F,None)]:
  fail(changes(prev,ref)==(dict.fromkeys(modified,'M')|dict.fromkeys(added,'A')),'QA changed outside precise permitted diagnostic paths')
  db=manifest(ref,mp,mp_sha);fail(set(db)==(modified|added)-{mp},'QA manifest key set');contents(ref,db)
  for n in current-modified:fail(data(ref,n)==data(prev,n),'unchanged prior QA path')
  current|=added
 for n in current:
  fail((r/n).is_file() and not (r/n).is_symlink() and (r/n).read_bytes()==data(h,n),'checkout byte mismatch '+n)
 for n in git('ls-tree','-r','--name-only',base,'.github/workflows').decode().splitlines():
  fail(git('rev-parse',base+':'+n)==git('rev-parse',h+':'+n),'production workflow changed')
 print('EXACT_FOUR_QA_SOURCE_ONLY_DIFFS',23,len(SECOND_M|SECOND_A),len(THIRD_M|THIRD_A),len(CURRENT_M|CURRENT_A))
if __name__=='__main__':
 fail(sys.argv[2]==THIRD,'unexpected approved immediate parent')
 verify(Path(sys.argv[1]).resolve(),BASE,FIRST,SECOND,THIRD,M_SHA,R_SHA,D_SHA)
