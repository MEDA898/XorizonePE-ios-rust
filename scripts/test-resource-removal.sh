#!/usr/bin/env bash
# Synthetic documents only; this never opens a simulator or physical device.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/main.swift" <<'SWIFT'
import Foundation

let fm = FileManager.default
let documents = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try fm.createDirectory(at:documents,withIntermediateDirectories:true)
let manifest = Data(#"{"schema":7,"minecraft":"26.3","data_version":5023}"#.utf8)
let installed = documents.appendingPathComponent(ResourcePackageRemoval.installedName,isDirectory:true)
let old = documents.appendingPathComponent(ResourcePackageRemoval.recoveryName,isDirectory:true)
func fixture(_ package: URL) throws {
    let assets = package.appendingPathComponent("assets",isDirectory:true)
    try fm.createDirectory(at:assets,withIntermediateDirectories:true)
    try manifest.write(to:package.appendingPathComponent("horizon-resources.json"))
    try Data("fixture".utf8).write(to:assets.appendingPathComponent("test.png"))
}
func exists(_ url: URL) -> Bool { fm.fileExists(atPath:url.path) }
func expectRefusal() throws {
    do {
        try ResourcePackageRemoval.remove(in:documents)
        fatalError("Unowned data or symbolic link was accepted")
    } catch {}
}
let protected = ["saves/world.dat","mods/registry.txt","options.txt","lab-resources-v2/horizon-resources.json"].map {
    documents.appendingPathComponent($0)
}
for file in protected {
    try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
    try manifest.write(to:file)
}
try fixture(installed)
try fixture(old)
let extra = old.appendingPathComponent("saves",isDirectory:true)
try fm.createDirectory(at:extra,withIntermediateDirectories:false)
try expectRefusal()
precondition(exists(installed) && exists(old) && exists(extra))
try fm.removeItem(at:extra)
let childLink = installed.appendingPathComponent("assets/link")
try fm.createSymbolicLink(at:childLink,withDestinationURL:protected[0])
try expectRefusal()
precondition(exists(installed) && exists(old) && exists(protected[0]))
try fm.removeItem(at:childLink)
try ResourcePackageRemoval.remove(in:documents)
precondition(!exists(installed) && !exists(old))
precondition(protected.allSatisfy(exists))

let outside = documents.appendingPathComponent("not-owned",isDirectory:true)
try fixture(outside)
try fm.createSymbolicLink(at:installed,withDestinationURL:outside)
try expectRefusal()
precondition(exists(outside.appendingPathComponent("horizon-resources.json")))

let left = try fm.contentsOfDirectory(atPath:documents.path)
precondition(!left.contains { $0.hasPrefix(".horizon-remove-") })
print("PASS: resource removal preserves saves/mods/settings/shipped data and rejects unsafe candidates")
SWIFT
swiftc "$root/ios/ResourcePackageRemoval.swift" "$tmp/main.swift" -o "$tmp/check"
"$tmp/check" "$tmp/Documents"
