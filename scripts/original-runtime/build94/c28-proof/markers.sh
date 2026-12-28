set -eu
tmp=$(mktemp -d)
cp crates/horizon-client/src/game/visuals/marker_math.rs "$tmp"
echo 'mod marker_math;' > "$tmp/lib.rs"
rustc --test --edition 2024 "$tmp/lib.rs" -L dependency="$CARGO_TARGET_DIR/release/deps" --extern glam="$(ls -t "$CARGO_TARGET_DIR"/release/deps/libglam-*.rlib|head -1)" -o "$tmp/markers"
"$tmp/markers"
