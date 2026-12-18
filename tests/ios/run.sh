#!/bin/bash
# Exercise the real Swift host and Rust settings bridge. Only the game is simulated.
set -euo pipefail
scratch=$(mktemp -d)
app="$scratch/HorizonPE.app"
mkdir -p "$app"
cp ios/*.swift "$scratch/"
cp ios/Info.plist Artwork/*.png Assets.xcassets/AppIcon.appiconset/Icon.png "$app/"
plutil -replace CFBundleSupportedPlatforms.0 -string iPhoneSimulator "$app/Info.plist"
python3 experiments/horizon-original/make_assets.py "$app/LabResources"
python3 - "$scratch/App.swift" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
anchor='.onChange(of:canTilt) { _, enabled in panorama.setActive(enabled) }'
assert s.count(anchor)==1
addition = """
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("checkPlay"))) { _ in launch() }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("checkAmbient"))) { event in
            if let raw = event.object as? String, let style = AmbientStyle(rawValue:raw) {
                ambientStyle = style
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("checkPane"))) { event in
            switch event.object as? String {
            case "controls": page = .controls
            case "settings": page = .settings
            case "resources": page = .resources
            case "profile": page = .profile
            case "catalog": page = .catalog
            default: page = nil
            }
        }
"""
p.write_text(s.replace(anchor,anchor+addition))
PY
arch=$(uname -m)
triple="$arch-apple-ios17.0-simulator"
if [ "$arch" = arm64 ]; then target=aarch64-apple-ios-sim; else target=x86_64-apple-ios; fi
rustup target add "$target"
cargo build --locked --target "$target"
xcrun --sdk iphonesimulator clang -target "$triple" -c tests/ios/shim.c -o "$scratch/shim.o"
xcrun --sdk iphonesimulator swiftc -target "$triple" -swift-version 5 -D HORIZON_CATALOG_TEST -parse-as-library \
    "$scratch"/*.swift tests/ios/SimHost.swift "$scratch/shim.o" \
    "target/$target/debug/libhorizon_pe_bridge.a" -o "$app/HorizonPE"
codesign -s - --force "$app"
phone=$(xcrun simctl list devices available -j | python3 -c 'import json,sys
devices=json.load(sys.stdin)["devices"]
print(next(d["udid"] for os in reversed(sorted(devices)) if "iOS-" in os for d in devices[os] if d["name"].startswith("iPhone")))')
xcrun simctl boot "$phone"
trap 'xcrun simctl shutdown "$phone" || true' EXIT
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$app"
xcrun simctl launch "$phone" dev.horizonpe.ios
trace="$(xcrun simctl get_app_container "$phone" dev.horizonpe.ios data)/Documents/launcher-check.txt"
for _ in {1..60}; do
  if test -f "$trace" && grep -qE '^(PASS|FAIL)' "$trace"; then break; fi
  sleep 1
done
cat "$trace"
grep -q '^PASS' "$trace"
mkdir -p simulator-proof
for proof in Catalog-search.png Catalog-installed.png Catalog-removed.png Launcher.png Particles-off.png Particles-stardust.png Landscape-splash.png Controls.png Settings.png Resources.png Profile.png Catalog.png; do
  file="$(dirname "$trace")/$proof"
  test -s "$file"
  cp "$file" simulator-proof/
done
cp "$trace" simulator-proof/

