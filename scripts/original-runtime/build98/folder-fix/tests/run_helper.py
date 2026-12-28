import pathlib,sys,shutil,tempfile,subprocess
root=pathlib.Path(sys.argv[1]).resolve();directory=pathlib.Path(__file__).parent
with tempfile.TemporaryDirectory(prefix='hpe97-export-helper-') as td:
 d=pathlib.Path(td); src=d/'src';src.mkdir()
 (src/'lib.rs').write_text((root/'engine/crates/horizon-client/src/server_packs/files_export.rs').read_text()+(directory/'rust-tests.rs').read_text())
 shutil.copy2(directory/'test_pack.zip',src/'test_pack.zip')
 for n in ('Cargo.toml','Cargo.lock'):shutil.copy2(directory/('helper-'+n),d/n)
 host=next(line.split(': ',1)[1] for line in subprocess.check_output(['rustc','-Vv'],text=True).splitlines() if line.startswith('host: '))
 subprocess.run(['cargo','test','--locked','--target',host,'--lib'],cwd=d,check=True)
print('HPE_BUILD97_SERVER_PACK_FILES_SAFE_COPY_PASS')
