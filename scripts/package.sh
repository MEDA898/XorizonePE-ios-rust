set -euo pipefail
app=dist/Payload/HorizonPE.app
mkdir -p "$app"
cp Artwork/*.png "$app/"
cp licenses/self_cell.txt "$app/self_cell-LICENSE.txt"
cp LICENSE "$app/HorizonPE-LICENSE.txt"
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
xcrun --sdk iphoneos swiftc -parse-as-library -module-name HorizonPEUI \
  -target arm64-apple-ios17.0 -swift-version 5 -O -whole-module-optimization \
  -emit-object ios/*.swift -o "$PWD/dist/HorizonPEUI.o"
host="$PWD/dist/HorizonPEUI.o"
(
  cd engine
  cargo rustc --profile fast --locked --target aarch64-apple-ios \
    -p horizon-client --bin horizon-client -- \
    -C strip=none -C link-arg="$host" -C link-arg="-L$swift_lib" \
    -C link-arg="-L$sdk/usr/lib/swift" -C link-arg=-Wl,-rpath,/usr/lib/swift \
    -C link-arg=-Wl,-u,_voxel_unpack_resources -C link-arg=-Wl,-u,_voxel_play -C link-arg=-Wl,-u,_voxel_transform \
    -C link-arg=-Wl,-u,_voxel_free -C link-arg=-Wl,-u,_horizon_prepare
)
cp engine/target/aarch64-apple-ios/fast/horizon-client "$app/HorizonPE"
chmod 755 "$app/HorizonPE"
test "$(lipo -archs "$app/HorizonPE")" = arm64
nm -U "$app/HorizonPE" > dist/defined.txt
nm -u "$app/HorizonPE" > dist/imports.txt
if grep '_voxel_' dist/imports.txt; then exit 1; fi
otool -L "$app/HorizonPE" > dist/linked.txt
{
  for name in play present failure close free transform unpack_resources; do
    grep -m1 " _voxel_${name}$" dist/defined.txt
  done
  for component in horizon_client horizon_world wgpu; do
    grep -m1 "$component" dist/defined.txt
  done
  grep 'Metal.framework' dist/linked.txt
} | tee dist/symbols.txt
grep -q ' _horizon_prepare dist/defined.txt
grep -q 'wgpu' dist/defined.txt
grep -q 'horizon_client' dist/defined.txt
test "$(grep -c ' _voxel_' dist/symbols.txt)" -eq 7
cd dist
ditto -c -k --keepParent Payload Horizon-PE.ipa
unzip -tq Horizon-PE.ipa
python3 ../scripts/verify_ipa.py Horizon-PE.ipa | tee verification.json
shasum -a 256 Horizon-PE.ipa | tee SHA256SUMS
shasum -a 256 -c SHA256SUMS
 dist/defined.txt
grep -q ' _horizon_log dist/defined.txt
grep -q 'wgpu' dist/defined.txt
grep -q 'horizon_client' dist/defined.txt
test "$(grep -c ' _voxel_' dist/symbols.txt)" -eq 7
cd dist
ditto -c -k --keepParent Payload Horizon-PE.ipa
unzip -tq Horizon-PE.ipa
python3 ../scripts/verify_ipa.py Horizon-PE.ipa | tee verification.json
shasum -a 256 Horizon-PE.ipa | tee SHA256SUMS
shasum -a 256 -c SHA256SUMS
 dist/defined.txt
grep -q 'horizon_world' dist/defined.txt
grep -q 'wgpu' dist/defined.txt
grep -q 'horizon_client' dist/defined.txt
test "$(grep -c ' _voxel_' dist/symbols.txt)" -eq 7
cd dist
ditto -c -k --keepParent Payload Horizon-PE.ipa
unzip -tq Horizon-PE.ipa
python3 ../scripts/verify_ipa.py Horizon-PE.ipa | tee verification.json
shasum -a 256 Horizon-PE.ipa | tee SHA256SUMS
shasum -a 256 -c SHA256SUMS
