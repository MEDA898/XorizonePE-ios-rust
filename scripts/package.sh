set -euo pipefail
app=dist/Payload/VOXEL.app
mkdir -p "$app"
python3 scripts/icon.py
cp Assets.xcassets/AppIcon.appiconset/Icon.png "$app/Icon.png"
for n in 2 3; do
  sips -z $((60*n)) $((60*n)) "$app/Icon.png" --out "$app/AppIcon60x60@${n}x.png"
done
cp ios/Info.plist "$app/"
plutil -lint "$app/Info.plist"
xcrun --sdk iphoneos swiftc -swift-version 5 -target arm64-apple-ios17.0 -parse-as-library -O ios/*.swift -L target/aarch64-apple-ios/release -lvoxel_bridge -Xlinker -undefined -Xlinker error -o "$app/VOXEL"
test "$(lipo -archs "$app/VOXEL")" = arm64
nm -gU "$app/VOXEL" > dist/defined.txt
grep -E ' _voxel_(transform|free)$' dist/defined.txt | tee dist/symbols.txt
test "$(wc -l < dist/symbols.txt)" -eq 2
nm -u "$app/VOXEL" > dist/imports.txt
if grep '_voxel_' dist/imports.txt; then exit 1; fi
cd dist
ditto -c -k --keepParent Payload VOXEL.ipa
unzip -t VOXEL.ipa
shasum -a 256 VOXEL.ipa > SHA256SUMS
