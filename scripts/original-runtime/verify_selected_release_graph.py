#!/usr/bin/env python3
"""Repeat the exact selected-source iOS dependency audit on the Apple runner.
The conservative metadata audit remains mandatory evidence. Only the already
reviewed TARGET_NATIVE_COMPILER overapproximation may be resolved by a clean,
full selected target normal/no-proc-macro projection. No unknown veto ignored.
"""
from pathlib import Path
import json,os,resource,subprocess,sys
from check_graph import audit,GraphError,HERE,PINS,sha
from diagnostic_graph import safe_lock,selected_projection,reason
def stop(code):
 raise SystemExit('STOP actual selected Apple graph: '+code)
def main():
 if len(sys.argv)!=3:stop('ARGS')
 metadata,engine=map(lambda x:Path(x).resolve(),sys.argv[1:])
 roots={'engine':engine,'sdk':engine.parent/'hpe-sdk','orbital':engine.parent/'orbital-engine'}
 lock=engine/'Cargo.lock';reference=HERE/'r6-reference.Cargo.lock'
 if sha(reference)!=PINS['r6_lock_sha256']:stop('REFERENCE_PIN')
 if (HERE/'engine.Cargo.lock').read_bytes()!=lock.read_bytes():stop('LOCK_DRIFT')
 if not 0<metadata.stat().st_size<=64<<20:stop('METADATA_BOUNDS')
 safe_lock(lock.read_bytes());obj=json.loads(metadata.read_text());delta=HERE/'registry-deltas.json';delta=delta if delta.exists() else None
 try:audit(obj,engine,roots['sdk'],roots['orbital'],lock,reference,delta);policy='PASS'
 except GraphError as e:
  policy,_=reason(e)
 print('HPE_IOS_METADATA_CONSERVATIVE_POLICY '+policy)
 if policy not in ('PASS','TARGET_NATIVE_COMPILER'):stop('METADATA_VETO')
 tree=metadata.with_suffix('.selected-tree.txt')
 # Same immutable approved lock, exact selected target/package/features. File
 # output stays private, limited to 64 MiB with a hard process time bound.
 def limits():resource.setrlimit(resource.RLIMIT_FSIZE,(64<<20,64<<20))
 cmd=['cargo','tree','--manifest-path',str(engine/'Cargo.toml'),'--locked','-p','horizon-client','--target','aarch64-apple-ios','--features','pe-orbital-preview,pe-original-code-runtime','-e','normal,no-proc-macro','--no-dedupe','--prefix','depth','--format','{p}|{f}']
 try:
  with tree.open('wb') as f:subprocess.run(cmd,stdout=f,stderr=subprocess.DEVNULL,timeout=120,check=True,preexec_fn=limits)
 except (subprocess.SubprocessError,OSError):stop('SELECTED_TREE_RESOLUTION')
 if not 0<tree.stat().st_size<=64<<20:stop('SELECTED_TREE_BOUNDS')
 try:projected,compiler,rows=selected_projection(obj,roots,tree.read_text())
 except (ValueError,TypeError,KeyError,AssertionError,UnicodeError,IndexError,OSError):stop('SELECTED_TREE_FORMAT')
 if compiler:
  for (name,version),chain in sorted(compiler.items()):
   print('HPE_IOS_SELECTED_NATIVE_COMPILER package='+name+' version='+version+' chain='+' > '.join(n+'@'+v for n,v in chain))
  stop('TARGET_NATIVE_COMPILER')
 try:result=audit(projected,engine,roots['sdk'],roots['orbital'],lock,reference,delta)
 except GraphError as e:stop(reason(e)[0])
 if (HERE/'engine.Cargo.lock').read_bytes()!=lock.read_bytes():stop('LOCK_DRIFT_AFTER_TREE')
 print('HPE_IOS_ACTIVE_SELECTED_GRAPH_VERIFIED '+json.dumps({'selected_tree_rows':rows,'metadata_policy':policy,**result},sort_keys=True))
if __name__=='__main__':main()
