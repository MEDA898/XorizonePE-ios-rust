set -euo pipefail
app=dist/Payload/VOXEL.app
mkdir -p "$app"
python3 scripts/icon.py
cp Assets.xcassets/AppIcon.appiconset/Icon.png "$app/Icon.png"
for n in 2 3; do
  sips -z $((60*n)) $((60*n)) "$app/Icon.png" --out "$app/AppIcon60x60@${n}x.png"
done
cp ios/Info.plist "$app/"
python3 experiments/horizon-original/make_assets.py "$app/LabResources"
test -f "$app/LabResources/registries.json"
for name in horizon-resources.json block-tags.json items.json registries.json facts.json cached-collision.nbt assets/minecraft/textures/block/stone.png data/minecraft/recipe/VOXEL-LAB-README.txt assets/minecraft/font/default.json assets/minecraft/font/lab.ttf assets/minecraft/font/LICENSE-DejaVu.txt assets/minecraft/textures/gui/sprites/widget/button.png assets/minecraft/textures/gui/container/inventory.png; do
  test -s "$app/LabResources/$name"
done
plutil -lint "$app/Info.plist"
cp engine/LICENSE "$app/Horizon-LICENSE.txt"
cp engine/THIRD_PARTY_NOTICES.md "$app/"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
swift_lib="$(dirname "$(xcrun --find swiftc)")/../lib/swift/iphoneos"
xcrun --sdk iphoneos swiftc -parse-as-library -module-name VoxelUI \
  -target arm64-apple-ios17.0 -swift-version 5 -O -whole-module-optimization \
  -emit-object ios/*.swift -o "$PWD/dist/VoxelUI.o"
host="$PWD/dist/VoxelUI.o"
(
  cd engine
  cargo rustc --profile fast --locked --target aarch64-apple-ios \
    -p horizon-client --bin horizon-client -- \
    -C strip=none -C link-arg="$host" -C link-arg="-L$swift_lib" \
    -C link-arg="-L$sdk/usr/lib/swift" -C link-arg=-Wl,-rpath,/usr/lib/swift \
    -C link-arg=-Wl,-u,_voxel_unpack_resources -C link-arg=-Wl,-u,_voxel_play -C link-arg=-Wl,-u,_voxel_transform \
    -C link-arg=-Wl,-u,_voxel_free
)
cp engine/target/aarch64-apple-ios/fast/horizon-client "$app/VOXEL"
chmod 755 "$app/VOXEL"
test "$(lipo -archs "$app/VOXEL")" = arm64
nm -U "$app/VOXEL" > dist/defined.txt
nm -u "$app/VOXEL" > dist/imports.txt
if grep '_voxel_' dist/imports.txt; then exit 1; fi
otool -L "$app/VOXEL" > dist/linked.txt
{
  for name in play present failure close free transform unpack_resources; do
    grep -m1 " _voxel_${name}$" dist/defined.txt
  done
  for component in horizon_client horizon_world wgpu; do
    grep -m1 "$component" dist/defined.txt
  done
  grep 'Metal.framework' dist/linked.txt
} | tee dist/symbols.txt
grep -q 'horizon_world' dist/defined.txt
grep -q 'wgpu' dist/defined.txt
grep -q 'horizon_client' dist/defined.txt
test "$(grep -c ' _voxel_' dist/symbols.txt)" -eq 7
cd dist
ditto -c -k --keepParent Payload VOXEL-Lab.ipa
unzip -t VOXEL-Lab.ipa
shasum -a 256 VOXEL-Lab.ipa > SHA256SUMS
