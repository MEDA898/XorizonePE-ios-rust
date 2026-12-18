#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(mktemp -d)"
arch="$(uname -m)"
case "$arch" in arm64) sim=aarch64-apple-ios-sim;; x86_64) sim=x86_64-apple-ios;; *) exit 2;; esac
rustup target add "$sim" aarch64-apple-ios
cargo run --features compiler --bin precompile -- "$work/immutable.component.cwasm"
export HORIZON_PULLEY_COMPONENT="$work/immutable.component.cwasm"
IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo build --lib --target aarch64-apple-ios
IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo build --lib --target "$sim"
app="$work/Probe.app"
mkdir -p "$app"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleIdentifier</key><string>dev.horizonpe.runtimeprobe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>17.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
</dict></plist>
PLIST
cat > "$work/Probe.swift" <<'SWIFT'
import UIKit
@_silgen_name("horizon_pulley_probe") private func probe() -> Int32
@main final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
        didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey:Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = UIViewController()
        w.makeKeyAndVisible()
        window = w
        let actual = probe()
        try? String(actual).write(to:URL.documentsDirectory.appendingPathComponent("result.txt"),
                                  atomically:true,encoding:.utf8)
        return true
    }
}
SWIFT
xcrun --sdk iphonesimulator swiftc -parse-as-library -target "$arch-apple-ios17.0-simulator" \
    "$work/Probe.swift" "target/$sim/debug/libhorizon_ios_component_probe.a" -o "$app/Probe"
codesign --force --sign - "$app"
phone="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(x["udid"] for v in json.load(sys.stdin)["devices"].values() for x in v if x["name"].startswith("iPhone")))')"
xcrun simctl boot "$phone" || true
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$app"
xcrun simctl launch "$phone" dev.horizonpe.runtimeprobe
data="$(xcrun simctl get_app_container "$phone" dev.horizonpe.runtimeprobe data)"
for _ in {1..25}; do test ! -s "$data/Documents/result.txt" || break; sleep 1; done
result="$(cat "$data/Documents/result.txt")"
printf 'iOS Simulator Pulley component returned %s (expected 42)\n' "$result"
test "$result" = 42
