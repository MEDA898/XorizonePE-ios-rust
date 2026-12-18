#!/usr/bin/env bash
# Synthetic ZIPs only. Run on a Rust + Python 3 host; no game assets or device needed.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/src"
cp "$root/scripts/bridge/resource_zip.rs" "$tmp/src/"
cat >"$tmp/src/lib.rs" <<'EOF'
#![cfg(test)]
mod resource_zip;
EOF
cat >"$tmp/Cargo.toml" <<'EOF'
[package]
name = "horizon-resource-zip-tests"
version = "0.1.0"
edition = "2024"
[dependencies]
serde_json = "1"
zip = { version = "=9.1.3", default-features = false, features = ["deflate"] }
EOF
cargo test --manifest-path "$tmp/Cargo.toml"
