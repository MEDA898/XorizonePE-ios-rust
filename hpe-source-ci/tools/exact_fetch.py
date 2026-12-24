#!/usr/bin/env python3
"""Public HTTPS only, bounded reads, no credentials. Fail closed on redirects/ranges."""
import urllib.request, urllib.parse
from pathlib import Path
import hashlib
HOSTS={"github.com","raw.githubusercontent.com","release-assets.githubusercontent.com",
       "objects.githubusercontent.com","horizon-rust.github.io"}
def validate_url(url):
    p=urllib.parse.urlsplit(url)
    if p.scheme!="https" or p.hostname not in HOSTS or p.username or p.password or p.port not in (None,443):
        raise ValueError("unapproved download host")
class Redirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,req,fp,code,msg,headers,newurl):
        validate_url(newurl)
        return super().redirect_request(req,fp,code,msg,headers,newurl)
# No ambient HTTP authentication or cookie jars. No proxy credentials from env.
OPENER=urllib.request.build_opener(urllib.request.ProxyHandler({}), Redirect())
UA="Horizon-PE-source-verification/1"
def read_bounded(url,limit,timeout=45):
    validate_url(url)
    req=urllib.request.Request(url,headers={"User-Agent":UA,"Accept-Encoding":"identity"})
    with OPENER.open(req,timeout=timeout) as f:
        if f.status!=200 or f.headers.get("Content-Encoding","identity")!="identity":
            raise ValueError("not exact direct response")
        raw=f.read(limit+1)
        if len(raw)>limit: raise ValueError("download budget exceeded")
        return raw
def exact_range(url,start,end_exclusive,size):
    validate_url(url)
    if not 0<=start<end_exclusive<=size: raise ValueError("invalid bounded range")
    req=urllib.request.Request(url,headers={"User-Agent":UA,"Accept-Encoding":"identity",
                "Range":f"bytes={start}-{end_exclusive-1}"})
    with OPENER.open(req,timeout=60) as f:
        # Never read the body of a full archive or an inexact response.
        if f.status!=206 or f.headers.get("Content-Range")!=f"bytes {start}-{end_exclusive-1}/{size}" or f.headers.get("Content-Encoding","identity")!="identity":
            raise ValueError("not exact HTTP 206; full archive not fetched")
        n=end_exclusive-start
        if f.headers.get("Content-Length") not in (None,str(n)): raise ValueError("wrong range length")
        raw=f.read(n+1)
        if len(raw)!=n: raise ValueError("truncated range")
        return raw
def verified_write(path,data,sha):
    if hashlib.sha256(data).hexdigest()!=sha: raise ValueError("pinned SHA-256 mismatch")
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(data)

