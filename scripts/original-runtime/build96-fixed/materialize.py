#!/usr/bin/env python3
"""Materialize only exact reviewed source blobs omitted by sparse partial checkout.

No persistent Git auth configuration; the job's read-only token is accepted
only in this step and only at the fixed private GitHub API repository path.
No redirects, refs, media paths, blanket history fetch, or source changes.
"""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import urllib.request

REPO = 'MEDA898/XorizonePE-ios-rust'
PARENT = '6e2bf7b59159bb0337af74f61fcd9e0eadc8f2ff'
# Each source manifest is already pinned by the ancestry gate.
MANIFESTS = {
    'build78-cache-recovery-files.json': (13,'f8546d1dfcfd28eea9dd6a44cc670d04039e6dd75eeb08c915daf2e138f76f47'),
    'build77-host-qa-files.json': (14,'226321995fedde2daaebc2f2ae95247186db6249e347b022ed07db32fbd5f9d6'),
    'build76-atomic-files.json': (15,'715a804b63e64286e34f3f3fce3eaccc650a4dbcb85f4e5c1c7d549ad63c7de0'),
    'build75-native-input-files.json': (16,'cca31e7e871859f4a9ddc519d51f989303f815ca476f2f48a0d8b53528e4b486'),
    'build74-scoped-abi-files.json': (17,'e2480a7b367ce3acff652a704685d83592befbcb259d41e4b851d1d5939a59eb'),
    'build73-reentry-files.json': (18,'0d173a97de20d756a39ac1d5b1f479fa48c77b12e394bb047e34fe2aff884100'),
}
def need(ok, label):
    if not ok: raise RuntimeError(label)
def git(*args, input=None):
    return subprocess.check_output(['git','--no-lazy-fetch',*args],input=input)
def sha(data):
    return hashlib.sha256(data).hexdigest()
def expected():
    rows = {}
    for filename,(depth,digest) in MANIFESTS.items():
        path=Path('scripts')/filename
        data=path.read_bytes()
        need(sha(data)==digest,'historical manifest digest')
        for name,row in json.loads(data)['files'].items():
            p=Path(name)
            need(name.startswith('scripts/original-runtime/') and p.suffix in {'.py','.sh','.json','.rs','.patch','.lock','.txt','.md','.toml','.swift'} and not p.is_absolute() and '..' not in p.parts,'historical source scope')
            oid=row['after_blob']; n=row['bytes']; digest256=row['sha256']
            need(re.fullmatch('[a-f0-9]{40}',oid) and re.fullmatch('[a-f0-9]{64}',digest256) and 0<n<=8_000_000,'historical blob bounds')
            need(git('rev-parse','--verify',f'HEAD~{depth}:{name}').decode().strip()==oid,'historical tree identity')
            identity=(n,digest256);need(oid not in rows or rows[oid]==identity,'historical conflicting blob')
            rows[oid]=identity
    need(len(rows)<=100 and sum(n for n,_ in rows.values())<=24_000_000,'historical aggregate bounds')
    return rows
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*a,**kw):
        raise RuntimeError('unexpected GitHub API redirect')
def from_api(token):
    opener=urllib.request.build_opener(NoRedirect)
    def read(oid,n):
        url=f'https://api.github.com/repos/{REPO}/git/blobs/{oid}'
        req=urllib.request.Request(url,headers={'Accept':'application/vnd.github+json','Authorization':'Bearer '+token,'X-GitHub-Api-Version':'2022-11-28','User-Agent':'hpe-private-history-materialization'})
        with opener.open(req,timeout=60) as response:
            d=json.loads(response.read(2*n+4096))
        need(d.get('sha')==oid and d.get('size')==n and d.get('encoding')=='base64','GitHub blob response identity')
        return base64.b64decode(''.join(d['content'].split()),validate=True)
    return read
def materialize(rows,read):
    # Enumerate already local objects, without any implicit promisor fetch.
    objects=dict(line.split() for line in git('cat-file','--batch-all-objects','--batch-check=%(objectname) %(objecttype)').decode().splitlines())
    missing=0
    for oid,(n,digest) in rows.items():
        if oid in objects:
            need(objects[oid]=='blob','historical object type')
            data=git('cat-file','blob',oid)
        else:
            data=read(oid,n);missing+=1
        need(len(data)==n and sha(data)==digest and hashlib.sha1(f'blob {n}\0'.encode()+data).hexdigest()==oid,'historical blob hash')
        if oid not in objects:
            need(git('hash-object','-t','blob','-w','--stdin',input=data).decode().strip()==oid,'historical blob write identity')
    print(f'HPE_PRIVATE_HISTORY_EXACT_BLOBS_PASS checked={len(rows)} materialized={missing}')
def main():
    # Pop token out of the environment before *any* child Git is spawned.
    token=os.environ.pop('HPE_HISTORY_READ_TOKEN','')
    need(os.environ.get('GITHUB_REPOSITORY')==REPO and token,'private read-only repository/token required')
    need(git('remote','get-url','origin').decode().strip() in {'https://github.com/'+REPO,'https://github.com/'+REPO+'.git'},'private remote identity')
    need(git('rev-parse','HEAD^').decode().strip()==PARENT,'exact Build96 failed-attempt parent')
    materialize(expected(),from_api(token))
if __name__=='__main__':
    main()
