#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
social=${1:-ios/LauncherChatSocial.swift}
lab=${2:-experiments/legacy-native}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Compile the actual Foundation-only callback declarations from the supplied
# 015 social source. No database or backend is needed.
python3 - "$social" "$tmp/Callbacks.swift" <<'PY'
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
start=source.index('enum ChatInviteKind:')
stop=source.index('struct ChatSocialPeer:',start)
text=source[start:stop]
assert 'class ChatSocialConnector' in text
Path(sys.argv[2]).write_text('import Foundation\n'+text)
PY
cargo build --manifest-path "$lab/Cargo.toml" --locked --release
extra=()
if [[ "$(uname)" == Linux ]]; then extra=(-Xlinker -ldl -Xlinker -lpthread -Xlinker -lm); fi
swiftc -swift-version 5 -D HPE_SOCIAL_015 -import-objc-header "$lab/ios/HorizonLegacyLab.h" \
    ios/TouchProfile.swift "$lab/ios/LabSession.swift" ios/HorizonInviteBridge.swift \
    "$tmp/Callbacks.swift" experiments/legacy-join/HorizonLabRoom.swift tests/ios/InviteBridgeTests.swift \
    "$lab/target/release/libhpe_legacy_lab.a" "${extra[@]}" -o "$tmp/invite"
"$tmp/invite"
