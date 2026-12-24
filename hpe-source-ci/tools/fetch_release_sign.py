#!/usr/bin/env python3
"""Exact official public verification source, never fetch keys other than public verifier keys."""
from exact_fetch import read_bounded, verified_write
from pathlib import Path
p=Path(__file__).resolve().parents[1]/"world-lab"
dest=p/"release-sign-exact"
root="https://raw.githubusercontent.com/horizon-rust/horizon/aa3b2806e9b0b857774d1360fae760c90649a315/"
lines=(p/"release-sign-files.txt").read_text().splitlines()
original=lines[0].split()[-1]
# Preserve original manifests and code. The local Cargo.toml only expands
# workspace inheritance to avoid a whole engine checkout, never alters crypto.
verified_write(dest/"original-Cargo.toml",read_bounded(root+"crates/horizon-release-sign/Cargo.toml",131072),original)
import hashlib
for line in lines[1:]:
    sha,name=line.split()
    if name=="Cargo.toml":
        if hashlib.sha256((dest/name).read_bytes()).hexdigest()!=sha: raise ValueError("standalone manifest drift")
        continue
    url=root+"Cargo.toml" if name=="upstream-Cargo.toml" else root+"crates/horizon-release-sign/"+name
    verified_write(dest/name,read_bounded(url,4<<20),sha)
print("OFFICIAL_RELEASE_VERIFIER_PINNED")

