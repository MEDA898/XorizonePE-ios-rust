#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -frontend -parse -swift-version 5 ios/*.swift
for test in ChatWindowTests ChatMotionTests; do
    swiftc -swift-version 5 ios/LauncherChatLayout.swift "tests/ios/$test.swift" -o "$tmp/$test"
    "$tmp/$test"
done
