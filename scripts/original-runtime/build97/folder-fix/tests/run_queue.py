"""Run actual integrated queue fixture with simulated iOS layout, only loopback."""
import pathlib,sys,shutil,tempfile,os,subprocess
root=pathlib.Path(sys.argv[1]).resolve();directory=pathlib.Path(__file__).parent;cache=directory.parent.parent/'cache-fix'/'tests'
with tempfile.TemporaryDirectory(prefix='hpe97-export-') as td:
 d=pathlib.Path(td)
 shutil.copytree(cache/'harness',d/'harness')
 for n in ('server_packs.rs','server_packs/download.rs','server_packs/files_export.rs'):
  source=root/'engine/crates/horizon-client/src'/n
  dst=d/'harness'/n
  dst.write_text(source.read_text().replace('#[cfg(target_os = "ios")]','#[cfg(any(target_os = "ios", feature = "fixture_export"))]').replace('#[cfg(any(target_os = "ios", test))]','#[cfg(any(target_os = "ios", test, feature = "fixture_export"))]'))
 with (d/'harness/fixture.rs').open('a') as f:f.write((directory/'queue-entry.rs').read_text())
 for n in ('Cargo.toml','Cargo.lock'):shutil.copy2(directory/('queue-'+n),d/n)
 home=d/'queue-home';home.mkdir()
 env={**os.environ,'HOME':str(home),'CARGO_HOME':os.environ.get('CARGO_HOME',str(pathlib.Path.home()/'.cargo')),'RUSTUP_HOME':os.environ.get('RUSTUP_HOME',str(pathlib.Path.home()/'.rustup'))}
 host=next(line.split(': ',1)[1] for line in subprocess.check_output(['rustc','-Vv'],text=True).splitlines() if line.startswith('host: '))
 subprocess.run(['cargo','test','--locked','--target',host,'--features','fixture_export','--lib','actual_queue_exports_only_validated_files_never_reads_public_copy'],cwd=d,env=env,check=True)
print('HPE_BUILD97_SERVER_PACK_VALIDATED_FILES_QUEUE_PASS')
