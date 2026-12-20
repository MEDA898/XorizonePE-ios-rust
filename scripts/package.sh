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
if [[ "${HPE_PUBLIC_RELEASE:-0}" == 1 ]]; then
  test "${HPE_INTERNAL_LEGACY:-0}" == 0
  python3 scripts/configure_release_package.py "$app/Info.plist"
elif [[ "${HPE_PUBLIC_RELEASE:-0}" == 0 ]]; then
  python3 experiments/horizon-original/make_assets.py "$app/LabResources"
else
  echo "HPE_PUBLIC_RELEASE must be 0 or 1" >&2
  exit 1
fi
if [[ "${HPE_PUBLIC_RELEASE:-0}" == 0 ]]; then
test -f "$app/LabResources/registries.json"
for name in horizon-resources.json block-tags.json items.json registries.json facts.json cached-collision.nbt assets/minecraft/textures/block/stone.png data/minecraft/recipe/VOXEL-LAB-README.txt assets/minecraft/font/default.json assets/minecraft/font/lab.ttf assets/minecraft/font/LICENSE-DejaVu.txt assets/minecraft/textures/gui/sprites/widget/button.png assets/minecraft/textures/gui/container/inventory.png; do
  test -s "$app/LabResources/$name"
done
fi
plutil -lint "$app/Info.plist"
cp engine/LICENSE "$app/Horizon-LICENSE.txt"
cp engine/THIRD_PARTY_NOTICES.md "$app/"
# This configuration links the optional Orbital runtime and its pinned Wasmtime.
if [[ -n "${HORIZON_ORBITAL_PACKAGES:-}" ]]; then
  cp licenses/horizon-orbital-runtime.txt "$app/Horizon-Orbital-Runtime-LICENSE.txt"
  cp licenses/wasmtime-36.0.25.txt "$app/Wasmtime-LICENSE.txt"
fi
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
swift_lib="$(dirname "$(xcrun --find swiftc)")/../lib/swift/iphoneos"
registry_flags=(-parse-as-library)
swift_sources=(ios/*.swift)
legacy_link=()
if [[ "${HPE_INTERNAL_LEGACY:-0}" == 1 ]]; then
  legacy="experiments/legacy-native"
  cargo build --manifest-path "$legacy/Cargo.toml" --locked --release --target aarch64-apple-ios --target-dir "$PWD/dist/legacy-target"
  registry_flags+=(-D HPE_NATIVE_LEGACY -import-objc-header "$legacy/ios/HorizonLegacyLab.h")
  if [[ "${HPE_LEGACY_NATIVE_COPY:-0}" == 1 ]]; then
    registry_flags+=(-D HPE_LEGACY_NATIVE_COPY)
  fi
  swift_sources+=("$legacy"/ios/*.swift)
  legacy_link+=("-C" "link-arg=$PWD/dist/legacy-target/aarch64-apple-ios/release/libhpe_legacy_lab.a")
fi
if [[ "${HORIZON_SIGNED_REGISTRY:-1}" == 1 ]]; then
  registry_flags+=(-D HORIZON_SIGNED_REGISTRY)
  (cd engine && cargo metadata --format-version 1 >/dev/null)
fi
xcrun --sdk iphoneos swiftc "${registry_flags[@]}" -module-name HorizonPEUI \
  -target arm64-apple-ios17.0 -swift-version 5 -O -whole-module-optimization \
  -emit-object "${swift_sources[@]}" -o "$PWD/dist/HorizonPEUI.o"
host="$PWD/dist/HorizonPEUI.o"
(
  cd engine
  cargo rustc --profile fast --locked --target aarch64-apple-ios \
    -p horizon-client --bin horizon-client -- \
    -C strip=none ${legacy_link[@]+"${legacy_link[@]}"} -C link-arg="$host" -C link-arg="-L$swift_lib" \
    -C link-arg="-L$sdk/usr/lib/swift" -C link-arg=-Wl,-rpath,/usr/lib/swift \
    -C link-arg=-Wl,-u,_voxel_unpack_resources -C link-arg=-Wl,-u,_voxel_play -C link-arg=-Wl,-u,_voxel_transform \
    -C link-arg=-Wl,-u,_voxel_free -C link-arg=-Wl,-u,_horizon_prepare
)
cp engine/target/aarch64-apple-ios/fast/horizon-client "$app/HorizonPE"
chmod 755 "$app/HorizonPE"
test "$(lipo -archs "$app/HorizonPE")" = arm64
nm -U "$app/HorizonPE" > dist/defined.txt
nm -u "$app/HorizonPE" > dist/imports.txt
# Horizon retired this Iris-derived crate; do not ship a build containing it.
if [[ -d engine/crates/horizon-shaderpack ]] ||
   [[ -n "${HORIZON_ORBITAL_PACKAGES:-}" && -d orbital-engine/crates/horizon-shaderpack ]] ||
   grep -Eq 'horizon[-_]shaderpack' dist/defined.txt; then
  echo "Retired horizon-shaderpack detected; stop this package for provenance review" >&2
  exit 1
fi
if [[ "${HPE_PUBLIC_RELEASE:-0}" == 1 ]]; then
  if grep -q "_hpelab_" dist/defined.txt; then echo "Legacy prototype linked into public release" >&2; exit 1; fi
fi
if [[ "${HPE_INTERNAL_LEGACY:-0}" == 1 ]]; then
  # Verify the linked entry points used by the streaming single-player route.
  for name in pack_open solo_open_config native_mesh native_save; do
    grep -m1 " _hpelab_${name}$" dist/defined.txt
  done
fi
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
for name in horizon_prepare horizon_log horizon_display_tick horizon_input_preferences horizon_gyro_motion horizon_addon_action; do
  grep -m1 " _${name}$" dist/defined.txt | tee -a dist/symbols.txt
done
grep -q 'horizon_world' dist/defined.txt
grep -q 'wgpu' dist/defined.txt
grep -q 'horizon_client' dist/defined.txt
test "$(grep -c ' _voxel_' dist/symbols.txt)" -eq 7
cd dist
ditto -c -k --keepParent Payload Horizon-PE.ipa
unzip -tq Horizon-PE.ipa
python3 ../scripts/verify_ipa.py Horizon-PE.ipa | tee verification.json
# Verify the delivered notices against the exact upstream references.
notice_args=(Horizon-PE.ipa)
if [[ -f ../engine/crates/horizon-core/src/jmath/fdlibm.rs ]]; then
  notice_args+=(--require-sun-notice)
fi
if [[ -n "${HORIZON_ORBITAL_PACKAGES:-}" ]]; then
  notice_args+=(--expect-orbital
    --orbital-mod-license ../orbital-source/LICENSE
    --orbital-runtime-license ../licenses/horizon-orbital-runtime.txt
    --orbital-content "$HORIZON_ORBITAL_PACKAGES/content/orbital.hmod"
    --wasmtime-license ../licenses/wasmtime-36.0.25.txt)
fi
python3 ../scripts/verify_release_notices.py "${notice_args[@]}"
shasum -a 256 Horizon-PE.ipa | tee SHA256SUMS
shasum -a 256 -c SHA256SUMS
