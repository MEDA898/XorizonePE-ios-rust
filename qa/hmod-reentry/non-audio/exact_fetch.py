#!/usr/bin/env python3
"""Public HTTPS only, bounded reads, no credentials. Fail closed on redirects/ranges."""
import urllib.request, urllib.parse, urllib.error
from pathlib import Path
import hashlib
import http.client
import socket
import ssl
import time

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

class RangeError(ValueError):
    """Fixed diagnostic code only. Never contain signed URLs, paths or bodies."""
    def __init__(self,code):
        super().__init__(code);self.code=code

def read_bounded(url,limit,timeout=45):
    validate_url(url)
    req=urllib.request.Request(url,headers={"User-Agent":UA,"Accept-Encoding":"identity"})
    with OPENER.open(req,timeout=timeout) as f:
        if f.status!=200 or f.headers.get("Content-Encoding","identity")!="identity":
            raise ValueError("not exact direct response")
        raw=f.read(limit+1)
        if len(raw)>limit: raise ValueError("download budget exceeded")
        return raw

def _status_code(prefix,status):
    return prefix+"_"+str(status) if isinstance(status,int) and 100<=status<=599 else prefix+"_OTHER"
def _network_error(reason):
    if isinstance(reason,(TimeoutError,socket.timeout)): return "RANGE_TIMEOUT"
    if isinstance(reason,socket.gaierror): return "RANGE_DNS"
    if isinstance(reason,ssl.SSLError): return "RANGE_TLS"
    return "RANGE_NETWORK"

def _range_once(req,start,end_exclusive,size):
    try:
        with OPENER.open(req,timeout=60) as f:
            # Never read the body of a full archive or an inexact response.
            if f.status!=206: raise RangeError(_status_code("RANGE_STATUS",f.status))
            if f.headers.get("Content-Range")!=f"bytes {start}-{end_exclusive-1}/{size}":
                raise RangeError("RANGE_CONTENT_RANGE")
            if f.headers.get("Content-Encoding","identity")!="identity":
                raise RangeError("RANGE_CONTENT_ENCODING")
            n=end_exclusive-start
            if f.headers.get("Content-Length") not in (None,str(n)): raise RangeError("RANGE_LENGTH_HEADER")
            raw=f.read(n+1)
            if len(raw)!=n: raise RangeError("RANGE_TRUNCATED")
            return raw
    except RangeError: raise
    except urllib.error.HTTPError as e:
        e.close()
        raise RangeError(_status_code("RANGE_HTTP",e.code)) from None
    except urllib.error.URLError as e:
        raise RangeError(_network_error(e.reason)) from None
    except http.client.IncompleteRead:
        raise RangeError("RANGE_TRUNCATED") from None
    except (TimeoutError,socket.gaierror,ssl.SSLError,ConnectionError,OSError) as e:
        raise RangeError(_network_error(e)) from None
    except ValueError:
        raise RangeError("RANGE_REDIRECT_REFUSED") from None

def exact_range(url,start,end_exclusive,size):
    try: validate_url(url)
    except ValueError: raise RangeError("RANGE_HOST") from None
    if not 0<=start<end_exclusive<=size: raise RangeError("RANGE_BOUNDS")
    req=urllib.request.Request(url,headers={"User-Agent":UA,"Accept-Encoding":"identity",
                "Range":f"bytes={start}-{end_exclusive-1}"})
    # One retry of the SAME bounded request only for a transient timeout or
    # documented retryable HTTP status. Never retry wrong status/headers/CRC,
    # never change the byte interval, and never fall back to a full ZIP.
    retryable={"RANGE_TIMEOUT","RANGE_HTTP_429","RANGE_HTTP_500","RANGE_HTTP_502","RANGE_HTTP_503","RANGE_HTTP_504"}
    for attempt in range(2):
        try:return _range_once(req,start,end_exclusive,size)
        except RangeError as e:
            if attempt or e.code not in retryable: raise
            time.sleep(1)

def verified_write(path,data,sha):
    if hashlib.sha256(data).hexdigest()!=sha: raise ValueError("pinned SHA-256 mismatch")
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(data)

