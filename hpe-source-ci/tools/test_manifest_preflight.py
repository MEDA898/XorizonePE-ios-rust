#!/usr/bin/env python3
"""Synthetic metadata-only guard regression; no network or game files."""
import contextlib
import hashlib
import io
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import inspect_manifest_preflight as pre
import fetch_non_audio as res
from resource_pin import URL

def manifest(exporter=pre.EXPECTED_EXPORTER):
    return {"schema":7,"minecraft":"26.3","data_version":5023,"exporter_sha256":exporter}

def synthetic_directory(value,method=zipfile.ZIP_DEFLATED):
    buff=io.BytesIO()
    raw=json.dumps(value,separators=(",",":")).encode()
    with zipfile.ZipFile(buff,"w",compression=method) as z:
        with z.open(pre.NAME,"w",force_zip64=True) as f:f.write(raw)
        z.writestr("resources/music/decoy.ogg",b"") # name only, not audio
        z.writestr("resources/other.json",b'{"v":1}')
    packed=buff.getvalue()
    with zipfile.ZipFile(io.BytesIO(packed)) as z:
        rows=[{"name":i.filename,"offset":i.header_offset,"packed":i.compress_size,"raw":i.file_size,"flags":i.flag_bits,"method":i.compress_type,"crc":i.CRC} for i in z.infolist()]
        cd=z.start_dir
    size=cd+22
    a,b,c=rows
    d={"source":URL,"size":size,"central_sha256":"synthetic","directory_offset":cd,"entries":rows}
    constants={"SIZE":size,"CD_SIZE":0,"CD_SHA":"synthetic","COUNT":3,"FILE_COUNT":2,"RANGE_COUNT":2,"RANGE_BYTES":b["offset"]+(cd-c["offset"]),"RAW_BYTES":a["raw"]+c["raw"]}
    return d,constants,packed,raw,(0,b["offset"],size)

class ManifestPreflightTests(unittest.TestCase):
    def test_exactly_one_local_entry_no_adjacent_payload(self):
        d,constants,packed,raw,span=synthetic_directory(manifest())
        calls=[]
        def fetch(url,start,end,size):
            calls.append((url,start,end,size));self.assertEqual((start,end,size),span)
            return packed[start:end]
        with patch.multiple(res,**constants),patch.object(pre,"SIZE",span[2]),contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(pre.read_one_manifest(d,fetch),raw)
        self.assertEqual(calls,[(URL,*span)])
        self.assertIn("ranges=1",out.getvalue())
    def test_wrong_central_pin_and_oversize_refuse_before_fetch(self):
        d,constants,packed,raw,span=synthetic_directory(manifest())
        def forbidden(*args):self.fail("payload fetch attempted")
        with patch.multiple(res,**constants),patch.object(pre,"SIZE",span[2]):
            with self.assertRaises(res.ResourceFailure) as cm:pre.read_one_manifest({**d,"central_sha256":"wrong"},forbidden)
            self.assertEqual(cm.exception.code,"CENTRAL_PIN")
            with patch.object(pre,"MAX_SPAN",1):
                with self.assertRaises(res.ResourceFailure) as cm:pre.read_one_manifest(d,forbidden)
                self.assertEqual(cm.exception.code,"MANIFEST_RANGE_SIZE")
    def test_local_identity_failure_no_raw_manifest(self):
        d,constants,packed,raw,span=synthetic_directory(manifest())
        bad=bytearray(packed[span[0]:span[1]]);bad[30]^=1
        with patch.multiple(res,**constants),patch.object(pre,"SIZE",span[2]):
            with self.assertRaises(res.ResourceFailure) as cm:pre.read_one_manifest(d,lambda *a:bytes(bad))
            self.assertEqual(cm.exception.code,"LOCAL_NAME")
    def test_manifest_crc_mismatch_refused(self):
        d,constants,packed,raw,span=synthetic_directory(manifest(),zipfile.ZIP_STORED)
        bad=bytearray(packed[span[0]:span[1]]);bad[-1]^=1
        with patch.multiple(res,**constants),patch.object(pre,"SIZE",span[2]):
            with self.assertRaises(res.ResourceFailure) as cm:pre.read_one_manifest(d,lambda *a:bytes(bad))
            self.assertEqual(cm.exception.code,"CRC_MISMATCH")
    def test_verified_canonical_hash_and_manifest_digest(self):
        value=manifest("f"*64);value["unknown_private_field"]="PRIVATE_SENTINEL"
        raw=json.dumps(value).encode()
        with contextlib.redirect_stdout(io.StringIO()) as out:self.assertEqual(pre.observe(raw),"mismatch")
        self.assertIn("observed="+"f"*64,out.getvalue())
        self.assertIn("sha256="+hashlib.sha256(raw).hexdigest(),out.getvalue())
        self.assertNotIn("PRIVATE_SENTINEL",out.getvalue())
    def test_invalid_missing_type_and_alias_are_not_autoaccepted(self):
        cases=[(manifest(12),"type_invalid"),(manifest("PRIVATE_SENTINEL"),"invalid_hex"),({"schema":7,"minecraft":"26.3","data_version":5023,"origin":{"exporter_sha256":"e"*64}},"missing"),(manifest(pre.EXPECTED_EXPORTER.upper()),"mismatch")]
        for m,want in cases:
            with contextlib.redirect_stdout(io.StringIO()) as out:self.assertEqual(pre.observe(json.dumps(m).encode()),want)
            self.assertNotIn("PRIVATE_SENTINEL",out.getvalue())
            if want=="missing":
                self.assertIn("origin_exporter_sha256",out.getvalue())
                self.assertIn("observed="+"e"*64,out.getvalue())
        with contextlib.redirect_stdout(io.StringIO()): self.assertEqual(pre.observe(json.dumps(manifest()).encode()),"match")
    def test_schema_version_and_duplicate_keys_refused(self):
        for m,code in [({**manifest(),"schema":6},"MANIFEST_SCHEMA"),({**manifest(),"minecraft":"other"},"MANIFEST_MINECRAFT"),({**manifest(),"data_version":0},"MANIFEST_DATA_VERSION")]:
            with self.assertRaises(res.ResourceFailure) as cm:pre.observe(json.dumps(m).encode())
            self.assertEqual(cm.exception.code,code)
        with self.assertRaises(res.ResourceFailure) as cm:pre.observe(b'{"schema":7,"schema":6}')
        self.assertEqual(cm.exception.code,"MANIFEST_DUPLICATE_KEY")
    def test_sanitized_output_allowed_only_fixed_manifest_markers(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"private.log"
            with contextlib.redirect_stdout(io.StringIO()) as out:pre.observe(json.dumps(manifest("f"*64)).encode())
            p.write_text(out.getvalue()+"https://example.test/PRIVATE_TOKEN\nRESOURCE_EXPORTER_FIELD field=evil state=hex case=lower expected="+"0"*64+" observed="+"1"*64+" exact_match=false\n")
            result=subprocess.check_output([sys.executable,str(pathlib.Path(__file__).with_name("report.py")),"resource-manifest",str(p),"1"],text=True)
            self.assertIn("observed="+"f"*64,result)
            self.assertIn("RESOURCE_MANIFEST_VERIFIED",result)
            self.assertNotIn("PRIVATE_TOKEN",result)
            self.assertNotIn("field=evil",result)

if __name__=="__main__":
    unittest.main(verbosity=2)

