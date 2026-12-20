#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export IPHONEOS_DEPLOYMENT_TARGET=17.0
cargo build --locked --release --target aarch64-apple-ios
if ! command -v xcrun >/dev/null; then
    echo 'Rust archive built. Apple SDK checks require Xcode.' >&2
    exit 2
fi
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos swiftc -parse-as-library -module-name HorizonLegacyLab -swift-version 5 \
    -target arm64-apple-ios17.0 -sdk "$sdk" -D HPE_LEGACY_LAB_APP -typecheck \
    -import-objc-header ios/HorizonLegacyLab.h ../../ios/TouchProfile.swift ios/*.swift
