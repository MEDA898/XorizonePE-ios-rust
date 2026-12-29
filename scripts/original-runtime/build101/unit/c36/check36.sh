#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
d=$(mktemp -d)
v=engine/crates/horizon-client/src/game/visuals
cp "$v"/config.rs "$d"
cp "$here/check36.rs" "$d"
cp "$v/armor_choice.rs" "$d"
lib(){ ls -t "$CARGO_TARGET_DIR"/release/deps/lib"$1"-*.rlib|head -1; }
rustc -C strip=debuginfo --test --edition 2024 "$d/check36.rs" -L dependency="$CARGO_TARGET_DIR"/release/deps --extern pe_registry_tempfile="$(lib tempfile)" --extern glam="$(lib glam)" --extern serde="$(lib serde)" --extern serde_json="$(lib serde_json)" -o "$d/check"
"$d/check"
