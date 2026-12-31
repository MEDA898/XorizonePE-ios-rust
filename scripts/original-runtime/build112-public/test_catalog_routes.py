"""Compile the actual B112 route-normalizing and in-refresh-dedup Rust code.
Uses the pinned verifier's public constant; not a network/TLS/signature test.
The production iOS cargo check still compiles the full real registry module.
"""
import pathlib,subprocess,sys,tempfile
s=(pathlib.Path(sys.argv[1])/'crates/horizon-client/src/pe_registry_install.rs').read_text()
def span(a,b):
 assert s.count(a)==s.count(b)==1,(a,b)
 return s[s.index(a):s.index(b,s.index(a))]
roles=span('fn roles_file(','fn metadata_name(')
normalize=span('fn metadata_url(','// Every successful fresh registry')
slot=span('fn list_slot(','fn refresh_registry_metadata(')
checks=span('    #[test]\n    fn metadata_alias_only_for_official_signed_lists','    #[test]\n    fn fresh_registry_keeps_real_mirror_reply_and_never_reuses_error')
# dist::MAX_ENVELOPE = 4 << 20 at pinned release-sign aa3b2806...
code='mod dist{pub const MAX_ENVELOPE:usize=4<<20;}\n'+roles+normalize+slot+'#[cfg(test)] mod tests {use super::*;\n'+checks+'}\n'
with tempfile.TemporaryDirectory() as td:
 p=pathlib.Path(td)/'routes.rs';p.write_text(code);exe=p.with_suffix('')
 subprocess.run(['rustc','--edition=2024','--test',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe),'--test-threads=1'],check=True)
