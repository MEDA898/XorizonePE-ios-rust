#!/usr/bin/env bash
# Private iOS 17 build. No packaging, credentials, archive fetch or upload.
set -euo pipefail
cd "$(dirname "$0")"
if ! command -v xcrun >/dev/null; then
  echo "An Xcode macOS host with the iPhoneOS SDK is required." >&2
  exit 2
fi
export IPHONEOS_DEPLOYMENT_TARGET=17.0
target=aarch64-apple-ios
root=$(cd ../.. && pwd)
build="$PWD/target/horizon-host"
mkdir -p "$build"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
swift_lib="$(dirname "$(xcrun --find swiftc)")/../lib/swift/iphoneos"
cargo build --locked --release --target "$target" --target-dir "$PWD/target"
archive="$PWD/target/$target/release/libhpe_legacy_lab.a"
host="$build/HorizonPEUI.o"
flags=(-D HPE_NATIVE_LEGACY -D HORIZON_SIGNED_REGISTRY)
if [[ "${HPE_LEGACY_NATIVE_COPY:-0}" == 1 ]]; then flags+=(-D HPE_LEGACY_NATIVE_COPY); fi
xcrun --sdk iphoneos swiftc -parse-as-library -module-name HorizonPEUI \
  -target arm64-apple-ios17.0 -sdk "$sdk" -swift-version 5 -O -whole-module-optimization \
  "${flags[@]}" -import-objc-header ios/HorizonLegacyLab.h \
  -emit-object "$root"/ios/*.swift ios/*.swift -o "$host"
echo "Built $host and $archive"
if [[ "$#" == 0 ]]; then exit 0; fi
if [[ "$#" != 1 || "$1" != --link ]]; then
  echo "Usage: bash build-horizon-host.sh [--link]" >&2
  exit 2
fi
if [[ ! -f "$root/engine/Cargo.toml" ]]; then
  echo "Linking also requires the prepared Horizon engine workspace in engine/." >&2
  exit 2
fi
# Reuse the existing launcher entry. Keep the link output outside of both
# the normal client target directory and the public application payload.
(
  cd "$root/engine"
  cargo rustc --locked --profile fast --target "$target" --target-dir "$build" \
    -p horizon-client --bin horizon-client -- \
    -C strip=none -C link-arg="$host" -C link-arg="$archive" \
    -C link-arg="-L$swift_lib" -C link-arg="-L$sdk/usr/lib/swift" \
    -C link-arg=-Wl,-rpath,/usr/lib/swift \
    -C link-arg=-Wl,-u,_voxel_unpack_resources -C link-arg=-Wl,-u,_voxel_play \
    -C link-arg=-Wl,-u,_voxel_transform -C link-arg=-Wl,-u,_voxel_free \
    -C link-arg=-Wl,-u,_horizon_prepare
)
client="$build/$target/fast/horizon-client"
xcrun nm -U "$client" > "$build/linked-symbols.txt"
for symbol in hpelab_pack_open hpelab_solo_open hpelab_native_mesh hpelab_native_instances hpelab_native_save voxel_play; do
  grep -Eq " _${symbol}$" "$build/linked-symbols.txt"
done
echo "Unsigned internal executable at $client"
