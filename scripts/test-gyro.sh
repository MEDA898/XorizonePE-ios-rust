#!/usr/bin/env bash
# Exercise the production sensor callback and capture its output at the FFI boundary.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed -n -e '/^struct GyroTuning {/,/^}/p' -e '/^@MainActor final class MotionInput {/,/^}/p' ios/Host.swift > "$tmp/Motion.swift"
cat tests/ios/GyroTests.swift >> "$tmp/Motion.swift"
swiftc -swift-version 5 -parse-as-library "$tmp/Motion.swift" -o "$tmp/gyro"
"$tmp/gyro"
