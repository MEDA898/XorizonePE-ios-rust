#!/usr/bin/env python3
"""Read exactly ONE authorized nonaudio ZIP local record, then report only
schema/version checks and the public exporter's canonical hash. This is a
metadata diagnostic, not a resource install or an automatic pin correction."""
import hashlib
import json
import pathlib
import re
from exact_fetch import exact_range, RangeError
from fetch_non_audio import make_plan,extract_member,ResourceFailure,require
from resource_pin import URL,SIZE

BASE=pathlib.Path(__file__).parent
NAME="resources/horizon-resources.json"
EXPECTED_EXPORTER="0091b8c47697502f9b8d26d4ea4a7316e069538ee71bceb12074ae10ba1ba104"
MAX_SPAN=64*1024

def read_one_manifest(d,fetcher=exact_range):
    # Reuse the exact pinned-directory and known full nonaudio plan checks,
    # but neither execute any of those 16 ranges nor create private-resources.
    make_plan(d)
    rows=sorted(d["entries"],key=lambda x:x["offset"])
    matches=[(i,x) for i,x in enumerate(rows) if x["name"]==NAME]
    require(len(matches)==1,"MANIFEST_ENTRY_COUNT","metadata")
    i,x=matches[0]
    start=x["offset"];end=rows[i+1]["offset"] if i+1<len(rows) else d["directory_offset"]
    require(0<end-start<=MAX_SPAN and 0<x["raw"]<=MAX_SPAN and 0<x["packed"]<=MAX_SPAN,"MANIFEST_RANGE_SIZE","metadata")
    try:
        # Exactly one local-record interval (bounded to next central-record
        # offset), never an adjacent record, entire ZIP or the 16 payload spans.
        data=fetcher(URL,start,end,SIZE)
    except RangeError as exc:
        raise ResourceFailure(exc.code,phase="fetch",range_no=0,entry_no=i,category="json") from None
    require(len(data)==end-start,"MANIFEST_RANGE_LENGTH","metadata")
    try:
        name,raw=extract_member(data,start,x,end)
    except ResourceFailure as exc:
        raise exc.locate(range_no=0,entry_no=i,category="json") from None
    require(name==NAME and len(raw)==x["raw"],"MANIFEST_LOCAL_IDENTITY","metadata")
    print(f"RESOURCE_MANIFEST_RANGE_VERIFIED ranges=1 transferred={end-start} raw={len(raw)}",flush=True)
    return raw

def unique_object(pairs):
    out={}
    for k,v in pairs:
        if k in out: raise ResourceFailure("MANIFEST_DUPLICATE_KEY",phase="metadata")
        out[k]=v
    return out

def field_type(value):
    return {str:"string",int:"number",float:"number",dict:"object",list:"array",bool:"boolean",type(None):"null"}.get(type(value),"other")

def emit_exporter(label,container,key):
    # Labels are caller-fixed; never print arbitrary field names or values.
    if not isinstance(container,dict) or key not in container:
        print(f"RESOURCE_EXPORTER_FIELD field={label} state=missing expected={EXPECTED_EXPORTER}",flush=True)
        return "missing"
    value=container[key]
    if not isinstance(value,str):
        print(f"RESOURCE_EXPORTER_FIELD field={label} state=type_invalid type={field_type(value)} expected={EXPECTED_EXPORTER}",flush=True)
        return "type_invalid"
    if re.fullmatch(r"[a-fA-F0-9]{64}",value) is None:
        print(f"RESOURCE_EXPORTER_FIELD field={label} state=invalid_hex expected={EXPECTED_EXPORTER}",flush=True)
        return "invalid_hex"
    canonical=value.lower()
    casing="lower" if value==canonical else "mixed_or_upper"
    exact="true" if value==EXPECTED_EXPORTER else "false"
    print(f"RESOURCE_EXPORTER_FIELD field={label} state=hex case={casing} expected={EXPECTED_EXPORTER} observed={canonical} exact_match={exact}",flush=True)
    return "match" if exact=="true" else "mismatch"

def observe(raw):
    try:
        manifest=json.loads(raw,object_pairs_hook=unique_object)
    except (ValueError,UnicodeError):
        raise ResourceFailure("MANIFEST_JSON_INVALID",phase="metadata") from None
    require(isinstance(manifest,dict) and type(manifest.get("schema")) is int and manifest["schema"]==7,"MANIFEST_SCHEMA","metadata")
    require(manifest.get("minecraft")=="26.3","MANIFEST_MINECRAFT","metadata")
    require(type(manifest.get("data_version")) is int and manifest["data_version"]==5023,"MANIFEST_DATA_VERSION","metadata")
    print(f"RESOURCE_MANIFEST_VERIFIED bytes={len(raw)} sha256={hashlib.sha256(raw).hexdigest()} schema=7 minecraft=26.3 data_version=5023",flush=True)
    result=emit_exporter("exporter_sha256",manifest,"exporter_sha256")
    # Inspect only predefined plausible aliases when the expected field is
    # missing; never choose one as a replacement or dump unknown JSON keys.
    if result=="missing":
        for label,container,key in [
            ("origin_exporter_sha256",manifest.get("origin"),"exporter_sha256"),
            ("exporterSha256",manifest,"exporterSha256"),
            ("exporter_hash",manifest,"exporter_hash"),
            ("heightmap_exporter_sha256",manifest,"heightmap_exporter_sha256"),
        ]:
            if isinstance(container,dict) and key in container:
                emit_exporter(label,container,key)
    print(f"RESOURCE_MANIFEST_ONLY_COMPLETE result={result}",flush=True)
    # This never updates the original pin. A mismatch/missing/invalid field is
    # an explicit fail-closed diagnostic result, not a full lab success.
    return result

def main():
    try:
        d=json.loads((BASE/"directory.json").read_text())
        result=observe(read_one_manifest(d))
        return 0 if result=="match" else 1
    except ResourceFailure as e:
        print(e.marker(),flush=True);return 1
    except (OSError,ValueError,KeyError,TypeError):
        print(ResourceFailure("MANIFEST_PREFLIGHT_STRUCTURE",phase="metadata").marker(),flush=True);return 1

if __name__=="__main__":
    raise SystemExit(main())

