"""Strict exact stage/reverse B115's shared launcher model recovery constructor repair."""
from pathlib import Path
import hashlib,json,subprocess,sys
HERE=Path(__file__).resolve().parent
def sha(data): return hashlib.sha256(data).hexdigest()
def fail(msg): raise SystemExit(msg)
def verify(root,files,phase):
    for n,h in files.items():
        p=root/n
        if p.is_symlink() or p.parent.is_symlink() or not p.is_file() or not p.resolve().is_relative_to(root) or sha(p.read_bytes())!=h[phase]:
            fail(f"{phase} SHA mismatch: {n}")
def main():
    if len(sys.argv)!=3:fail("usage: stage_recovery.py <staged-root> apply|verify|reverse")
    root=Path(sys.argv[1]).resolve();mode=sys.argv[2]
    doc=json.loads((HERE/'recovery-manifest.json').read_text())
    if doc['schema']!=1 or doc['base_commit']!='a42d1db023c37cef3c0f1a9e1b590f38a29e1b5b' or set(doc['files'])!={'ios/App.swift','ios/HorizonVisuals.swift','ios/PlayerSkins.swift'} or doc['patch']!='recovery-shared-chat.patch': fail('unexpected scope')
    path=HERE/doc['patch']; data=path.read_bytes()
    if sha(data)!=doc['patch_sha256']:fail('patch SHA mismatch')
    paths=[line.split(b' b/')[1].decode() for line in data.splitlines() if line.startswith(b'diff --git a/')]
    if len(paths)!=3 or set(paths)!=set(doc['files']):fail('unexpected patch file scope')
    if mode=='verify':verify(root,doc['files'],'after')
    elif mode in ('apply','reverse'):
        reverse=mode=='reverse'
        verify(root,doc['files'],'after' if reverse else 'before')
        args=['git','-C',str(root),'apply','--whitespace=error-all']+(['-R'] if reverse else [])
        subprocess.run(args+['--check',str(path)],check=True)
        subprocess.run(args+[str(path)],check=True)
        verify(root,doc['files'],'before' if reverse else 'after')
    else:fail('invalid stage mode')
    print('HPE_B115_SHARED_RECOVERY_CHAT_'+mode.upper()+'_PASS')
if __name__=='__main__':main()
