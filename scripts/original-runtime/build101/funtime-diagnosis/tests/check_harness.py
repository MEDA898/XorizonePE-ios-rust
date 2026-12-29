"""Validate the narrow harness against the actual staged source before testing."""
import pathlib,sys
stage=pathlib.Path(sys.argv[1]).resolve();here=pathlib.Path(__file__).parent
en=stage/'engine'/'crates'
for rel,src in (('server_packs.rs','horizon-client/src/server_packs.rs'),('server_packs/download.rs','horizon-client/src/server_packs/download.rs'),('zip.rs','horizon-client-render/src/zip.rs')):
 assert (here/'harness'/rel).read_bytes()==(en/src).read_bytes(),rel
p=(en/'horizon-client-render/src/packs.rs').read_text();h=(here/'harness/lib.rs').read_text()
for n in ('parse_meta','server_metadata','validate_server_pack'):
 a=p.index('fn '+n+'(');b=p.index('\n}',a)+2
 assert p[a:b] in h,n
for n in ('hpe_diagnostics','hpe_external_url'):
 a=p.index('pub mod '+n+' {');b=p.index('\n}',a)+2
 assert p[a:b] in h,n
print("PASS B97 actual modules and strict metadata/diagnostics exact")
