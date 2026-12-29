#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
v=engine/crates/horizon-client/src/game/visuals
echo '#[path="blast.rs"] mod blast;' > "$tmp/test.rs"
cp "$v"/blast.rs "$tmp/"
g=$(ls -t "$CARGO_TARGET_DIR"/release/deps/libglam-*.rlib|head -1)
rustc --test --edition 2024 -C strip=debuginfo "$tmp/test.rs" -L dependency="$CARGO_TARGET_DIR"/release/deps --extern glam="$g" -o "$tmp/test"
"$tmp/test"
