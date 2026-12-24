#!/usr/bin/env bash
set -euo pipefail
[[ $# == 2 ]] || exit 2
root="$(realpath "$1")"; engine="$(realpath "$2")"
check_apply(){ git -C "$engine" apply --check "$1"; git -C "$engine" apply "$1"; }
check_apply "$root/bridge-lab/patches/old-horizon-core-version.patch"
check_apply "$root/world-lab/patches/horizon-mod-api-gen-version.patch"
check_apply "$root/world-lab/patches/horizon-shader-api-version.patch"
check_apply "$root/recipe-lab/patches/items-module.patch"
check_apply "$root/recipe-lab/patches/crafting-source-delegate.patch"
install -m 644 "$root/recipe-lab/patches/recipe_sources.rs" "$engine/crates/horizon-items/src/recipe_sources.rs"
check_apply "$root/world-lab/patches/client-optional-world-wire.patch"
check_apply "$root/world-lab/patches/game-world-and-screen-hooks.patch"
check_apply "$root/world-lab/patches/actual-native-screen-hooks.patch"
install -m 644 "$root/world-lab/patches/hpe_world_probe.rs" "$engine/crates/horizon-client/src/game/hpe_world_probe.rs"
install -m 644 "$root/world-lab/patches/hpe_screen_probe.rs" "$engine/crates/horizon-client/src/game/hpe_screen_probe.rs"
echo OLD_ENGINE_LAB_PATCHES_APPLIED

