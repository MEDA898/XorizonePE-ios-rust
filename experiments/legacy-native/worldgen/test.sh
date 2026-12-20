#!/bin/sh
# Usage: sh test.sh /path/to/reviewed/cubiomes/checkout
set -eu
cd "$(dirname "$0")"
upstream=$(cd "$1" && pwd)
pin=e61f90580cbdd883214a8054670dacae655e59c0
[ "$(git -C "$upstream" rev-parse HEAD)" = "$pin" ]
[ -z "$(git -C "$upstream" status --porcelain --untracked-files=no)" ]
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT HUP INT TERM
cc -std=c99 -O2 -fwrapv -ffp-contract=off -I"$upstream" \
    biome_columns.c test_biome_columns.c \
    "$upstream"/generator.c "$upstream"/layers.c "$upstream"/biomes.c \
    "$upstream"/noise.c "$upstream"/biomenoise.c \
    -lm -o "$out/biome-test"
"$out/biome-test"
