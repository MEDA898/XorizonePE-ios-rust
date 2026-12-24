#!/usr/bin/env python3
import subprocess,pathlib,sys
dest=pathlib.Path(sys.argv[1]);rev=sys.argv[2]
names=subprocess.check_output(['git','-C',str(dest),'ls-tree','-r','-z','--name-only',rev]).decode('utf-8').split('\x00')
denied={'.ogg','.wav','.mp3','.flac','.aac','.m4a','.mid','.midi','.opus','.aiff','.mp4','.webm','.jar','.ipa','.zip','.hmod'}
def escape(p):return ''.join('\\'+c if c in '\\[]*?!# ' else c for c in p)
lines=['/*']
for p in names:
 if not p:continue
 if '\r' in p or '\n' in p:raise ValueError('unsafe git path')
 path=pathlib.PurePosixPath(p)
 if path.suffix.lower() in denied or any(a.lower() in ('music','sounds','resourcepacks') for a in path.parts[:-1]):lines.append('!/'+escape(p))
(dest/'.git/info/sparse-checkout').write_text('\n'.join(lines)+'\n')
