#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# All inputs originate here. No installed archives or user worlds are accessed.
python3 - "$tmp/pack.zip" <<'PY'
import json, struct, subprocess, sys, zipfile, zlib

def piece(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

def png(rgba):
    header = struct.pack(">IIBBBBB", 2, 2, 8, 6, 0, 0, 0)
    row = bytes([0]) + bytes(rgba) + bytes([36, 67, 112, 255])
    return b"\x89PNG\r\n\x1a\n" + piece(b"IHDR", header) + piece(b"IDAT", zlib.compress(row * 2)) + piece(b"IEND", b"")

with zipfile.ZipFile(sys.argv[1], "w", compression=zipfile.ZIP_DEFLATED) as out:
    root = "resources-1.12.2/"
    assets = root + "assets/minecraft/"
    out.writestr("__MACOSX/._fixture", b"ignore")
    out.writestr(root + "voxel-legacy-resources.json", json.dumps({"game_version":"1.12.2","data_version":1343}))
    def write(path, data):
        out.writestr(assets + path + ".json", json.dumps(data))
    faces = {key: {"texture": "#alias"} for key in ("up", "down", "east", "west", "north", "south")}
    write("models/block/plain", {"textures":{"alias":"#all"},"elements":[{"from":[0]*3,"to":[16]*3,"faces":faces}]})
    for name, state, color in [("planks","variant=oak",[112,67,36,255]), ("grass","snowy=false",[78,191,55,255])]:
        write("blockstates/" + name, {"variants":{state:[{"model":name}]}})
        write("models/block/" + name, {"parent":"minecraft:block/plain","textures":{"all":"blocks/" + name}})
        out.writestr(assets + "textures/blocks/" + name + ".png", png(color))
    write("sounds", {"block.wood.place":{"sounds":["tap"]}, "block.grass.step":{"sounds":[{"type":"event","name":"block.wood.place"}]}})
    tone = subprocess.check_output(["ffmpeg","-v","error","-f","lavfi","-i","sine=frequency=360:duration=0.1","-c:a","libvorbis","-f","ogg","pipe:1"])
    out.writestr(assets + "sounds/tap.ogg", tone)
PY
extra=()
if [[ "$(uname)" == Linux ]]; then extra=(-Xlinker -ldl -Xlinker -lpthread -Xlinker -lm); fi
swiftc -swift-version 5 -import-objc-header ios/HorizonLegacyLab.h \
  ../../ios/TouchProfile.swift ios/LabSession.swift ios/LabResources.swift tests/ResourcePlay.swift \
  target/release/libhpe_legacy_lab.a "${extra[@]}" -o "$tmp/play"
"$tmp/play" "$tmp/pack.zip" "$tmp/Support"
