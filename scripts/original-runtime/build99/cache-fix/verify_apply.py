"""Apply the exact source-only layer to a fully staged B96 clone."""
import argparse,pathlib,json,hashlib,subprocess
here=pathlib.Path(__file__).parent; p=here/'source.patch';m=json.loads((here/'manifest.json').read_text())
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
a=argparse.ArgumentParser();a.add_argument('stage',type=pathlib.Path);a.add_argument('--mode',choices=['check','apply','verify','reverse'],default='check');v=a.parse_args();root=v.stage.resolve()
assert sha(p)==m['patch_sha256']
def verify(which):
 for n,row in m['files'].items():
  q=root/n;assert q.resolve().is_relative_to(root) and not q.is_symlink() and sha(q)==row[which],n
verify('after' if v.mode in ('verify','reverse') else 'before')
if v.mode!='verify':
 cmd=['git','-C',str(root),'apply','--no-index','--whitespace=error-all']
 if v.mode=='reverse':cmd.append('--reverse')
 subprocess.run(cmd+['--check',str(p)],check=True)
 if v.mode!='check':
  subprocess.run(cmd+[str(p)],check=True);verify('before' if v.mode=='reverse' else 'after')
print('HPE_B96_SERVER_PACK_CACHE_AND_SAFE_WEB_LINK_'+v.mode.upper()+'_PASS')
