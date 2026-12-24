#!/usr/bin/env python3
"""Read only exact ZIP directory metadata from the user-authorized existing 26.3 archive."""
import struct,json,pathlib,hashlib
from exact_fetch import exact_range
URL="https://github.com/MEDA898/voxel-resources-check/releases/download/resources/resources.zip"
SIZE=415511444
COUNT=29520
CD_SIZE=4014772
# The previous complete central-directory SHA wasn't preserved. These are exact
# previously observed dimensions, not a cryptographic pin of the whole ZIP.
base=pathlib.Path(__file__).parent
e=exact_range(URL,SIZE-22,SIZE,SIZE)
magic,disk,cd_disk,disk_n,n,cd_size,cd_offset,comment=struct.unpack("<4s4H2LH",e)
if (magic,disk,cd_disk,disk_n,n,cd_size,comment)!=(b"PK\x05\x06",0,0,COUNT,COUNT,CD_SIZE,0) or cd_offset+cd_size!=SIZE-22:
    raise ValueError("resource metadata changed; stop without fetching payload")
cd=exact_range(URL,cd_offset,cd_offset+cd_size,SIZE)
rows=[];cursor=0
for i in range(n):
    fields=struct.unpack_from("<4s6H3L5H2L",cd,cursor)
    if fields[0]!=b"PK\x01\x02":raise ValueError("bad central entry")
    _,made,need,flags,method,tm,dt,crc,packed,raw,nlen,xlen,clen,disk,ia,ea,offset=fields
    if disk or flags&1 or cursor+46+nlen+xlen+clen>len(cd) or offset>=cd_offset:
        raise ValueError("unsafe resource central entry")
    name=cd[cursor+46:cursor+46+nlen].decode("utf-8" if flags&2048 else "cp437")
    cursor+=46+nlen+xlen+clen
    if name.startswith("/") or "\\" in name or "\x00" in name or any(x in (".","..","") for x in name.rstrip("/").split("/")):
        raise ValueError("unsafe resource path")
    rows.append({"name":name,"packed":packed,"raw":raw,"offset":offset,"method":method,"crc":crc,"flags":flags})
if cursor!=len(cd) or len({x["offset"] for x in rows})!=n or len({x["name"] for x in rows})!=n:
    raise ValueError("duplicate or trailing ZIP directory")
sha=hashlib.sha256(cd).hexdigest()
(base/"directory.json").write_text(json.dumps({"source":URL,"size":SIZE,"directory_offset":cd_offset,"central_sha256":sha,"entries":rows}))
print(f"RESOURCE_CENTRAL_VERIFIED count={n} bytes={cd_size} sha256={sha}")

