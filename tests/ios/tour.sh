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
anchor='.onChange(of:canTilt) { _, enabled in panorama.setActive(enabled) }'
assert s.count(anchor)==1
addition='''
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("horizonTour"))) { note in
            switch note.object as? String {
            case "resources": page = .resources
            case "profile": page = .profile
            case "controls": page = .controls
            case "catalog": page = .catalog
            case "settings": page = .settings
            case "snow": ambientStyle = .snow
            case "stardust": ambientStyle = .stardust
            case "off": ambientStyle = .off
            case "fireflies": ambientStyle = .fireflies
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
a='                HorizonPanel(title:item.rawValue'
assert s.count(a)==1
s=s.replace(a,'                ScrollViewReader { proxy in\n'+a)
a='                    case .catalog: Catalog()'
assert s.count(a)==1
s=s.replace(a,'                    case .catalog: Catalog(reviewScroll:proxy)')
a='''                    case .resources: EmptyView()
                    }
                }
            }'''
assert s.count(a)==1
s=s.replace(a,a.replace('                }\n            }','                }\n                }\n            }'))
p.write_text(s)
PY
python3 - "$scratch/Catalog.swift" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
a='struct Catalog:View {'
assert s.count(a)==1
s=s.replace(a,a+'\n    let reviewScroll: ScrollViewProxy\n    init(reviewScroll:ScrollViewProxy) { self.reviewScroll=reviewScroll }')
a='        .onAppear { installed=AddonStore.installed() }'
b='''        .task {
            let trace=URL.documentsDirectory.appendingPathComponent("horizon-tour-result.txt")
            let progress=URL.documentsDirectory.appendingPathComponent("horizon-tour-progress.txt")
            func stage(_ value:String) {
                try? value.write(to:progress,atomically:true,encoding:.utf8)
            }
            stage("catalog task entered")
            try? await Task.sleep(nanoseconds:1_000_000_000)
            func write(_ value:String) {
                try? value.write(to:trace,atomically:true,encoding:.utf8)
            }
            for _ in 0..<55 {
                if !fetching && (!entries.isEmpty || !status.isEmpty) { break }
                try? await Task.sleep(nanoseconds:1_000_000_000)
            }
            guard !Task.isCancelled, tab == .textures, query.isEmpty else {
                write("ERROR: texture view cancelled or no longer active")
                return
            }
            stage("initial page: " + String(entries.count) + " textures")
            if !status.isEmpty { write("ERROR: " + status); return }
            if entries.isEmpty {
                write(fetching ? "ERROR: live catalog timed out" : "EMPTY: no textures returned for 26.3")
                return
            }
            var shown=0
            var loadedOffsets=Set<Int>()
            while !Task.isCancelled {
                let page = Array(entries.dropFirst(shown))
                if let last=page.last {
                    withAnimation(.linear(duration:Double(page.count) * 0.21)) {
                        reviewScroll.scrollTo(last.id,anchor:.top)
                    }
                    try? await Task.sleep(nanoseconds:UInt64(page.count) * 220_000_000)
                    if Task.isCancelled { write("ERROR: scrolling task cancelled"); return }
                }
                shown += page.count
                stage("shown " + String(shown) + " textures; next offset " + String(nextOffset ?? -1))
                guard let offset=nextOffset else {
                    withAnimation(.easeInOut(duration:0.45)) { reviewScroll.scrollTo("horizon-textures-end",anchor:.bottom) }
                    try? await Task.sleep(nanoseconds:1_100_000_000)
                    write("PASS: live textures, empty query, reached end; " + String(shown) + " projects")
                    return
                }
                guard loadedOffsets.insert(offset).inserted,!page.isEmpty else {
                    write("ERROR: pagination stopped after " + String(shown) + " projects")
                    return
                }
                withAnimation(.easeInOut(duration:0.4)) { reviewScroll.scrollTo("horizon-textures-end",anchor:.bottom) }
                try? await Task.sleep(nanoseconds:650_000_000)
                await loadMore(offset,for:key)
                if !status.isEmpty { write("ERROR after " + String(shown) + " projects: " + status); return }
                try? await Task.sleep(nanoseconds:400_000_000)
            }
        }
        .onAppear { installed=AddonStore.installed() }'''
assert s.count(a)==1
s=s.replace(a,b)
a='        ForEach(entries) { item in entryCard(item) }'
assert s.count(a)==1
s=s.replace(a,'        ForEach(entries) { item in entryCard(item).id(item.id) }')
a='            }.buttonStyle(.bordered).disabled(pageLoading || fetching || working != nil)\n        }'
assert s.count(a)==1
s=s.replace(a,a+'\n        Color.clear.frame(height:1).id("horizon-textures-end")')
p.write_text(s)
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
            try? await Task.sleep(nanoseconds:3_000_000_000)
            try? "requested catalog sheet".write(to:folder.appendingPathComponent("horizon-tour-host.txt"),atomically:true,encoding:.utf8)
            NotificationCenter.default.post(name:Notification.Name("horizonTour"),object:"catalog")
        }
        return true
    }
}

@_cdecl("check_play")
public func checkPlay(_ index:Int32, _ landscape:Int32, _ player:UnsafePointer<CChar>, _ mode:Int32, _ invMode:Int32, _ showHUD:Int32) {
    // This review does not launch the game.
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
xcrun simctl io "$phone" recordVideo --codec=h264 --force simulator-tour/Horizon-PE-0222-live-textures.mp4 &
rec=$!
sleep 2
touch "$docs/horizon-tour-go.txt"
progress="$docs/horizon-tour-progress.txt"
host="$docs/horizon-tour-host.txt"
last=''
for _ in {1..155}; do
  test ! -s "$trace" || break
  current="$(cat "$host" "$progress" 2>/dev/null || true)"
  if [ "$current" != "$last" ]; then printf '%s\n' "$current"; last="$current"; fi
  sleep 1
done
sleep 4
kill -INT "$rec" 2>/dev/null || true
wait "$rec" || true
rec=''
test -s simulator-tour/Horizon-PE-0222-catalog-ios-simulator.mp4
if [ ! -s "$trace" ]; then
  printf 'ERROR: recording timed out. Last state: %s\n' "$last" > "$trace"
fi
cp "$trace" simulator-tour/
if [ -s "$progress" ]; then cp "$progress" simulator-tour/; fi
cat "$trace"
grep -Eq '^(PASS|EMPTY)' "$trace"
