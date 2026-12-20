# Optional 1.12.2 Overworld biome columns

This is a forward-only adapter for the default Overworld biome layer. Given
a signed numeric Java world seed and signed chunk coordinates, it returns
256 legacy biome IDs in Anvil order (z * 16 + x). Scale 1 selects the
block-resolution biome layer. It does not generate blocks, heights, caves,
structures, decorations, Nether or End. It does not implement Large Biomes,
Amplified, customized world types or any seed-recovery mechanism.

The independently implemented upstream dependency is Cubiomes, MIT licensed
(Copyright 2020 Cubitect), pinned to
[e61f90580cbdd883214a8054670dacae655e59c0](https://github.com/Cubitect/cubiomes/tree/e61f90580cbdd883214a8054670dacae655e59c0).
At this commit MC_1_12 is an alias for MC_1_12_2 in biomes.h. No upstream
source or game data is shipped by this patch. If a reviewed build later
distributes Cubiomes code, include upstream LICENSE and its copyright notice.
The smoke harness only compiles five generator translation units; it neither
links nor uses finder, structure-search, utility or reverse-generation code.

Run `sh test.sh /path/to/clean/pinned/cubiomes` in this directory. The test
compares block-resolution chunk output to Cubiomes point queries for signed
seeds and positive/negative chunk coordinates. This checks adapter order,
coordinates and seed width, not independent parity against a Mojang Java
world. The game has not been wired to this optional component. Before wiring
into the 1.12.2 chunk generator, compare full biome arrays to separately
generated, authorized Java 1.12.2 world output, test on Apple targets, and
validate the mapping from biome IDs to engine registries. Do not mark the
whole 1.12.2 generator ready on the strength of these tests.

An alternative complete Rust source is
[haunterdev/mc-rs crates/worldgen](https://github.com/haunterdev/mc-rs/tree/master/crates/worldgen).
It claims 1.12.2 default Overworld block parity and is GPL-3.0-or-later.
No code was taken from it; a distribution and license compatibility review
would be required before integrating it.
