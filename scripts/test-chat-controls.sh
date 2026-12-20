#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -frontend -parse -swift-version 5 ios/*.swift
swiftc -swift-version 5 ios/LauncherChatLayout.swift tests/ios/ChatWindowTests.swift -o "$tmp/window"
"$tmp/window"
python3 scripts/check_chat_google_callback.py
python3 scripts/check_chat_model.py
