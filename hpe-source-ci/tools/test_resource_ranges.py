#!/usr/bin/env python3
"""Offline synthetic protocol/ZIP regression tests ONLY. No actual resources,
music, font files, mods, HTTP requests or game binaries are downloaded."""
import io
import contextlib
import hashlib
import json
import pathlib
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import urllib.error
import zipfile
import zlib

import exact_fetch as net
import fetch_non_audio as res
from resource_pin import URL

class Reply:
    def __init__(self,status,headers,data=b"ABCDE"):
        self.status=status;self.headers=headers;self.data=data;self.reads=0
    def __enter__(self):return self
    def __exit__(self,*x):pass
    def read(self,n):self.reads+=1;return self.data[:n]

class Opener:
    def __init__(self,replies):
        self.replies=list(replies);self.requests=[]
    def open(self,request,timeout):
        self.requests.append(request.get_header("Range"))
        x=self.replies.pop(0)
        if isinstance(x,Exception):raise x
        return x

def row_and_bytes(name="resources/data/test.json", payload=b'{"value":1}',method=zipfile.ZIP_DEFLATED,zip64=False,stream=False):
    class Stream(io.BytesIO):
        def seek(self,*args):raise OSError("not seekable")
    buf=Stream() if stream else io.BytesIO()
    with zipfile.ZipFile(buf,"w",compression=method) as z:
        with z.open(name,"w",force_zip64=zip64) as f:f.write(payload)
    blob=buf.getvalue()
    with zipfile.ZipFile(io.BytesIO(blob)) as z:
        info=z.getinfo(name)
        row={"name":name,"packed":info.compress_size,"raw":info.file_size,"offset":info.header_offset,"flags":info.flag_bits,"method":info.compress_type,"crc":info.CRC}
        end=z.start_dir
    return row,blob[:end],end

class ResourceRangeTests(unittest.TestCase):
    def require_code(self,code,fn,*args):
        with self.assertRaises((res.ResourceFailure,net.RangeError)) as cm:fn(*args)
        self.assertEqual(cm.exception.code,code)
    def test_exact_response(self):
        r=Reply(206,{"Content-Range":"bytes 0-4/100","Content-Length":"5"})
        with patch.object(net,"OPENER",Opener([r])):
            self.assertEqual(net.exact_range(URL,0,5,100),b"ABCDE")
        self.assertEqual(r.reads,1)
    def test_wrong_range_and_status_never_read_or_retry(self):
        cases=[
            (200,{}, "RANGE_STATUS_200"),
            (206,{"Content-Range":"bytes 0-5/100"},"RANGE_CONTENT_RANGE"),
            (206,{"Content-Range":"bytes 0-4/101"},"RANGE_CONTENT_RANGE"),
            (206,{"Content-Range":"bytes 0-4/100","Content-Encoding":"gzip"},"RANGE_CONTENT_ENCODING"),
            (206,{"Content-Range":"bytes 0-4/100","Content-Length":"100"},"RANGE_LENGTH_HEADER")]
        for status,headers,code in cases:
            r=Reply(status,headers);o=Opener([r])
            with self.subTest(code=code),patch.object(net,"OPENER",o):
                self.require_code(code,net.exact_range,URL,0,5,100)
                self.assertEqual(r.reads,0);self.assertEqual(o.requests,["bytes=0-4"])
    def test_truncated_body_is_refused(self):
        r=Reply(206,{"Content-Range":"bytes 0-4/100"},b"AB")
        with patch.object(net,"OPENER",Opener([r])):
            self.require_code("RANGE_TRUNCATED",net.exact_range,URL,0,5,100)
        self.assertEqual(r.reads,1)
    def test_http_refusal_not_retried(self):
        e=urllib.error.HTTPError(URL,403,"arbitrary unsafe text",{},io.BytesIO(b"private"))
        o=Opener([e])
        with patch.object(net,"OPENER",o):
            self.require_code("RANGE_HTTP_403",net.exact_range,URL,0,5,100)
        self.assertEqual(o.requests,["bytes=0-4"])
    def test_transient_retry_same_range_only(self):
        e=urllib.error.HTTPError(URL,503,"arbitrary unsafe text",{},io.BytesIO(b"private"));r=Reply(206,{"Content-Range":"bytes 0-4/100"})
        o=Opener([e,r])
        with patch.object(net,"OPENER",o),patch.object(net.time,"sleep"):
            self.assertEqual(net.exact_range(URL,0,5,100),b"ABCDE")
        self.assertEqual(o.requests,["bytes=0-4","bytes=0-4"])
    def test_unapproved_host(self):
        self.require_code("RANGE_HOST",net.exact_range,"https://not-approved.invalid",0,5,100)
    def test_regular_stored_and_deflate(self):
        for method in (zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED):
            row,b,end=row_and_bytes(method=method)
            self.assertEqual(res.extract_member(b,0,row,end),(row["name"],b'{"value":1}'))
    def test_real_forced_zip64_small_entry_regression(self):
        row,b,end=row_and_bytes(zip64=True)
        _,_,flags,_,_,_,crc,packed,size,_,_=struct.unpack_from("<4s5H3L2H",b)
        self.assertFalse(flags&8)
        self.assertEqual((packed,size),(0xffffffff,0xffffffff))
        # The previous strict raw local-header comparison incorrectly rejected
        # this valid ZIP64 archive, even though its actual central sizes/CRC
        # and decompressed payload match exactly.
        self.assertNotEqual((crc,packed,size),(row["crc"],row["packed"],row["raw"]))
        self.assertEqual(res.extract_member(b,0,row,end),(row["name"],b'{"value":1}'))
    def test_streaming_descriptors_and_forced_zip64(self):
        for forced in (False,True):
            row,b,end=row_and_bytes(zip64=forced,stream=True)
            self.assertTrue(row["flags"]&8)
            self.assertEqual(res.extract_member(b,0,row,end),(row["name"],b'{"value":1}'))
    def test_zip64_missing_or_wrong_size_not_accepted(self):
        row,blob,end=row_and_bytes(zip64=True);a=bytearray(blob)
        nlen=struct.unpack_from("<H",a,26)[0];extra=30+nlen
        self.assertEqual(struct.unpack_from("<H",a,extra)[0],1)
        struct.pack_into("<H",a,extra,2)
        self.require_code("ZIP64_EXTRA_MISSING",res.extract_member,bytes(a),0,row,end)
        a=bytearray(blob);struct.pack_into("<Q",a,extra+4,row["raw"]+1)
        self.require_code("LOCAL_SIZE_CRC",res.extract_member,bytes(a),0,row,end)
    def test_bad_crc_and_unsafe_flags_and_name(self):
        row,blob,end=row_and_bytes(method=zipfile.ZIP_STORED)
        a=bytearray(blob);a[-1]^=1
        self.require_code("CRC_MISMATCH",res.extract_member,bytes(a),0,row,end)
        a=bytearray(blob);struct.pack_into("<H",a,6,row["flags"]|1)
        self.require_code("LOCAL_FLAGS_METHOD",res.extract_member,bytes(a),0,row,end)
        a=bytearray(blob);a[30]^=1
        self.require_code("LOCAL_NAME",res.extract_member,bytes(a),0,row,end)
    def test_directory_stored_and_deflate_empty(self):
        for method in (zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED):
            row,b,end=row_and_bytes(name="resources/data/",payload=b"",method=method)
            self.assertEqual(res.extract_member(b,0,row,end),("resources/data/",b""))
    def test_music_and_arbitrary_archive_are_refused(self):
        for name in ("resources/assets/minecraft/sounds/","resources/assets/minecraft/music/foo.json","resources/assets/minecraft/SOUNDS/foo.json","resources/data/example.ogg","resources/data/whatever.zip","resources/resourcepacks/texture.json"):
            self.assertFalse(res.eligible({"name":name}))
        self.assertTrue(res.eligible({"name":"resources/assets/minecraft/font/unifont.zip"}))
    def test_font_metadata_only_and_reject_unreviewed(self):
        def nested(name):
            buf=io.BytesIO()
            with zipfile.ZipFile(buf,"w") as z:z.writestr(name,b"")
            return buf.getvalue()
        res.verify_font_directory(nested("unifont.hex"))
        self.require_code("FONT_AUDIO_REFUSED",res.verify_font_directory,nested("sounds/not-audio.ogg"))
        self.require_code("FONT_MEMBER_UNREVIEWED",res.verify_font_directory,nested("data.zip"))
        self.require_code("FONT_MEMBER_UNSAFE",res.verify_font_directory,nested("../font.hex"))
    def test_exact_plan_separates_audio_range(self):
        # Pure synthetic directory arithmetic; no read of even the dummy ZIP.
        data={"source":URL,"size":172,"central_sha256":"test","directory_offset":150,"entries":[
            {"name":"resources/a.json","offset":0,"packed":1,"raw":1,"crc":1,"flags":0,"method":0},
            {"name":"resources/music/a.ogg","offset":50,"packed":1,"raw":1,"crc":2,"flags":0,"method":0},
            {"name":"resources/b.json","offset":100,"packed":2,"raw":2,"crc":3,"flags":0,"method":0}]}
        with patch.multiple(res,SIZE=172,CD_SIZE=0,CD_SHA="test",COUNT=3,FILE_COUNT=2,RANGE_COUNT=2,RANGE_BYTES=100,RAW_BYTES=3):
            jobs,selected=res.make_plan(data)
            self.assertEqual(len(jobs),2);self.assertEqual(selected,{"resources/a.json","resources/b.json"})
            self.assertEqual([(j[0][1]["offset"],j[-1][2]) for j in jobs],[(0,50),(100,150)])
            self.require_code("CENTRAL_PIN",res.make_plan,{**data,"central_sha256":"different"})
            self.require_code("PLAN_TOTALS",res.make_plan,{**data,"entries":[{**x,"raw":4} if x["offset"]==0 else x for x in data["entries"]]})
    def test_real_verified_resource_pin_constants(self):
        self.assertEqual(res.MANIFEST_SIZE,5778)
        self.assertEqual(res.MANIFEST_SHA,"368ae30ea139edb5018a38a878ef9e939db0a4a5ceca1c5a9d8621d6bc847dfd")
        self.assertEqual(res.EXPORTER_SHA,"145c943637ed177cc4ef8a85f2484da8afd164868e84a8463882feec1653a860")
        self.assertEqual(res.CD_SHA,"967077bd6c9654c7cecf31f3910eed23b89050850899140e784d80bc319de699")
    def test_required_metadata_refusals(self):
        with tempfile.TemporaryDirectory() as d:
            root=pathlib.Path(d);m={"schema":7,"minecraft":"26.3","data_version":5023,"exporter_sha256":res.EXPORTER_SHA}
            file=root/"horizon-resources.json"
            (root/"block-behaviours.json").write_text(json.dumps({k:[] for k in ("blocks","states","items","fluids","fire")}))
            def synthetic_gate(value):
                raw=json.dumps(value).encode();file.write_bytes(raw)
                # Synthetic tests exercise schema and semantic checks
                # independently of the real immutable manifest hash.
                return patch.multiple(res,MANIFEST_SIZE=len(raw),MANIFEST_SHA=hashlib.sha256(raw).hexdigest())
            with synthetic_gate(m),contextlib.redirect_stdout(io.StringIO()) as out:res.verify_metadata(root)
            self.assertIn('RESOURCE_MANIFEST_PIN_VERIFIED',out.getvalue())
            with synthetic_gate({**m,"schema":6}):
                self.require_code("MANIFEST_SCHEMA",res.verify_metadata,root)
            with synthetic_gate({**m,"exporter_sha256":"bad"}):
                self.require_code("MANIFEST_EXPORTER",res.verify_metadata,root)
            with synthetic_gate(m):
                raw=file.read_bytes();file.write_bytes(raw+b" ")
                self.require_code("MANIFEST_PIN_SIZE",res.verify_metadata,root)
            with synthetic_gate(m):
                raw=file.read_bytes();file.write_bytes(raw.replace(b"26.3",b"26.4"))
                self.require_code("MANIFEST_PIN_SHA",res.verify_metadata,root)
            with synthetic_gate(m):
                (root/"block-behaviours.json").write_text("{}")
                self.require_code("BLOCK_BEHAVIOUR_SCHEMA",res.verify_metadata,root)
    def test_manifest_pin_log_filter(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"private.log"
            marker=f"RESOURCE_MANIFEST_PIN_VERIFIED bytes={res.MANIFEST_SIZE} sha256={res.MANIFEST_SHA} exporter={res.EXPORTER_SHA}"
            p.write_text(marker+"\nRESOURCE_MANIFEST_PIN_VERIFIED bytes=5778 sha256="+"0"*64+" exporter="+"1"*64+"\n")
            script=pathlib.Path(__file__).with_name("report.py")
            out=subprocess.check_output([sys.executable,str(script),"resource-selected-ranges",str(p),"0"],text=True)
            self.assertIn(marker,out)
            self.assertNotIn("sha256="+"0"*64,out)
    def test_redacted_machine_diagnostic(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"private.log"
            p.write_text("https://example.test/PRIVATE_TOKEN\nTraceback: /private/PERSONAL/path\nRESOURCE_FAILED code=LOCAL_SIZE_CRC phase=entry range=2 entry=34 category=font_archive\nRESOURCE_FAILED code=BAD phase=entry range=2 entry=34 category=evil/PRIVATE_TOKEN\n")
            script=pathlib.Path(__file__).with_name("report.py")
            out=subprocess.check_output([sys.executable,str(script),"resource-selected-ranges",str(p),"1"],text=True)
            self.assertIn("RESOURCE_FAILED code=LOCAL_SIZE_CRC phase=entry range=2 entry=34 category=font_archive",out)
            self.assertNotIn("PRIVATE_TOKEN",out);self.assertNotIn("PERSONAL",out);self.assertNotIn("code=BAD",out)

if __name__=="__main__":
    unittest.main(verbosity=2)

