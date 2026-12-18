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
let core = ["facts.json","block-tags.json","items.json","registries.json","cached-collision.nbt",
            "assets/minecraft/textures/block/stone.png","assets/minecraft/font/default.json",
            "assets/minecraft/sounds.json","data/minecraft/dimension_type/overworld.json","worldgen/sample.json"]
func write(_ root: URL,_ name: String,_ data: Data = Data("fixture".utf8)) throws {
    let path = root.appendingPathComponent(name)
    try fm.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
    try data.write(to:path)
}
func fixture(_ package: URL) throws {
    try write(package,"horizon-resources.json",manifest)
    for name in core { try write(package,name) }
}
func exists(_ url: URL) -> Bool { fm.fileExists(atPath:url.path) }

let preserved = ["saves/world.dat","mods/registry.txt","options.txt","lab-resources-v2/horizon-resources.json"]
for path in preserved { try write(documents,path,manifest) }
precondition(!ResourcePackageRemoval.canLaunch(from:documents))
try fixture(installed)
try fixture(old)
try ResourcePackageRemoval.recordOwnedFiles(in:installed)
try ResourcePackageRemoval.recordOwnedFiles(in:old)
precondition(ResourcePackageRemoval.canLaunch(from:documents))
try write(installed,"assets/user-added.json")
try write(old,"saves/untouched")
try write(installed,"assets/minecraft/sounds.json",Data("changed and still present".utf8))
let link = installed.appendingPathComponent("assets/link")
try fm.createSymbolicLink(at:link,withDestinationURL:documents.appendingPathComponent("saves"))
let kept = try ResourcePackageRemoval.remove(in:documents)
precondition(kept)
precondition(!ResourcePackageRemoval.canLaunch(from:documents))
precondition(!ResourcePackageRemoval.hasRemovablePackage(in:documents))
precondition(exists(installed.appendingPathComponent("assets/user-added.json")))
precondition(exists(installed.appendingPathComponent("assets/minecraft/sounds.json")))
precondition(exists(old.appendingPathComponent("saves/untouched")))
precondition(exists(link))
precondition(!exists(installed.appendingPathComponent("assets/minecraft/textures/block/stone.png")))
precondition(preserved.allSatisfy { exists(documents.appendingPathComponent($0)) })
try ResourcePackageRemoval.retireRecovery(in:documents)
precondition(!exists(old))
let archived = try fm.contentsOfDirectory(at:documents,includingPropertiesForKeys:nil).first {
    $0.lastPathComponent.hasPrefix("Сохранённые файлы ресурсов-")
}
precondition(archived.map { exists($0.appendingPathComponent("saves/untouched")) } == true)

try fixture(old)
precondition(!ResourcePackageRemoval.canLaunch(from:documents)) // active directory takes precedence
try fm.removeItem(at:installed)
precondition(ResourcePackageRemoval.canLaunch(from:documents))
let legacyKept = try ResourcePackageRemoval.remove(in:documents)
precondition(legacyKept && !ResourcePackageRemoval.canLaunch(from:documents))
precondition(exists(old.appendingPathComponent("assets/minecraft/sounds.json")))

let elsewhere = documents.appendingPathComponent("outside",isDirectory:true)
try fixture(elsewhere)
try fm.createSymbolicLink(at:installed,withDestinationURL:elsewhere)
precondition(!ResourcePackageRemoval.canLaunch(from:documents))
do {
    try ResourcePackageRemoval.remove(in:documents)
    fatalError("A symbolic link was accepted as an owned resource package")
} catch ResourcePackageRemoval.UnsafePackage {}
precondition(exists(elsewhere.appendingPathComponent("horizon-resources.json")))
print("PASS: verified resources gate, managed-file-only removal, legacy preservation, and symlink protection")

SWIFT
swiftc "$root/ios/ResourcePackageRemoval.swift" "$tmp/main.swift" -o "$tmp/check"
"$tmp/check" "$tmp/Documents"
