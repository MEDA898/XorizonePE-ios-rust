#!/usr/bin/env python3
"""Extract only the known non-audio ranges of the exact authorized 26.3 ZIP.
No full-archive reads or arbitrary nested archive extraction. The local ZIP64
header form is normalized before checking it against pinned central metadata.
"""
import concurrent.futures
import hashlib
import io
import json
import pathlib
import struct
import zipfile
import zlib
from exact_fetch import exact_range, RangeError
from resource_pin import URL, SIZE, COUNT, CD_SIZE, CD_SHA, FILE_COUNT, RANGE_COUNT, RANGE_BYTES, RAW_BYTES, MANIFEST_SIZE, MANIFEST_SHA, EXPORTER_SHA

BASE = pathlib.Path(__file__).parent
ALLOWED = {".json", ".nbt", ".png", ".mcmeta", ".fsh", ".vsh", ".glsl", ".txt", ".cache"}
FONT_ARCHIVE_NAMES = {"unifont.zip","unifont_jp.zip","unifont_pua.zip"}
def is_font_archive(name):
    return name.startswith("resources/assets/minecraft/font/") and pathlib.PurePosixPath(name).name in FONT_ARCHIVE_NAMES
AUDIO = {".ogg", ".mp3", ".flac", ".wav", ".aac", ".m4a", ".mid", ".midi", ".opus", ".aiff", ".mp4", ".webm"}

class ResourceFailure(Exception):
    def __init__(self, code, *, phase="entry", range_no=-1, entry_no=-1, category="none"):
        super().__init__(code)
        self.code, self.phase = code, phase
        self.range_no, self.entry_no, self.category = range_no, entry_no, category
    def locate(self, *, range_no, entry_no=-1, category="none"):
        return ResourceFailure(self.code, phase=self.phase, range_no=range_no, entry_no=entry_no, category=category)
    def marker(self):
        return f"RESOURCE_FAILED code={self.code} phase={self.phase} range={self.range_no} entry={self.entry_no} category={self.category}"

def require(ok, code, phase="entry"):
    if not ok:
        raise ResourceFailure(code, phase=phase)

def safe_name(name):
    return bool(name) and not name.startswith("/") and chr(92) not in name and chr(0) not in name and not any(p in ("", ".", "..") for p in name.rstrip("/").split("/"))

def eligible(x):
    p=x["name"]
    if not p.startswith("resources/") or any(c.lower() in ("sounds","music","resourcepacks") for c in pathlib.PurePosixPath(p).parts):
        return False
    if p.startswith("resources/assets/minecraft/lang/") and not p.endswith(("/en_us.json","/ru_ru.json")):
        return False
    return p.endswith("/") or pathlib.Path(p).suffix.lower() in ALLOWED or is_font_archive(p)

def category(name):
    if name.endswith("/"): return "directory"
    if is_font_archive(name): return "font_archive"
    suffix=pathlib.Path(name).suffix.lower()
    return {".json":"json",".nbt":"nbt",".png":"png",".fsh":"shader",".vsh":"shader",".glsl":"shader",".mcmeta":"metadata",".txt":"text",".cache":"cache"}.get(suffix,"other")

def make_plan(d):
    require(d.get("source")==URL and d.get("size")==SIZE and d.get("central_sha256")==CD_SHA and d.get("directory_offset")==SIZE-22-CD_SIZE,"CENTRAL_PIN","plan")
    rows=sorted(d["entries"],key=lambda x:x["offset"])
    require(len(rows)==COUNT and len({x["name"] for x in rows})==COUNT and len({x["offset"] for x in rows})==COUNT,"CENTRAL_COUNT","plan")
    jobs=[];current=[];selected=set();raw_total=0
    for i,x in enumerate(rows):
        offset=x["offset"];end=rows[i+1]["offset"] if i+1<len(rows) else d["directory_offset"]
        require(0<=offset<end<=d["directory_offset"],"CENTRAL_OFFSET","plan")
        require(safe_name(x["name"]),"CENTRAL_NAME","plan")
        if eligible(x):
            require(x["packed"]>=0 and 0<=x["raw"]<=64<<20 and x["packed"]+30<=end-offset and x["method"] in (0,8) and not x["flags"]&1,"CENTRAL_ENTRY_BOUND","plan")
            if x["name"].endswith("/"):
                # Ordinary stored or deflated-empty directories are harmless.
                # Refuse nonempty directory records before any range read.
                require(x["raw"]==0 and x["crc"]==0,"CENTRAL_DIRECTORY_NONEMPTY","plan")
            else:
                selected.add(x["name"]);raw_total+=x["raw"]
            current.append((i,x,end))
        elif current:
            jobs.append(current);current=[]
    if current: jobs.append(current)
    total=sum(job[-1][2]-job[0][1]["offset"] for job in jobs)
    require(len(jobs)==RANGE_COUNT and total==RANGE_BYTES and len(selected)==FILE_COUNT and raw_total==RAW_BYTES,"PLAN_TOTALS","plan")
    return jobs,selected

def zip64_sizes(extra, packed32, raw32):
    """Normalize legal ZIP64 local placeholders. Do not ignore sizes/CRC or
    accept arbitrary extra fields. ZIP64 stores uncompressed then compressed.
    """
    if packed32!=0xffffffff and raw32!=0xffffffff:
        return packed32,raw32
    cursor=0;z64=None
    while cursor<len(extra):
        require(cursor+4<=len(extra),"ZIP64_EXTRA_TRUNCATED")
        tag,n=struct.unpack_from("<HH",extra,cursor);cursor+=4
        require(cursor+n<=len(extra),"ZIP64_EXTRA_TRUNCATED")
        if tag==1:
            require(z64 is None,"ZIP64_EXTRA_DUPLICATE")
            z64=extra[cursor:cursor+n]
        cursor+=n
    require(z64 is not None,"ZIP64_EXTRA_MISSING")
    # APPNOTE: the local ZIP64 extra contains original and compressed sizes.
    require(len(z64)>=16,"ZIP64_SIZES_MISSING")
    raw64,packed64=struct.unpack_from("<QQ",z64)
    require(raw32==0xffffffff or raw32==raw64,"ZIP64_RAW_CONFLICT")
    require(packed32==0xffffffff or packed32==packed64,"ZIP64_PACKED_CONFLICT")
    return packed64,raw64

def extract_member(b, start, x, entry_end):
    require(eligible(x),"ENTRY_FILTER")
    off=x["offset"]-start
    bound=entry_end-start
    require(0<=off<=bound<=len(b) and off+30<=bound,"LOCAL_HEADER_BOUND")
    magic,ver,flags,method,mtime,mdate,crc,packed,size,nlen,xlen=struct.unpack_from("<4s5H3L2H",b,off)
    require(magic==b"PK\x03\x04","LOCAL_MAGIC")
    require(not flags&1 and method==x["method"] and (flags&0x809)==(x["flags"]&0x809),"LOCAL_FLAGS_METHOD")
    name_end=off+30+nlen;dataoff=name_end+xlen
    require(name_end<=dataoff<=bound,"LOCAL_EXTRA_BOUND")
    try:
        n=b[off+30:name_end].decode("utf-8" if flags&2048 else "cp437")
    except UnicodeError:
        raise ResourceFailure("LOCAL_NAME_ENCODING")
    require(n==x["name"] and safe_name(n),"LOCAL_NAME")
    require(dataoff+x["packed"]<=bound,"LOCAL_PAYLOAD_BOUND")
    packed,size=zip64_sizes(b[name_end:dataoff],packed,size)
    # A streaming ZIP may defer the size and CRC to a trailing descriptor; its
    # zero placeholders are valid. Nonzero values must match central metadata.
    if flags&8:
        require(crc in (0,x["crc"]) and packed in (0,x["packed"]) and size in (0,x["raw"]),"LOCAL_DESCRIPTOR_HEADER_SIZE")
    else:
        require((crc,packed,size)==(x["crc"],x["packed"],x["raw"]),"LOCAL_SIZE_CRC")
    payload=b[dataoff:dataoff+x["packed"]]
    require(len(payload)==x["packed"] and x["raw"]<=64<<20,"PAYLOAD_SIZE")
    if method==0:
        rawbytes=payload
    elif method==8:
        try:
            dec=zlib.decompressobj(-15);rawbytes=dec.decompress(payload,x["raw"]+1)
        except zlib.error:
            raise ResourceFailure("DEFLATE_INVALID")
        require(dec.eof and not dec.unused_data and not dec.unconsumed_tail,"DEFLATE_TRAILING")
    else:
        raise ResourceFailure("METHOD_UNSUPPORTED")
    require(len(rawbytes)==x["raw"],"RAW_SIZE")
    require(zlib.crc32(rawbytes)&0xffffffff==x["crc"],"CRC_MISMATCH")
    if n.endswith("/"):
        require(not rawbytes,"DIRECTORY_NONEMPTY")
    return n,rawbytes

def verify_font_directory(rawbytes):
    # Only three pinned font archives reach this function; inspect their
    # directory metadata but never extract members, arbitrary nested archives,
    # audio/video, or non-reviewed entry types.
    try:
        with zipfile.ZipFile(io.BytesIO(rawbytes)) as font:
            infos=font.infolist()
            require(len({i.filename for i in infos})==len(infos),"FONT_DUPLICATE")
            for member in infos:
                name=member.filename;path=pathlib.PurePosixPath(name)
                require(safe_name(name) and not member.flag_bits&1 and ((member.external_attr>>16)&0o170000)!=0o120000,"FONT_MEMBER_UNSAFE")
                require(not any(c.lower() in ("music","sounds","resourcepacks") for c in path.parts) and path.suffix.lower() not in AUDIO,"FONT_AUDIO_REFUSED")
                require(member.is_dir() or path.suffix.lower() in (".hex",".txt",".md",".json",".license") or path.name.lower() in ("license","readme","copying"),"FONT_MEMBER_UNREVIEWED")
    except (zipfile.BadZipFile,UnicodeError,struct.error):
        raise ResourceFailure("FONT_DIRECTORY_INVALID")

def fetch_job(range_no,job,root,fetcher=exact_range):
    start=job[0][1]["offset"];end=job[-1][2]
    try:
        b=fetcher(URL,start,end,SIZE)
    except RangeError as exc:
        raise ResourceFailure(exc.code,phase="fetch",range_no=range_no) from None
    require(len(b)==end-start,"PAYLOAD_RANGE_LENGTH","fetch")
    count=raw=0
    for entry_no,x,entry_end in job:
        kind=category(x["name"])
        try:
            n,rawbytes=extract_member(b,start,x,entry_end)
            if n.endswith("/"):
                continue
            if is_font_archive(n):
                verify_font_directory(rawbytes)
            path=root.joinpath(*pathlib.PurePosixPath(n).parts[1:])
            path.parent.mkdir(parents=True,exist_ok=True)
            with path.open("xb") as file:
                file.write(rawbytes)
            count+=1;raw+=len(rawbytes)
        except ResourceFailure as exc:
            raise exc.locate(range_no=range_no,entry_no=entry_no,category=kind) from None
        except OSError:
            raise ResourceFailure("LOCAL_WRITE",phase="write",range_no=range_no,entry_no=entry_no,category=kind) from None
        except (ValueError,TypeError,struct.error):
            raise ResourceFailure("LOCAL_STRUCTURE",range_no=range_no,entry_no=entry_no,category=kind) from None
    return count,raw

def verify_metadata(root):
    try:
        with (root/"horizon-resources.json").open("rb") as f:
            raw=f.read(MANIFEST_SIZE+1)
        require(len(raw)==MANIFEST_SIZE,"MANIFEST_PIN_SIZE","metadata")
        require(hashlib.sha256(raw).hexdigest()==MANIFEST_SHA,"MANIFEST_PIN_SHA","metadata")
        manifest=json.loads(raw)
        behaviours=json.loads((root/"block-behaviours.json").read_text())
    except (OSError,ValueError,UnicodeError):
        raise ResourceFailure("METADATA_JSON_INVALID",phase="metadata") from None
    require(isinstance(manifest,dict) and manifest.get("schema")==7,"MANIFEST_SCHEMA","metadata")
    require(manifest.get("minecraft")=="26.3","MANIFEST_MINECRAFT","metadata")
    require(manifest.get("data_version")==5023,"MANIFEST_DATA_VERSION","metadata")
    require(manifest.get("exporter_sha256")==EXPORTER_SHA,"MANIFEST_EXPORTER","metadata")
    require(not (root/"horizon-prepare.json").exists() and not (root/"datafix-tables.json").exists(),"MODERN_STAMP_UNEXPECTED","metadata")
    require(isinstance(behaviours,dict) and set(behaviours)=={"blocks","states","items","fluids","fire"},"BLOCK_BEHAVIOUR_SCHEMA","metadata")
    print(f"RESOURCE_MANIFEST_PIN_VERIFIED bytes={MANIFEST_SIZE} sha256={MANIFEST_SHA} exporter={EXPORTER_SHA}",flush=True)

def main():
    try:
        d=json.loads((BASE/"directory.json").read_text())
        jobs,selected=make_plan(d)
        print(f"RESOURCE_PLAN_VERIFIED count={FILE_COUNT} ranges={RANGE_COUNT} transferred={RANGE_BYTES} raw={RAW_BYTES}",flush=True)
        root=BASE/"private-resources";root.mkdir(exist_ok=False)
        results=[]
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            futures=[pool.submit(fetch_job,i,job,root) for i,job in enumerate(jobs)]
            for i,future in enumerate(futures):
                try:
                    count,raw=future.result()
                    results.append((count,raw))
                    print(f"RESOURCE_RANGE_OK range={i} count={count} raw={raw}",flush=True)
                except ResourceFailure:
                    for pending in futures: pending.cancel()
                    raise
        require(sum(x[0] for x in results)==FILE_COUNT and sum(x[1] for x in results)==RAW_BYTES,"OUTPUT_TOTALS","complete")
        require(len(selected)==FILE_COUNT and all(p.suffix.lower() not in AUDIO for p in root.rglob("*") if p.is_file()),"OUTPUT_AUDIO","complete")
        verify_metadata(root)
        digest=hashlib.sha256()
        for p in sorted(x for x in root.rglob("*") if x.is_file()):
            digest.update(p.relative_to(root).as_posix().encode());digest.update(bytes([0]))
            with p.open("rb") as f: digest.update(hashlib.file_digest(f,"sha256").digest())
        print("RESOURCE_NONAUDIO_MANIFEST_SHA256",digest.hexdigest())
        print("PASS only selected non-audio resources",FILE_COUNT,"raw bytes",RAW_BYTES)
        return 0
    except ResourceFailure as exc:
        print(exc.marker(),flush=True)
        return 1
    except (OSError,ValueError,TypeError,KeyError,struct.error):
        print(ResourceFailure("PLAN_OR_IO_FAILURE",phase="plan").marker(),flush=True)
        return 1
    except Exception:
        print(ResourceFailure("UNEXPECTED_FAILURE",phase="complete").marker(),flush=True)
        return 1

if __name__=="__main__":
    raise SystemExit(main())

