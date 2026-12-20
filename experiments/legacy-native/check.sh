#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cargo test --locked
cargo build --locked --release
swiftc -frontend -parse -swift-version 5 ios/*.swift
extra=()
if [[ "$(uname)" == Linux ]]; then extra=(-Xlinker -ldl -Xlinker -lpthread -Xlinker -lm); fi
swiftc -swift-version 5 -import-objc-header ios/HorizonLegacyLab.h \
  ../../ios/TouchProfile.swift ios/LabSession.swift tests/LabEntryTests.swift \
  target/release/libhpe_legacy_lab.a "${extra[@]}" -o "$tmp/entry"
"$tmp/entry"
