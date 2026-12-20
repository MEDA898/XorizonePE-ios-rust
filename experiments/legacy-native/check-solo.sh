#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 - "$tmp/synthetic.zip" "$@" <<'PY'
import json,struct,sys,zipfile,zlib
def piece(tag,data):
    return struct.pack(">I",len(data))+tag+data+struct.pack(">I",zlib.crc32(tag+data))
def png(n,side=1):
    ihdr=struct.pack(">IIBBBBB",side,side,8,6,0,0,0)
    return (b"\x89PNG\r\n\x1a\n"+piece(b"IHDR",ihdr)
        +piece(b"IDAT",zlib.compress((bytes([0])+bytes([n//256,n%256,120,255])*side)*side))+piece(b"IEND",b""))
with zipfile.ZipFile(sys.argv[1],"w",compression=zipfile.ZIP_DEFLATED) as archive:
    root="resources-1.12.2/"
    assets="assets/minecraft/"
    def put(path,data):
        archive.writestr(root+path+".json",json.dumps(data))
    manifest=dict(schema=1,game_version="1.12.2",protocol=340,data_version=1343)
    put("voxel-legacy-resources",manifest)
    for face in range(6):
        archive.writestr(root+assets+f"textures/gui/title/background/panorama_{face}.png",png(face+1,16))
    archive.writestr(root+assets+"textures/font/ascii.png",png(7,128))
    archive.writestr(root+assets+"textures/font/unicode_page_04.png",png(11,256))
    for key in ("logo","button","button_pressed"):
        archive.writestr(root+"assets/horizon/textures/gui/title/"+key+".png",png(8,16))
    faces={side:{"texture":"#base"} for side in ("up","down","north","east","south","west")}
    put(assets+"models/block/cube",{"elements":[{"from":[0]*3,"to":[16]*3,"faces":faces}]})
    blocks=[]
    extras=[24,58] if "--creation" in sys.argv else []
    for block in [1,2,3,4,5,12,17,18,35,36,300]+extras:
        name=f"sample_{block}"
        states=[]
        variants={}
        for meta in reversed(range(16)):
            wire=block*16+meta
            key=f"sample_{wire}"
            states.append(dict(properties={"shade":str(meta)},metadata=meta,wire_id=wire))
            variants["shade="+str(meta)]={"model":key}
            put(assets+"models/block/"+key,{"parent":"block/cube","textures":{"base":"blocks/"+key}})
            archive.writestr(root+assets+"textures/blocks/"+key+".png",png(wire))
        put(assets+"blockstates/"+name,{"variants":variants})
        blocks.append(dict(id=block,name="minecraft:"+name,states=states,default_state_index=15,
                           metadata_to_state=list(reversed(range(16)))))
    put("voxel-legacy-registries",dict(manifest,blocks=blocks))
PY
extra=(-Xlinker target/release/libhpe_legacy_lab.a)
if [[ "$(uname)" == Linux ]]; then extra+=(-Xlinker -ldl -Xlinker -lpthread -Xlinker -lm); fi
scenario=tests/SoloRoute.swift
if [[ "$#" == 1 && "$1" == --creation ]]; then scenario=tests/Creation.swift; fi
swiftc -swift-version 5 -D HPE_NATIVE_LEGACY -import-objc-header ios/HorizonLegacyLab.h \
  ../../ios/TouchProfile.swift ios/LabSession.swift ios/LabResources.swift ios/LabNativeCopy.swift \
  ios/HorizonSoloLibrary.swift "$scenario" \
  "${extra[@]}" -o "$tmp/route"
"$tmp/route" "$tmp/synthetic.zip" "$tmp/Support"
