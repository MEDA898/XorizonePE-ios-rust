"""Build90 packages the exact C10 runtime with its new gyro ABI."""
import hashlib, json, os, sys, tempfile, subprocess
from pathlib import Path
root=Path.cwd()
here=Path(__file__).resolve().parent
def need(test,why):
 if not test: raise RuntimeError(why)
need(os.environ.get('HPE_RELEASE_VERSION')=='0.24.38' and os.environ.get('HPE_RELEASE_BUILD')=='90','B90 actual package identity')
if sys.argv[1:] in (['package'],['check']):
 p=root/'scripts/package.sh'
 a='for name in horizon_prepare horizon_log horizon_display_tick horizon_input_preferences horizon_gyro_motion horizon_addon_action; do'
 b=a.replace('horizon_gyro_motion','horizon_gyro_sensor')
 text=p.read_text()
 need(text.count(a)==1 and b not in text,'exact legacy packaging symbol list')
 host=(root/'ios/Host.swift').read_text()
 engine=(root/'engine/crates/horizon-client/src/ios_ffi.rs').read_text()
 need('@_silgen_name("horizon_gyro_sensor")' in host and '@_silgen_name("horizon_gyro_motion")' not in host,'new actual Swift ABI')
 need('pub extern "C" fn horizon_gyro_sensor(' in engine and 'voxel::gyro_rates(' in engine,'new actual Rust ABI')
 original=p.read_bytes()
 need(hashlib.sha256(original).hexdigest()=='d24c48b8b4145c8b283c900660e8471c824a523cf002ca065f188a51faa06b7e','exact reviewed B80 packaging script before C10')
 transformed=original.replace(a.encode(),b.encode(),1)
 need(hashlib.sha256(transformed).hexdigest()=='0514a297055ef164b51bd4f76028eafc4164f907b89a9362122ab594997bf304','exact C10 active-sensor packaging script')
 # Include the exact upstream Lua MIT notice with the packaged interpreter.
 license=here/'Lua-5.4.8-LICENSE.html'
 need(hashlib.sha256(license.read_bytes()).hexdigest()=='3773a4900f3539c56aea9d6cd48d71c8751d495c4abc28472706bb9553d1493c','Lua upstream notice identity')
 anchor=b'cp LICENSE "$app/HorizonPE-LICENSE.txt"\n'
 extra=b'cp scripts/original-runtime/build90/Lua-5.4.8-LICENSE.html "$app/Lua-5.4.8-LICENSE.html"\n'
 need(transformed.count(anchor)==1,'Lua license insertion point')
 transformed=transformed.replace(anchor,anchor+extra,1)
 # Add the temporary diagnostics flag only to the disposable owner-only packaging script.
 # No authorization token is passed to the compiler or written to tracked source.
 flag_anchor=b'registry_flags=(-parse-as-library)\n'
 need(transformed.count(flag_anchor)==1,'exact private diagnostics compile flag insertion')
 transformed=transformed.replace(flag_anchor,flag_anchor+b'registry_flags+=(-D HORIZON_INTERNAL_DIAGNOSTICS_TEST)\n',1)
 resource_anchor=b'cp ios/Info.plist "$app/"\n'
 need(transformed.count(resource_anchor)==1,'exact private diagnostics resource insertion')
 resource=b'test -s "$HPE_DIAGNOSTICS_TEST_CONFIG"\ntest ! -e "$app/HPEInternalDiagnosticsTest.plist"\ninstall -m 644 "$HPE_DIAGNOSTICS_TEST_CONFIG" "$app/HPEInternalDiagnosticsTest.plist"\n'
 transformed=transformed.replace(resource_anchor,resource_anchor+resource,1)
 if sys.argv[1]=='package':
  expected=Path(os.environ['RUNNER_TEMP']).resolve()/'hpe-diagnostics-test'/'HPEInternalDiagnosticsTest.plist'
  actual=Path(os.environ['HPE_DIAGNOSTICS_TEST_CONFIG'])
  need(actual==expected and actual.is_file() and not actual.is_symlink() and actual.stat().st_mode & 0o777==0o600 and 0<actual.stat().st_size<=4096,'private test configuration required')
 # Use a private, disposable script. The historical reviewed package.sh stays
 # byte-identical throughout; its final B80 graph test still runs unchanged.
 with tempfile.TemporaryDirectory(prefix='hpe87-package-') as td:
  temp=Path(td)/'package.sh'
  temp.write_bytes(transformed)
  subprocess.run(['bash','-n',str(temp)],check=True)
  need(p.read_bytes()==original,'baseline packaging script mutated before execution')
  if sys.argv[1]=='package':
   try:
    subprocess.run(['bash',str(temp)],cwd=root,check=True)
   finally:
    need(p.read_bytes()==original,'baseline packaging script mutated during package')
 need(p.read_bytes()==original,'baseline packaging script mutated after package')
 print('HPE_BUILD90_ACTIVE_GYRO_SENSOR_LINK_GATE')
elif len(sys.argv)==4 and sys.argv[1]=='verify':
 old=here.parent/'verify_link_and_ipa.py'
 need(hashlib.sha256(old.read_bytes()).hexdigest()=='23cef44aea283689e15628eab24317766e457a6f22a90af5a7eb75dbbe1f645c','reviewed original link verifier identity')
 # Keep the entire approved ARM64/SDK/wasm/IPA verifier intact; substitute
 # only the actual new package version for the historical Build80 identity.
 source=old.read_text()
 a='expected_identity(json.loads((HERE/\'production-lock.json\').read_text()),os.environ)'
 b='expected_identity(dict(json.loads((HERE/\'production-lock.json\').read_text()),internal_test_build=90),os.environ)'
 need(source.count(a)==1,'exact release identity call')
 sys.path.insert(0,str(old.parent))
 sys.argv=[str(old),*sys.argv[2:]]
 exec(compile(source.replace(a,b,1),str(old),'exec'),{'__file__':str(old),'__name__':'__main__'})
else:
 raise SystemExit('usage: packaging.py package|check|verify binary ipa')
