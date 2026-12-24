#!/usr/bin/env python3
"""Synthetic HTTP/header/decode guard tests only; no real network or mods."""
import contextlib
import gzip
import http.client
import io
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import urllib.request,urllib.error
import official_registry_fetch as reg

class Reply:
    def __init__(self,status,headers,data,url=reg.INDEX_URL):
        self.status=status;self.headers=headers;self.data=data;self.url=url;self.reads=[]
    def __enter__(self):return self
    def __exit__(self,*x):pass
    def read(self,n):self.reads.append(n);return self.data[:n]
    def geturl(self):return self.url

class Opener:
    def __init__(self,reply):self.reply=reply;self.requests=[]
    def open(self,req,timeout):
        self.requests.append((req.full_url,req.get_header("Accept-encoding")))
        if isinstance(self.reply,Exception):raise self.reply
        return self.reply

class RegistryTransportTests(unittest.TestCase):
    def failure(self,reply,code,read=None,max_index=64,max_wire=64):
        opener=Opener(reply)
        with patch.object(reg,"OPENER",opener),patch.object(reg,"MAX_INDEX",max_index),patch.object(reg,"MAX_WIRE",max_wire),contextlib.redirect_stdout(io.StringIO()) as out:
            with self.assertRaises(reg.RegistryReadError) as cm:reg.read_official_index()
            self.assertEqual(cm.exception.code,code)
        self.assertEqual(opener.requests,[(reg.INDEX_URL,"identity")])
        if read is not None:self.assertEqual(reply.reads,read)
        return out.getvalue()
    def test_exact_official_sdk_cap(self):
        self.assertEqual(reg.MAX_INDEX,16<<20)
        self.assertEqual(reg.MAX_WIRE,16<<20)
        self.assertEqual(reg.PREVIOUS_LIMIT,4<<20)
    def test_identity_previous_cap_exceeded_but_still_bounded(self):
        raw=b"x"*33;reply=Reply(200,{"Content-Length":"33"},raw)
        opener=Opener(reply)
        with patch.object(reg,"OPENER",opener),patch.object(reg,"MAX_INDEX",64),patch.object(reg,"MAX_WIRE",64),patch.object(reg,"PREVIOUS_LIMIT",32),contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(reg.read_official_index(),raw)
        self.assertIn("previous_gate=size_limit",out.getvalue())
        self.assertIn("status=200 encoding=identity length=33 limit=64",out.getvalue())
        self.assertEqual(reply.reads,[34]);self.assertEqual(opener.requests,[(reg.INDEX_URL,"identity")])
    def test_declared_cap_and_bad_length_refuse_before_body(self):
        self.failure(Reply(200,{"Content-Length":"65"},b"junk"),"REGISTRY_LENGTH_CAP",[])
        self.failure(Reply(200,{"Content-Length":"4, 5"},b"junk"),"REGISTRY_LENGTH_INVALID",[])
        self.failure(Reply(200,{"Content-Length":"-1"},b"junk"),"REGISTRY_LENGTH_INVALID",[])
    def test_unknown_length_uses_cap_plus_one(self):
        r=Reply(200,{},b"a"*65)
        self.failure(r,"REGISTRY_BODY_CAP",[65])
        r=Reply(200,{},b"{}")
        with patch.object(reg,"OPENER",Opener(r)),patch.object(reg,"MAX_INDEX",64),patch.object(reg,"MAX_WIRE",64),contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(reg.read_official_index(),b"{}")
        self.assertEqual(r.reads,[65]);self.assertIn("length=unknown",out.getvalue())
    def test_declared_length_mismatch(self):
        self.failure(Reply(200,{"Content-Length":"3"},b"{}"),"REGISTRY_LENGTH_MISMATCH",[4])
        self.failure(Reply(200,{"Content-Length":"2"},b"abc"),"REGISTRY_LENGTH_MISMATCH",[3])
    def test_wrong_status_and_encoding_not_read(self):
        self.failure(Reply(206,{"Content-Length":"2"},b"{}"),"REGISTRY_STATUS_NOT_200",[])
        self.failure(Reply(200,{"Content-Encoding":"br"},b"{}"),"REGISTRY_ENCODING_UNSUPPORTED",[])
        self.failure(Reply(200,{"Content-Encoding":"gzip, identity"},b"{}"),"REGISTRY_ENCODING_UNSUPPORTED",[])
    def test_gzip_bounded_identity_old_gate(self):
        raw=b'{"schema":1}';wire=gzip.compress(raw,mtime=0);r=Reply(200,{"Content-Encoding":"gzip","Content-Length":str(len(wire))},wire)
        with patch.object(reg,"OPENER",Opener(r)),patch.object(reg,"MAX_INDEX",64),patch.object(reg,"MAX_WIRE",64),contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(reg.read_official_index(),raw)
        self.assertIn("previous_gate=encoding_refused",out.getvalue())
        self.assertEqual(r.reads,[len(wire)+1])
    def test_gzip_bomb_incomplete_and_trailing_refused(self):
        wire=gzip.compress(b"x"*512,mtime=0)
        self.failure(Reply(200,{"Content-Encoding":"gzip"},wire),"REGISTRY_DECODED_CAP",[65])
        wire=gzip.compress(b"{}",mtime=0)
        self.failure(Reply(200,{"Content-Encoding":"gzip"},wire[:-2]),"REGISTRY_GZIP_TRAILING_OR_TRUNCATED",[65])
        self.failure(Reply(200,{"Content-Encoding":"gzip"},wire+b"x"),"REGISTRY_GZIP_TRAILING_OR_TRUNCATED",[65])
        self.failure(Reply(200,{"Content-Encoding":"gzip"},b"invalid"),"REGISTRY_GZIP_INVALID",[65])
    def test_exact_redirect_and_final_url(self):
        req=urllib.request.Request(reg.INDEX_URL)
        with self.assertRaises(reg.RegistryReadError) as cm:
            reg.ExactIndexRedirect().redirect_request(req,None,302,"",{}, "https://example.invalid/index.json")
        self.assertEqual(cm.exception.code,"REGISTRY_REDIRECT_REFUSED")
        self.failure(Reply(200,{},b"{}",url=reg.INDEX_URL+"?changed=1"),"REGISTRY_FINAL_URL_REFUSED",[])
    def test_http_error_no_raw_body(self):
        e=urllib.error.HTTPError(reg.INDEX_URL,403,"PRIVATE_TOKEN",{},io.BytesIO(b"private"))
        out=self.failure(e,"REGISTRY_HTTP_403")
        self.assertNotIn("PRIVATE_TOKEN",out)
    def test_incomplete_transport_body_safe_code(self):
        class Truncated(Reply):
            def read(self,n):self.reads.append(n);raise http.client.IncompleteRead(b"PRIVATE")
        self.failure(Truncated(200,{},b""),"REGISTRY_TRUNCATED_BODY",[65])
    def test_exact_published_asset_hosts_and_body(self):
        signed="https://release-assets.githubusercontent.com/example?signature=PRIVATE_TOKEN"
        r=Reply(200,{"Content-Length":"3"},b"ABC",url=signed)
        opener=Opener(r)
        with patch.object(reg,"ASSET_OPENER",opener),patch.object(reg,"JEI_ASSET_SIZE",3),contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(reg.read_fixed_asset(),b"ABC")
        self.assertEqual(opener.requests,[(reg.JEI_ASSET_URL,"identity")])
        self.assertEqual(r.reads,[4]);self.assertIn("final_host=github_asset",out.getvalue());self.assertNotIn("PRIVATE_TOKEN",out.getvalue())
        req=urllib.request.Request(reg.JEI_ASSET_URL)
        with self.assertRaises(reg.RegistryReadError) as cm:
            reg.AssetRedirect().redirect_request(req,None,302,"",{},"https://raw.githubusercontent.com/other/file")
        self.assertEqual(cm.exception.code,"ASSET_REDIRECT_REFUSED")
    def test_wrong_asset_declared_length_or_host_not_read(self):
        for r,code in [(Reply(200,{"Content-Length":"4"},b"ABCD",url=reg.JEI_ASSET_URL),"ASSET_LENGTH_HEADER"),(Reply(200,{},b"ABC",url="https://example.invalid/x"),"ASSET_FINAL_URL_REFUSED"),(Reply(200,{"Content-Encoding":"gzip"},b"AB",url=reg.JEI_ASSET_URL),"ASSET_ENCODING_REFUSED")]:
            with patch.object(reg,"ASSET_OPENER",Opener(r)),patch.object(reg,"JEI_ASSET_SIZE",3),contextlib.redirect_stdout(io.StringIO()):
                with self.assertRaises(reg.RegistryReadError) as cm:reg.read_fixed_asset()
                self.assertEqual(cm.exception.code,code)
            self.assertEqual(r.reads,[])
    def test_reports_only_bounded_values(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"private.log"
            p.write_text("https://example.test/PRIVATE_TOKEN\nREGISTRY_HTTP_METADATA status=200 encoding=identity length=8123456 limit=16777216\nREGISTRY_HTTP_METADATA status=200 encoding=evil/PRIVATE_TOKEN length=unknown limit=16777216\nREGISTRY_INDEX_BODY wire=8123456 decoded=8123456 sha256="+"f"*64+" previous_gate=size_limit\n")
            script=pathlib.Path(__file__).with_name("report.py")
            output=subprocess.check_output([sys.executable,str(script),"published-jei-pin",str(p),"0"],text=True)
            self.assertIn("length=8123456",output);self.assertIn("previous_gate=size_limit",output)
            self.assertNotIn("PRIVATE_TOKEN",output)
if __name__=="__main__":unittest.main(verbosity=2)

