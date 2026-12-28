#!/usr/bin/env python3
"""Exact post-V5 single-file layer; does not run CI or build an IPA."""
import argparse,hashlib,json,subprocess
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('mode',choices=['apply','verify','reverse']);p.add_argument('root',type=Path);args=p.parse_args()
here=Path(__file__).resolve().parent;root=args.root.resolve(strict=True)
doc=json.loads((here/'manifest.json').read_text());name='ios/App.swift';target=root/name
if not target.is_file() or target.resolve()!=target:raise SystemExit('Not a regular staged ios/App.swift')
digest=lambda path:hashlib.sha256(path.read_bytes()).hexdigest()
pair=doc['file'];pre,post=pair['before'],pair['after'];patch=here/'source.patch'
if digest(patch)!=doc['patch_sha256']:raise SystemExit('Unexpected patch')
if args.mode=='verify':
 if digest(target)!=post:raise SystemExit('Patched postimage mismatch')
else:
 rev=args.mode=='reverse';source,dest=(post,pre) if rev else (pre,post)
 if digest(target)!=source:raise SystemExit('Different integration base; rebase this one setting, never overwrite a newer launcher')
 git=['git','-C',str(root),'apply','--no-index','--whitespace=error-all']
 if rev:git+=['--reverse']
 subprocess.run(git+['--check',str(patch)],check=True);subprocess.run(git+[str(patch)],check=True)
 if digest(target)!=dest:raise SystemExit('Postimage mismatch')
print(args.mode+' OK')
