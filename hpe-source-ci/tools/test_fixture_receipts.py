#!/usr/bin/env python3
"""Offline synthetic protocol/source gates only. No real JEI bytes fetched,
no fake package executed, no compiler or network required."""
import contextlib
import hashlib
import io
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest
import zipfile
from unittest.mock import patch
import fixture_receipt as fixture
import fetch_jei as jei

ROOT=pathlib.Path(__file__).resolve().parents[1]
TEMPLATE=(ROOT/"guest-template"/"horizon-mod.toml").read_bytes()
RLIB="a"*128
def uleb(n):
    b=bytearray()
    while n>127:b.append((n&127)|128);n>>=7
    b.append(n);return bytes(b)
def custom(name,data):
    name=name.encode();body=uleb(len(name))+name+data
    return bytes([0])+uleb(len(body))+body
def build_identity(**changes):
    return {"compiler":fixture.TOOLCHAIN,"target":"wasm32-unknown-unknown","flags":fixture.FLAGS,"rlib":RLIB,"dependency_rlibs":{},"profile":"horizon-wasm","member_visibility":"protected","codegen_units":1,"panic":"abort",**changes}
def module_fixture(**changes):
    compiled=fixture.HEADER+custom("synthetic.marker",b"unit test only")
    return compiled,compiled+custom("horizon.build",json.dumps(build_identity(**changes)).encode())
def pack(module,alter_manifest=None,extra=None,*,mode="large",source_changes=None,omit=None):
    text=TEMPLATE.decode()
    old="e35481ea902a2cf1bd5eaf6b7a6460fa3015dcf2a35449cc2fea15660dc28920eab54c373072d5dc5629caf709a06ae85b387a4ff0dfdc33d565882b51f3ad42"
    assert text.count(old)==1
    text=text.replace(old,hashlib.sha512(module).hexdigest())
    if alter_manifest:text=alter_manifest(text)
    buf=io.BytesIO()
    with zipfile.ZipFile(buf,"w") as z:
        members={"horizon-mod.toml":text,"mod.wasm":module,
                 "Cargo.toml":(ROOT/"guest-template"/"Cargo.toml").read_bytes(),
                 "Cargo.lock":(ROOT/"guest-template"/"guest-lock"/"Cargo.lock").read_bytes(),
                 "src/lib.rs":(ROOT/"world-lab"/fixture.FIXTURES[mode][0]).read_bytes()}
        members.update(source_changes or {})
        for name,body in members.items():
            if name!=omit:z.writestr(name,body)
        if extra:z.writestr(extra,b"unexpected")
    return buf.getvalue()
def receipt(body,mode="large"):
    mf,wasm=fixture.package_contents(body,TEMPLATE,mode)
    return {"mode":mode,"source_sha256":fixture.FIXTURES[mode][1],"package_sha256":fixture.digest(body),"manifest_sha256":fixture.digest(mf),"wasm_sha512":fixture.digest(wasm,"sha512"),"compiled_sha256":"a"*64,"rlib_sha512":RLIB,"sdk":fixture.SDK,"toolchain":fixture.TOOLCHAIN,"std_sha256":fixture.STD,"cargo_sha256":fixture.CARGO,"template_sha256":fixture.TEMPLATE,"lock_sha256":fixture.LOCK,"tool_binary_sha256":"b"*64}
def index():
    return {"schema":1,"revoked":[],"projects":[{"id":"jei_horizon","kind":"mod","source":"https://github.com/redere1234/jei-horizon","versions":[{"version":"0.4.9","api":"0.2","game":"26.3","file":{"name":jei.JEI_NAME,"url":jei.JEI_URL,"size":jei.JEI_SIZE,"sha256":jei.JEI_SHA}}]}]}
def index_bytes(reg):return json.dumps(reg).encode()
class ReceiptTests(unittest.TestCase):
    def refusal(self,code,func,*args):
        with self.assertRaises((fixture.Refusal,jei.Refusal)) as cm:func(*args)
        self.assertEqual(cm.exception.code,code)
    def test_exact_prior_source_template_and_locks(self):
        for mode,(source,sha,_,_,_) in fixture.FIXTURES.items():
            self.assertEqual(fixture.file_digest(ROOT/"world-lab"/source),sha)
        self.assertEqual(fixture.file_digest(ROOT/"guest-template"/"horizon-mod.toml"),fixture.TEMPLATE)
        self.assertEqual(fixture.file_digest(ROOT/"guest-template"/"Cargo.toml"),fixture.CARGO)
        for name in ("Cargo.lock","group-Cargo.lock"):
            self.assertEqual(fixture.file_digest(ROOT/"guest-template"/"guest-lock"/name),fixture.LOCK)
    def test_valid_synthetic_wasm_build_section_and_package(self):
        compiled,module=module_fixture()
        fixture.check_build_section(module,compiled,RLIB)
        body=pack(module);mf,wasm=fixture.package_contents(body,TEMPLATE,"large")
        self.assertIn(b"hpe_registry_probe",mf);self.assertEqual(wasm,module)
        fixture.verify_against_receipt(body,TEMPLATE,receipt(body),"large")
    def test_wasm_identity_mismatch_refused(self):
        for change in ({"compiler":"wrong"},{"rlib":"b"*128},{"target":"x86_64"},{"codegen_units":3},{"flags":"other"},{"dependency_rlibs":{"unknown":"f"*128}}):
            compiled,module=module_fixture(**change)
            with self.subTest(change=change):
                self.refusal("WASM_BUILD_IDENTITY",fixture.check_build_section,module,compiled,RLIB)
    def test_raw_artifact_and_appended_section_required(self):
        compiled,module=module_fixture()
        self.refusal("WASM_ARTIFACT_MISMATCH",fixture.check_build_section,module,fixture.HEADER+b"x",RLIB)
        self.refusal("WASM_BUILD_SECTION_COUNT",fixture.check_build_section,module+custom("extra",b"x"),compiled,RLIB)
        self.refusal("WASM_BUILD_SECTION_NAME",fixture.check_build_section,compiled+custom("other",b"x"),compiled,RLIB)
    def test_package_identity_and_entry_set_strict(self):
        _,module=module_fixture()
        for change in (lambda s:s.replace('id = "hpe_registry_probe"','id = "jei_horizon"'),lambda s:s.replace('side = "client"','side = "both"'),lambda s:s.replace('capabilities = ["registries"]','capabilities = []')):
            self.refusal("FIXTURE_MANIFEST_FIELDS",fixture.package_contents,pack(module,change),TEMPLATE,"large")
        self.refusal("FIXTURE_ENTRY_SET",fixture.package_contents,pack(module,extra="assets/unknown.txt"),TEMPLATE,"large")
        self.refusal("FIXTURE_MANIFEST_WASM",fixture.package_contents,pack(module,lambda s:s.replace(hashlib.sha512(module).hexdigest(),"b"*128)),TEMPLATE,"large")
    def test_exact_five_source_bearing_entries_all_modes(self):
        _,module=module_fixture()
        for mode in fixture.FIXTURES:
            body=pack(module,mode=mode)
            with self.subTest(mode=mode),contextlib.redirect_stdout(io.StringIO()) as out:
                fixture.package_contents(body,TEMPLATE,mode,diagnose=True)
                self.assertEqual(out.getvalue().strip(),"FIXTURE_ENTRY_SUMMARY count=5 manifest=1 wasm=1 cargo=1 lock=1 source=1 other=0")
    def test_missing_duplicate_unexpected_package_entries_refused(self):
        import warnings
        _,module=module_fixture()
        for name in fixture.FIXTURE_ENTRIES:
            self.refusal("FIXTURE_ENTRY_SET",fixture.package_contents,pack(module,omit=name),TEMPLATE,"large")
        with warnings.catch_warnings():
            warnings.simplefilter("ignore",UserWarning)
            self.refusal("FIXTURE_ENTRY_SET",fixture.package_contents,pack(module,extra="src/lib.rs"),TEMPLATE,"large")
        for extra in ("../src/lib.rs","layouts.json","src/extra.rs","unknown/PRIVATE_TOKEN"):
            with contextlib.redirect_stdout(io.StringIO()) as out:
                with self.assertRaises(fixture.Refusal) as cm:
                    fixture.package_contents(pack(module,extra=extra),TEMPLATE,"large",diagnose=True)
                self.assertEqual(cm.exception.code,"FIXTURE_ENTRY_SET")
                self.assertEqual(out.getvalue().strip(),"FIXTURE_ENTRY_SUMMARY count=6 manifest=1 wasm=1 cargo=1 lock=1 source=1 other=1")
    def test_each_packaged_source_pin_required(self):
        _,module=module_fixture()
        for name in ("Cargo.toml","Cargo.lock","src/lib.rs"):
            self.refusal("FIXTURE_PACKAGED_SOURCE_SHA",fixture.package_contents,pack(module,source_changes={name:b"tampered"}),TEMPLATE,"large")
        for mismatched in ("small","screen"):
            self.refusal("FIXTURE_PACKAGED_SOURCE_SHA",fixture.package_contents,pack(module,mode=mismatched),TEMPLATE,"large")
        self.refusal("FIXTURE_SOURCE_BOUND",fixture.package_contents,pack(module,source_changes={"src/lib.rs":b"x"*((128<<10)+1)}),TEMPLATE,"large")
    def test_repeat_archive_bytes_only_and_receipt_tampering(self):
        _,module=module_fixture();body=pack(module);r=receipt(body)
        self.assertTrue(fixture.compare_receipts(r,r,"large"))
        self.assertFalse(fixture.compare_receipts(r,{**r,"package_sha256":"c"*64},"large"))
        self.refusal("REPEAT_BUILD_MEMBERS",fixture.compare_receipts,r,{**r,"wasm_sha512":"e"*128},"large")
        self.refusal("RECEIPT_IDENTITY",fixture.compare_receipts,r,{**r,"source_sha256":"e"*64},"large")
        self.refusal("RECEIPT_PACKAGE",fixture.verify_against_receipt,body,TEMPLATE,{**r,"package_sha256":"c"*64},"large")
        self.refusal("RECEIPT_PACKAGE",fixture.verify_against_receipt,body,TEMPLATE,{**r,"wasm_sha512":"c"*128},"large")
    def test_compile_pin_file_only_contains_verified_local_digests(self):
        # A purely synthetic unit test of the final receipt-to-compile-pin
        # handoff. The real runner separately verifies exact source, SDK and
        # official artifacts before receipts are issued.
        with tempfile.TemporaryDirectory() as tmp:
            root=pathlib.Path(tmp)
            (root/"guest-template").mkdir()
            (root/"guest-template"/"horizon-mod.toml").write_bytes(TEMPLATE)
            (root/"recipe-lab"/"src").mkdir(parents=True)
            receipts=root/"world-lab"/"verified-fixture-receipts";receipts.mkdir(parents=True)
            expected={}
            for mode,(_,_,filename,_,constant) in fixture.FIXTURES.items():
                _,module=module_fixture()
                body=pack(module,mode=mode)
                (root/"world-lab"/filename).write_bytes(body)
                r=receipt(body,mode)
                for which in ("first","final"):
                    (receipts/f"{mode}-{which}.json").write_text(json.dumps(r))
                expected[filename]=r["package_sha256"]
            with patch.object(fixture,"verify_source"),contextlib.redirect_stdout(io.StringIO()):
                fixture.generate(root)
            pins=(root/"recipe-lab"/"src"/"local_fixture_pins.generated.rs").read_text()
            sums=(root/"world-lab"/"verified-local-fixtures.sha256").read_text()
            for mode,(_,_,filename,old,constant) in fixture.FIXTURES.items():
                self.assertIn(f'pub const {constant}: &str = "{expected[filename]}";',pins)
                self.assertIn(expected[filename]+"  "+filename,sums)
                self.assertNotIn(old,pins)
            self.assertNotIn(jei.JEI_SHA,pins)
    def test_changed_local_artifact_refused_before_any_compiled_pin(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=pathlib.Path(tmp)
            (root/"guest-template").mkdir()
            (root/"guest-template"/"horizon-mod.toml").write_bytes(TEMPLATE)
            (root/"recipe-lab"/"src").mkdir(parents=True)
            receipts=root/"world-lab"/"verified-fixture-receipts";receipts.mkdir(parents=True)
            _,module=module_fixture();body=pack(module);r=receipt(body,"large")
            for which in ("first","final"):(receipts/f"large-{which}.json").write_text(json.dumps(r))
            # Appending trailing ZIP bytes keeps member hashes valid but
            # changes the full artifact digest: the final pin MUST refuse.
            (root/"world-lab"/"fixture.hmod").write_bytes(body+b"tampered")
            with patch.object(fixture,"verify_source"):
                self.refusal("RECEIPT_PACKAGE",fixture.generate,root)
            self.assertFalse((root/"recipe-lab"/"src"/"local_fixture_pins.generated.rs").exists())
    def test_exact_official_registry_mirror_accepted(self):
        self.assertEqual(jei.official_registry_pin(index_bytes(index()))["projects"][0]["id"],"jei_horizon")
    def test_author_or_unknown_mirror_not_accepted(self):
        for url in ("https://github.com/redere1234/jei-horizon/releases/download/v0.4.9/jei.hmod",jei.JEI_URL+"?other=1",jei.JEI_URL.replace("0.4.9/","0.4.8/"),"https://github.com/horizon-rust/horizon-mods/releases/download/else/"+jei.JEI_NAME):
            reg=index();reg["projects"][0]["versions"][0]["file"]["url"]=url
            with self.subTest(url=url):self.refusal("PUBLISHED_URL",jei.official_registry_pin,index_bytes(reg))
    def test_published_hash_size_version_api_and_revocation_strict(self):
        for key,value,code in (("sha256","f"*64,"PUBLISHED_HASH_CHANGED"),("size",jei.JEI_SIZE+1,"PUBLISHED_SIZE"),("name","other.hmod","PUBLISHED_URL")):
            reg=index();reg["projects"][0]["versions"][0]["file"][key]=value
            self.refusal(code,jei.official_registry_pin,index_bytes(reg))
        reg=index();reg["projects"][0]["versions"][0]["api"]="0.1"
        self.refusal("VERSION_API_GAME",jei.official_registry_pin,index_bytes(reg))
        reg=index();reg["projects"][0]["versions"][0]["version"]="0.4.8"
        self.refusal("VERSION_MISSING_OR_DUPLICATE",jei.official_registry_pin,index_bytes(reg))
        reg=index();reg["revoked"]=[{"id":"jei_horizon","sha256":jei.JEI_SHA,"reason":"test only"}]
        self.refusal("PUBLISHED_REVOKED",jei.official_registry_pin,index_bytes(reg))
    def test_signature_pair_and_unreviewed_signature_refused(self):
        reg=index();reg["projects"][0]["key"]="synthetic"
        self.refusal("PUBLISHED_SIGNATURE_PAIR",jei.official_registry_pin,index_bytes(reg))
        reg=index();reg["projects"][0]["versions"][0]["file"]["signature"]="synthetic"
        self.refusal("PUBLISHED_SIGNATURE_PAIR",jei.official_registry_pin,index_bytes(reg))
        reg["projects"][0]["key"]="synthetic"
        self.refusal("PUBLISHED_SIGNATURE_CHANGED",jei.official_registry_pin,index_bytes(reg))
    def test_fake_or_wrong_published_package_not_accepted(self):
        # No emulation of a trusted hash. Wrong bytes fail before ZIP decode.
        self.refusal("PACKAGE_SIZE",jei.verify_published_package,b"not a mod")
        self.refusal("PACKAGE_SHA",jei.verify_published_package,bytes(jei.JEI_SIZE))
    def test_safe_report_only(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"private.log"
            p.write_text("https://example.test/PRIVATE_TOKEN\nJEI_PREFLIGHT_FAILED code=PUBLISHED_URL phase=registry\nJEI_PREFLIGHT_FAILED code=PRIVATE/TOKEN phase=registry\n")
            s=subprocess.check_output([sys.executable,str(ROOT/"tools"/"report.py"),"published-jei-pin",str(p),"1"],text=True)
            self.assertIn("code=PUBLISHED_URL phase=registry",s);self.assertNotIn("PRIVATE_TOKEN",s);self.assertNotIn("PRIVATE/TOKEN",s)
            p.write_text("FIXTURE_FAILED mode=large phase=build code=GROUP_LOCK\nFIXTURE_FAILED mode=/private/PERSONAL phase=build code=GROUP_LOCK\nFIXTURE_ENTRY_SUMMARY count=5 manifest=1 wasm=1 cargo=1 lock=1 source=1 other=0\nFIXTURE_ENTRY_SUMMARY count=5 manifest=1 wasm=1 cargo=1 lock=1 source=1 other=PRIVATE_TOKEN\n")
            s=subprocess.check_output([sys.executable,str(ROOT/"tools"/"report.py"),"fixture-large",str(p),"1"],text=True)
            self.assertIn("FIXTURE_FAILED mode=large phase=build code=GROUP_LOCK",s);self.assertNotIn("PERSONAL",s);self.assertNotIn("PRIVATE_TOKEN",s);self.assertIn("FIXTURE_ENTRY_SUMMARY count=5 manifest=1 wasm=1 cargo=1 lock=1 source=1 other=0",s)
if __name__=="__main__":unittest.main(verbosity=2)

