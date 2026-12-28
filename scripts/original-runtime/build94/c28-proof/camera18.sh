set -eu
work=$(mktemp -d)
p=crates/horizon-client/src/game/visuals
echo 'mod photo;' >"$work/lib.rs"
sed '/^\/\/ game integration/,/^\/\/ path math/d' "$p/photo.rs" >"$work/photo.rs"
rustc --test --edition 2024 "$work/lib.rs" -L dependency="$CARGO_TARGET_DIR/release/deps" --extern glam="$(ls -t "$CARGO_TARGET_DIR"/release/deps/libglam-*.rlib|head -1)" -o "$work/photo"
"$work/photo"
