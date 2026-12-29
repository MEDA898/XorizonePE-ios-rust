#!/bin/bash
set -eu -o pipefail
t="$1";shift
d="$CARGO_TARGET_DIR"/release/deps
libs=(--edition 2024 -C opt-level=2 -C debug-assertions=no -C strip=debuginfo -L dependency="$d")
lib(){ ls -t "$d"/lib"$1"-*.rlib|head -1; }
rustc --crate-type rlib --crate-name horizon_scripts_tests "${libs[@]}" src/lib.rs -o "$t/libhorizon_scripts_tests.rlib" --extern serde="$(lib serde)" --extern serde_json="$(lib serde_json)" --extern wasmi="$(lib wasmi)"
for name in "$@";do
 rustc "${libs[@]}" --test "tests/$name.rs" --extern horizon_scripts_tests="$t/libhorizon_scripts_tests.rlib" -o "$t/$name"
 "$t/$name" --test-threads=1
done
