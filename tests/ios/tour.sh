#!/bin/bash
set -euo pipefail
scratch=$(mktemp -d)
app="$scratch/HorizonPE.app"
mkdir -p "$app" simulator-tour
cp ios/*.swift "$scratch/"
cp ios/Info.plist Artwork/*.png Assets.xcassets/AppIcon.appiconset/Icon.png "$app/"
plutil -replace CFBundleSupportedPlatforms.0 -string iPhoneSimulator "$app/Info.plist"
python3 experiments/horizon-original/make_assets.py "$app/LabResources"
python3 - "$scratch/App.swift" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
anchor='.onAppear {refresh()}'
assert s.count(anchor)==1
addition='''
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("horizonTour"))) { note in
            switch note.object as? String {
            case "resources": page = .resources
            case "profile": page = .profile
            case "controls": page = .controls
            case "catalog": page = .catalog
            case "settings": page = .settings
            case "promotion": fast.toggle()
            case "two-taps": inventoryMode = 1
            case "cursor": inventoryMode = 2
            case "pad": inventoryMode = 3
            case "hud": showTouchHUD.toggle()
            case "close": page = nil
            case "play": launch()
            default: break
            }
        }
'''
s=s.replace(anchor,anchor+addition)
a=s.index("    private func home(")
b=s.index("\n    private ",a+10)
home=s[a:b].replace("ScrollView {","ScrollViewReader { proxy in\n        ScrollView {",1).replace("ReleaseNotesCard()",'ReleaseNotesCard().id("tour-release")',1)
n=home.rfind("\n    }")
home=home[:n]+'''
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("horizonTour"))) { note in
            if (note.object as? String) == "release" {
                withAnimation { proxy.scrollTo("tour-release",anchor:.bottom) }
            }
        }
        }
'''+home[n:]
p.write_text(s[:a]+home+s[b:])
PY
cat > "$scratch/TourHost.swift" <<'SWIFT'
import UIKit
import SwiftUI

@main
final class TourHost: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey:Any]?) -> Bool {
        let folder = URL.documentsDirectory
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try! "renderDistance:18\nsimulationDistance:12\nmaxFps:90\n".write(
            to: folder.appendingPathComponent("options.txt"), atomically:true, encoding:.utf8)
        presentHorizon()
        Task { @MainActor in
            try? "ready".write(to:folder.appendingPathComponent("horizon-tour-ready.txt"),atomically:true,encoding:.utf8)
            for _ in 0..<90 {
                if FileManager.default.fileExists(atPath:folder.appendingPathComponent("horizon-tour-go.txt").path) { break }
                try? await Task.sleep(nanoseconds:1_000_000_000)
            }
            try? await Task.sleep(nanoseconds:2_000_000_000)
            let steps: [(String, UInt64)] = [
                ("release", 3), ("resources", 3), ("close", 1), ("profile", 3), ("close", 1),
                ("controls", 3), ("two-taps", 2), ("cursor", 2), ("pad", 2), ("hud", 2),
                ("close", 1), ("catalog", 3), ("close", 1),
                ("settings", 3), ("promotion", 2), ("close", 1), ("play", 1)
            ]
            for (command, seconds) in steps {
                NotificationCenter.default.post(name:Notification.Name("horizonTour"),object:command)
                try? await Task.sleep(nanoseconds:seconds*1_000_000_000)
            }
        }
        return true
    }
}

@_cdecl("check_play")
public func checkPlay(_ index:Int32, _ landscape:Int32, _ player:UnsafePointer<CChar>, _ mode:Int32, _ invMode:Int32, _ showHUD:Int32) {
    DispatchQueue.main.async {
        let docs=URL.documentsDirectory
        let opts=(try? String(contentsOf:docs.appendingPathComponent("options.txt"),encoding:.utf8)) ?? ""
        let untouched=opts=="renderDistance:18\nsimulationDistance:12\nmaxFps:90\n"
        let text = "Тест лаунчера в iOS Simulator, движок не запущен\n"
                + (untouched ? "Настройки игры после «Играть»: 18 / 12 чанков, 90 FPS — без изменений." :
                   "Ошибка: запуск из лаунчера изменил параметры графики.")
        text.withCString { loadingLog($0) }
        try? (untouched && invMode == 3 && showHUD == 0 ? "PASS" : "FAIL").write(to:docs.appendingPathComponent("horizon-tour-result.txt"), atomically:true, encoding:.utf8)
    }
}
SWIFT
arch=$(uname -m)
triple="$arch-apple-ios17.0-simulator"
if [ "$arch" = arm64 ]; then target=aarch64-apple-ios-sim; else target=x86_64-apple-ios; fi
rustup target add "$target"
cargo build --locked --target "$target"
xcrun --sdk iphonesimulator clang -target "$triple" -c tests/ios/shim.c -o "$scratch/shim.o"
xcrun --sdk iphonesimulator swiftc -target "$triple" -swift-version 5 -parse-as-library     "$scratch"/*.swift "$scratch/shim.o" "target/$target/debug/libhorizon_pe_bridge.a" -o "$app/HorizonPE"
codesign -s - --force "$app"
phone=$(xcrun simctl list devices available -j | python3 -c 'import json,sys
d=json.load(sys.stdin)["devices"];print(next(x["udid"] for os in reversed(sorted(d)) if "iOS-" in os for x in d[os] if x["name"].startswith("iPhone")))')
xcrun simctl boot "$phone"
rec=''
cleanup() {
  if [ -n "$rec" ]; then kill -INT "$rec" 2>/dev/null || true; wait "$rec" || true; fi
  xcrun simctl shutdown "$phone" || true
}
trap cleanup EXIT
xcrun simctl bootstatus "$phone" -b
xcrun simctl status_bar "$phone" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState unplugged --batteryLevel 100 || true
xcrun simctl install "$phone" "$app"
xcrun simctl launch "$phone" dev.horizonpe.ios
docs="$(xcrun simctl get_app_container "$phone" dev.horizonpe.ios data)/Documents"
trace="$docs/horizon-tour-result.txt"
for _ in {1..75}; do test ! -s "$docs/horizon-tour-ready.txt" || break; sleep 1; done
test -s "$docs/horizon-tour-ready.txt"
xcrun simctl io "$phone" recordVideo --codec=h264 --force simulator-tour/Horizon-PE-0210-launcher-ios-simulator.mp4 &
rec=$!
sleep 2
touch "$docs/horizon-tour-go.txt"
for _ in {1..65}; do test ! -s "$trace" || break; sleep 1; done
sleep 4
kill -INT "$rec" 2>/dev/null || true
wait "$rec" || true
rec=''
test -s simulator-tour/Horizon-PE-0210-launcher-ios-simulator.mp4
test -s "$trace"
cp "$trace" simulator-tour/
cat "$trace"
grep -q '^PASS' "$trace"
