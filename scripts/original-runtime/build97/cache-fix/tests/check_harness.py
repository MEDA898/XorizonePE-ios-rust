"""Verify packaged harness code equals the patched real engine, not substitutes."""
import pathlib, sys
stage=pathlib.Path(sys.argv[1]).resolve();here=pathlib.Path(__file__).parent
en=stage/'engine'/'crates'
assert (here/'harness/server_packs.rs').read_bytes()==(en/'horizon-client/src/server_packs.rs').read_bytes()
assert (here/'harness/server_packs/download.rs').read_bytes()==(en/'horizon-client/src/server_packs/download.rs').read_bytes()
assert (here/'harness/zip.rs').read_text()==(en/'horizon-client-render/src/zip.rs').read_text().split('#[cfg(test)]')[0]
p=(en/'horizon-client-render/src/packs.rs').read_text()
h=(here/'harness/lib.rs').read_text()
for n in ('parse_meta','server_metadata','validate_server_pack'):
 a=p.index('fn '+n+'(');b=p.index('\n}',a)+2
 assert p[a:b] in h,n
for n in ('hpe_diagnostics','hpe_external_url'):
 a=p.index('pub mod '+n+' {');b=p.index('\n}',a)+2
 assert p[a:b] in h,n
s=(stage/'ios/Host.swift').read_text();a=s.index('func hpeExternalWebTarget(');b=s.index('\n}',a)+2
assert s[a:b] in (here/'URLFixture.swift').read_text()
print("PASS exact harness production implementation and Swift native policy")
