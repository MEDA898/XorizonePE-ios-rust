#!/usr/bin/env python3
"""The exact official public registry index only. No fallback or raw logging.
MAX_INDEX from Horizon SDK 7ec3f5b crates/horizon-mod-package/src/index/record.rs:
pub const MAX_INDEX: u64 = 16 << 20;
The official launcher and in-game browser both use that bound.
"""
import hashlib
import http.client
import socket
import ssl
import urllib.error
import urllib.request
import urllib.parse
import zlib

INDEX_URL="https://horizon-rust.github.io/horizon-mods/index.json"
JEI_ASSET_URL="https://github.com/horizon-rust/horizon-mods/releases/download/jei_horizon-0.4.9/jei_horizon-0.4.9.hmod"
JEI_ASSET_SIZE=3866586
MAX_INDEX=16<<20
PREVIOUS_LIMIT=4<<20
# Both encoded input and decoded JSON are bounded; even a tiny gzip bomb
# cannot allocate beyond MAX_INDEX+1 decoded bytes.
MAX_WIRE=MAX_INDEX

class RegistryReadError(ValueError):
    def __init__(self,code):
        super().__init__(code);self.code=code

class ExactIndexRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,req,fp,code,msg,headers,newurl):
        # The registry is exactly this HTTPS origin and path. A redirect to a
        # different domain, path, query, userinfo, or scheme is a hard refusal.
        if req.full_url!=INDEX_URL or newurl!=INDEX_URL:
            raise RegistryReadError("REGISTRY_REDIRECT_REFUSED")
        return super().redirect_request(req,fp,code,msg,headers,newurl)

OPENER=urllib.request.build_opener(urllib.request.ProxyHandler({}),ExactIndexRedirect())

def header_values(headers,key):
    if headers is None:return []
    if hasattr(headers,"get_all"):
        return headers.get_all(key) or []
    value=headers.get(key)
    return [] if value is None else [value]

def length_header(headers):
    values=header_values(headers,"Content-Length")
    if not values:return None,"unknown"
    if len(values)!=1:return None,"invalid"
    value=values[0]
    if not isinstance(value,str) or not value.isascii() or not value.isdigit() or len(value)>12:
        return None,"invalid"
    return int(value),str(int(value))

def encoding_header(headers):
    values=header_values(headers,"Content-Encoding")
    if not values:return "identity"
    if len(values)!=1:return "multiple"
    value=values[0]
    if not isinstance(value,str):return "other"
    value=value.strip().lower()
    return value if value in ("identity","gzip","br","deflate") else "other"

def decode_gzip(wire):
    try:
        z=zlib.decompressobj(16+zlib.MAX_WBITS)
        raw=z.decompress(wire,MAX_INDEX+1)
    except zlib.error:
        raise RegistryReadError("REGISTRY_GZIP_INVALID") from None
    if len(raw)>MAX_INDEX:
        raise RegistryReadError("REGISTRY_DECODED_CAP")
    # Require exactly one complete, checksum-valid gzip member. No concatenated
    # streams, trailing bytes, unconsumed input, or unbounded flush.
    if not z.eof or z.unused_data or z.unconsumed_tail:
        raise RegistryReadError("REGISTRY_GZIP_TRAILING_OR_TRUNCATED")
    return raw

def report_meta(status,encoding,length):
    safe_status=status if isinstance(status,int) and 100<=status<=599 else 0
    print(f"REGISTRY_HTTP_METADATA status={safe_status} encoding={encoding} length={length} limit={MAX_INDEX}",flush=True)

def read_official_index():
    req=urllib.request.Request(INDEX_URL,headers={"User-Agent":"Horizon-PE-registry-verification/1","Accept-Encoding":"identity"})
    try:
        with OPENER.open(req,timeout=45) as f:
            # Even if the network stack follows redirects, the final URL must
            # be exactly the authorized official registry HTTPS URL.
            if hasattr(f,"geturl") and f.geturl()!=INDEX_URL:
                raise RegistryReadError("REGISTRY_FINAL_URL_REFUSED")
            length,formatted=length_header(f.headers)
            enc=encoding_header(f.headers)
            report_meta(f.status,enc,formatted)
            if f.status!=200:raise RegistryReadError("REGISTRY_STATUS_NOT_200")
            if formatted=="invalid":raise RegistryReadError("REGISTRY_LENGTH_INVALID")
            if enc not in ("identity","gzip"):raise RegistryReadError("REGISTRY_ENCODING_UNSUPPORTED")
            if length is not None and length>MAX_WIRE:raise RegistryReadError("REGISTRY_LENGTH_CAP")
            # Header known: read at most one byte past the declared length
            # (also limited by MAX_WIRE+1). Unknown: limit+1 exactly.
            bound=MAX_WIRE+1 if length is None else min(MAX_WIRE+1,length+1)
            wire=f.read(bound)
            if len(wire)>MAX_WIRE:raise RegistryReadError("REGISTRY_BODY_CAP")
            if length is not None and len(wire)!=length:raise RegistryReadError("REGISTRY_LENGTH_MISMATCH")
            raw=wire if enc=="identity" else decode_gzip(wire)
            if len(raw)>MAX_INDEX:raise RegistryReadError("REGISTRY_DECODED_CAP")
            cause="encoding_refused" if enc!="identity" else "size_limit" if len(raw)>PREVIOUS_LIMIT else "within_previous_cap"
            print(f"REGISTRY_INDEX_BODY wire={len(wire)} decoded={len(raw)} sha256={hashlib.sha256(raw).hexdigest()} previous_gate={cause}",flush=True)
            return raw
    except RegistryReadError:raise
    except urllib.error.HTTPError as e:
        status=e.code;_,formatted=length_header(e.headers)
        report_meta(status,encoding_header(e.headers),formatted);e.close()
        raise RegistryReadError("REGISTRY_HTTP_"+str(status) if isinstance(status,int) and 100<=status<=599 else "REGISTRY_HTTP_OTHER") from None
    except urllib.error.URLError as e:
        reason=e.reason
        code="REGISTRY_DNS" if isinstance(reason,socket.gaierror) else "REGISTRY_TIMEOUT" if isinstance(reason,(TimeoutError,socket.timeout)) else "REGISTRY_TLS" if isinstance(reason,ssl.SSLError) else "REGISTRY_NETWORK"
        raise RegistryReadError(code) from None
    except (TimeoutError,socket.timeout):
        raise RegistryReadError("REGISTRY_TIMEOUT") from None
    except http.client.IncompleteRead:
        raise RegistryReadError("REGISTRY_TRUNCATED_BODY") from None
    except http.client.HTTPException:
        raise RegistryReadError("REGISTRY_HTTP_PROTOCOL") from None
    except (OSError,ValueError):
        raise RegistryReadError("REGISTRY_RESPONSE_INVALID") from None


# Binary release asset: only the exact registry URL and GitHub's official
# redirect asset hosts. The package digest remains checked by fetch_jei.
# Signed asset redirect queries are never printed.
def asset_host(url):
    try:
        p=urllib.parse.urlsplit(url)
        if p.scheme!="https" or p.username or p.password or p.port not in (None,443) or p.fragment:return None
        if url==JEI_ASSET_URL:return "registry"
        if p.hostname in ("release-assets.githubusercontent.com","objects.githubusercontent.com"):return "github_asset"
    except ValueError:pass
    return None

class AssetRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,req,fp,code,msg,headers,newurl):
        if asset_host(req.full_url) is None or asset_host(newurl) is None:
            raise RegistryReadError("ASSET_REDIRECT_REFUSED")
        return super().redirect_request(req,fp,code,msg,headers,newurl)

ASSET_OPENER=urllib.request.build_opener(urllib.request.ProxyHandler({}),AssetRedirect())

def report_asset(status,encoding,length,host):
    safe_status=status if isinstance(status,int) and 100<=status<=599 else 0
    print(f"JEI_ASSET_HTTP_METADATA status={safe_status} encoding={encoding} length={length} final_host={host or 'refused'}",flush=True)

def read_fixed_asset():
    req=urllib.request.Request(JEI_ASSET_URL,headers={"User-Agent":"Horizon-PE-registry-verification/1","Accept-Encoding":"identity"})
    try:
        with ASSET_OPENER.open(req,timeout=45) as f:
            host=asset_host(f.geturl()) if hasattr(f,"geturl") else None
            if host is None:raise RegistryReadError("ASSET_FINAL_URL_REFUSED")
            length,formatted=length_header(f.headers);enc=encoding_header(f.headers)
            report_asset(f.status,enc,formatted,host)
            if f.status!=200:raise RegistryReadError("ASSET_STATUS_NOT_200")
            if enc!="identity":raise RegistryReadError("ASSET_ENCODING_REFUSED")
            if formatted=="invalid":raise RegistryReadError("ASSET_LENGTH_INVALID")
            if length is not None and length!=JEI_ASSET_SIZE:raise RegistryReadError("ASSET_LENGTH_HEADER")
            b=f.read(JEI_ASSET_SIZE+1)
            if len(b)!=JEI_ASSET_SIZE:raise RegistryReadError("ASSET_BODY_SIZE")
            return b
    except RegistryReadError:raise
    except urllib.error.HTTPError as e:
        status=e.code;_,formatted=length_header(e.headers)
        report_asset(status,encoding_header(e.headers),formatted,asset_host(e.geturl()));e.close()
        raise RegistryReadError("ASSET_HTTP_"+str(status) if isinstance(status,int) and 100<=status<=599 else "ASSET_HTTP_OTHER") from None
    except urllib.error.URLError as e:
        reason=e.reason
        code="ASSET_DNS" if isinstance(reason,socket.gaierror) else "ASSET_TIMEOUT" if isinstance(reason,(TimeoutError,socket.timeout)) else "ASSET_TLS" if isinstance(reason,ssl.SSLError) else "ASSET_NETWORK"
        raise RegistryReadError(code) from None
    except (TimeoutError,socket.timeout):
        raise RegistryReadError("ASSET_TIMEOUT") from None
    except http.client.IncompleteRead:
        raise RegistryReadError("ASSET_TRUNCATED_BODY") from None
    except http.client.HTTPException:
        raise RegistryReadError("ASSET_HTTP_PROTOCOL") from None
    except (OSError,ValueError):
        raise RegistryReadError("ASSET_RESPONSE_INVALID") from None
