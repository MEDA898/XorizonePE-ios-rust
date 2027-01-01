"""B115 SwiftUI-only removal of the volume pause row; preserve the preference and runtime."""
from pathlib import Path
import hashlib,json,subprocess,re,sys

HERE=Path(__file__).resolve().parent
M=json.loads((HERE/'volume-manifest.json').read_text())
TARGET='ios/HorizonVisuals.swift'
def need(x,msg):
    if not x: raise RuntimeError(msg)
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    need(len(sys.argv) in (2,3),'usage: stage_volume.py [root] apply|verify|reverse')
    root=Path(sys.argv[1]).resolve() if len(sys.argv)==3 else Path.cwd().resolve()
    mode=sys.argv[-1]
    need(mode in ('apply','verify','reverse'),'invalid volume UI stage mode')
    need(M['schema']==1 and M['base_commit']=='d50da63848eb16f4d4df6f93c74ce4b65acf803d' and M['file']==TARGET and M['patch']=='hide-volume-pause.patch','B115 exact base/scope')
    file=root/TARGET;patch=HERE/M['patch']
    need(file.resolve()==file and file.is_file() and not file.is_symlink(),'B115 volume source path')
    need(patch.resolve()==patch and patch.parent==HERE and patch.is_file() and sha(patch)==M['patch_sha256'],'B115 volume patch digest')
    need(not re.search(rb'(?m)^(rename from|rename to|copy from|copy to|GIT binary patch|old mode|new mode|new file mode|deleted file mode)\b',patch.read_bytes()),'B115 volume patch mode')
    args=['git','apply','--no-index','--whitespace=error-all']
    stat=subprocess.check_output(args+['--numstat','-z',str(patch)],cwd=root)
    need(stat==b'0\t9\tios/HorizonVisuals.swift\0','B115 volume one source file, nine deleted UI lines')
    if mode=='verify':
        need(sha(file)==M['after'],'B115 volume UI postimage')
    else:
        back=mode=='reverse'
        need(sha(file)==M['after' if back else 'before'],'B115 volume UI unexpected preimage')
        args+=['--reverse'] if back else []
        subprocess.run(args+['--check',str(patch)],cwd=root,check=True)
        subprocess.run(args+[str(patch)],cwd=root,check=True)
        need(sha(file)==M['before' if back else 'after'],'B115 volume UI generated hash')
    print('HPE_B115_HIDE_VOLUME_UI_'+mode.upper()+'_PASS')
if __name__=='__main__':main()
