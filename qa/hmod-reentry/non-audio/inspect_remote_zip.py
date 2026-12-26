#!/usr/bin/env python3
"""Read only exact ZIP directory metadata from the user-authorized existing 26.3 archive."""
import struct,json,pathlib,hashlib
from exact_fetch import exact_range, RangeError
from resource_pin import URL,SIZE,COUNT,CD_SIZE,CD_SHA
base=pathlib.Path(__file__).parent
def check(ok,code):
    if not ok: raise RangeError(code)
def main():
    e=exact_range(URL,SIZE-22,SIZE,SIZE)
    magic,disk,cd_disk,disk_n,n,cd_size,cd_offset,comment=struct.unpack("<4s4H2LH",e)
    check((magic,disk,cd_disk,disk_n,n,cd_size,comment)==(b"PK\x05\x06",0,0,COUNT,COUNT,CD_SIZE,0) and cd_offset+cd_size==SIZE-22,"CENTRAL_EOCD")
    cd=exact_range(URL,cd_offset,cd_offset+cd_size,SIZE)
    sha=hashlib.sha256(cd).hexdigest()
    check(sha==CD_SHA,"CENTRAL_SHA")
    rows=[];cursor=0
    for i in range(n):
        fields=struct.unpack_from("<4s6H3L5H2L",cd,cursor)
        check(fields[0]==b"PK\x01\x02","CENTRAL_MAGIC")
        _,made,need,flags,method,tm,dt,crc,packed,raw,nlen,xlen,clen,disk,ia,ea,offset=fields
        check(not disk and not flags&1 and cursor+46+nlen+xlen+clen<=len(cd) and offset<cd_offset,"CENTRAL_ENTRY")
        name=cd[cursor+46:cursor+46+nlen].decode("utf-8" if flags&2048 else "cp437")
        cursor+=46+nlen+xlen+clen
        check(not(name.startswith("/") or "\\" in name or "\x00" in name or any(x in (".","..","") for x in name.rstrip("/").split("/"))),"CENTRAL_PATH")
        rows.append({"name":name,"packed":packed,"raw":raw,"offset":offset,"method":method,"crc":crc,"flags":flags})
    check(cursor==len(cd) and len({x["offset"] for x in rows})==n and len({x["name"] for x in rows})==n,"CENTRAL_DUPLICATE")
    (base/"directory.json").write_text(json.dumps({"source":URL,"size":SIZE,"directory_offset":cd_offset,"central_sha256":sha,"entries":rows}))
    print(f"RESOURCE_CENTRAL_VERIFIED count={n} bytes={cd_size} sha256={sha}")
if __name__=="__main__":
    try: main()
    except RangeError as e:
        print(f"RESOURCE_FAILED code={e.code} phase=directory range=-1 entry=-1 category=none",flush=True);raise SystemExit(1)
    except (OSError,UnicodeError,ValueError,struct.error):
        print("RESOURCE_FAILED code=CENTRAL_STRUCTURE phase=directory range=-1 entry=-1 category=none",flush=True);raise SystemExit(1)

