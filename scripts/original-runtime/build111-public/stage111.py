"""B111 overlays for the exact assembled B110 source tree, before/after the real linked package."""
import argparse,hashlib,json,os,plistlib,re,subprocess,sys
from pathlib import Path
here=Path(__file__).resolve().parent
root=Path.cwd().resolve()
manifest=json.loads((here/'manifest.json').read_text())
steps=manifest['steps']
def need(ok,msg):
    if not ok: raise RuntimeError(msg)
def digest(b):return hashlib.sha256(b).hexdigest()
def sha(p):return digest(p.read_bytes())
def scoped(n):
    p=root/n
    need(n in manifest['files'] and p.resolve()==p and p.is_relative_to(root) and not p.is_symlink(),'B111 file scope '+n)
    return p
def image(n):
    p=scoped(n)
    if not p.exists():return None
    b=p.read_bytes()
    if n=='ios/Info.plist':
        # The existing B110 configure_chat.py injects exactly two validated
        # public values into the source template. Keep them byte-for-byte
        # in place through apply/reverse and never include them in logs.
        for key,env in [('HorizonChatURL','HORIZON_CHAT_URL'),('HorizonChatPublishableKey','HORIZON_CHAT_PUBLISHABLE_KEY')]:
            val=os.environ[env]
            regex=r'https://[a-z0-9]{20}\.supabase\.co/?' if env=='HORIZON_CHAT_URL' else r'sb_publishable_[A-Za-z0-9_-]{10,130}'
            need(re.fullmatch(regex,val),'B111 build configuration input')
            if env=='HORIZON_CHAT_URL':val=val.rstrip('/')
            need(plistlib.loads(b).get(key)==val,'B111 configured plist mismatch')
            exact=f'\t<key>{key}</key>\n\t<string>{val}</string>\n'.encode()
            need(b.count(exact)==1,'B111 configured plist shape')
            b=b.replace(exact,b'',1)
    return digest(b)
def verified_bigstack(n,want):
    # No compiled B110 source bundle is embedded in the public distribution.
    # Prove the new complete bytes rather than accepting a runtime-recorded hash.
    # Only the single pinned hunk may differ, anywhere else in the file a
    # one-byte change invalidates the immutable full-file B110 hash.
    step=next(i for i in steps if i['patch']=='stability-journal.patch')
    src=here/step['patch']
    need(n=='engine/crates/horizon-client/src/game.rs' and sha(src)==step['digest'],'B111 proof input')
    marker=('--- a/'+n+'\n+++ b/'+n+'\n').encode()
    patchdata=src.read_bytes()
    need(patchdata.count(marker)==1,'B111 unique proof target')
    seg=patchdata.split(marker,1)[1].split(b'diff --git ',1)[0].splitlines(keepends=True)
    need(seg[0].startswith(b'@@ ') and all(x[:1] in (b'-',b'+',b' ') for x in seg[1:]),'B111 strict single-hunk proof')
    old=b''.join(x[1:] for x in seg[1:] if x[:1] in (b' ',b'-'))
    new=b''.join(x[1:] for x in seg[1:] if x[:1] in (b' ',b'+'))
    data=scoped(n).read_bytes()
    need(digest(old)==step['bigstack']['old'] and digest(new)==step['bigstack']['new'] and data.count(new)==1,'B111 BigStack postimage shape')
    base=data.replace(new,old,1)
    need(base.count(old)==1 and digest(base)==want,'B111 exact BigStack full file')
    print('HPE111_VERIFIED_FINAL_GAME_RS_SHA256',digest(data))
def verify(rows,side):
    for n,r in rows.items():
        expected=r[side]
        if isinstance(expected,str) and expected.startswith('inverse:'):
            need(side=='after' and expected[8:]==rows[n]['before'],'B111 postimage proof')
            verified_bigstack(n,expected[8:])
        else:
            need(image(n)==expected,f'B111 {side} mismatch: {n}')
def targets(step):
    src=here/step['patch']
    need(src.is_file() and src.parent==here and sha(src)==step['digest'],'B111 patch identity')
    prefix=step['prefix']
    need(prefix in ('','engine'),'B111 unreviewed patch prefix')
    # Numstat uses Git's own patch parser and agrees with what git apply sees.
    opts=(['--directory=engine'] if prefix else [])
    stat=subprocess.check_output(['git','apply',*opts,'--numstat','-z',str(src)],cwd=root)
    names=[]
    for row in stat.split(b'\0'):
        if not row:continue
        a,b,n=row.decode().split('\t',2)
        need(a.isdecimal() and b.isdecimal() and n not in names and n in step['files'],'B111 non-source or unexpected patch member')
        names.append(n)
    need(set(names)==set(step['files']),'B111 missing patch paths')
    need(not re.search(rb'(?m)^(rename from|rename to|copy from|copy to|GIT binary patch|old mode|new mode|new file mode 120000|deleted file mode 120000) ',src.read_bytes()),'B111 unsupported patch mode')
    return src,opts
def patch(step,back=False):
    p,opts=targets(step)
    verify(step['files'],'after' if back else 'before')
    args=['git','apply','--whitespace=nowarn',*opts]+(['--reverse'] if back else [])
    for extra in (['--check'],[]):
        subprocess.run(args+extra+[str(p)],cwd=root,check=True)
    verify(step['files'],'before' if back else 'after')
def run(*a):subprocess.run(list(map(str,a)),cwd=root,check=True)
def main():
    need(manifest['base_commit']=='5fc734657d3a20d31b574ae064ed1a88f566a1df' and manifest['schema']==1,'B111 source anchor')
    mode=sys.argv[1]
    if mode=='apply':
        verify(manifest['files'],'before')
        for s in steps: patch(s)
        verify(manifest['files'],'after')
    elif mode=='pretest':
        verify(manifest['files'],'before')
        run(sys.executable,here/'test_import.py',root,here/'local-mod-import.patch')
    elif mode=='test':
        verify(manifest['files'],'after')
        run(sys.executable,here/'test_reentry.py',root/'engine/crates/horizon-client/src/game/voxel.rs')
        run(sys.executable,here/'check_catalog.py',root,root/'engine')
        for t in manifest.get('extra_tests',[]):run(sys.executable,here/t,root)
    elif mode=='verify':
        verify(manifest['files'],'after')
    elif mode=='reverse':
        verify(manifest['files'],'after')
        for s in reversed(steps):patch(s,True)
        verify(manifest['files'],'before')
    else: raise SystemExit('usage: stage111.py apply|pretest|test|verify|reverse')
    print('HPE111_COMBINED_OVERLAY_'+mode.upper()+'_PASS')
if __name__=='__main__':main()
