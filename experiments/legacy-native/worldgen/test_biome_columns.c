#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include "generator.h"

int hpe_legacy_biomes_1_12(uint64_t seed_bits, int32_t chunk_x, int32_t chunk_z,
                          int32_t *out, size_t out_len);

int main(void)
{
    const int64_t seeds[] = {0, 1, -1, INT64_MIN, 9876543210LL};
    const int32_t chunks[][2] = {{0,0},{-1,0},{0,-1},{-19,-7},{42,31},{-10000,300}};
    int32_t ids[256];
    unsigned count = 0;
    for (unsigned s = 0; s < sizeof(seeds)/sizeof(seeds[0]); ++s) {
        Generator ref;
        setupGenerator(&ref, MC_1_12, 0);
        applySeed(&ref, DIM_OVERWORLD, (uint64_t)seeds[s]);
        for (unsigned c = 0; c < sizeof(chunks)/sizeof(chunks[0]); ++c) {
            const int32_t cx = chunks[c][0], cz = chunks[c][1];
            assert(hpe_legacy_biomes_1_12((uint64_t)seeds[s], cx, cz, ids, 256) == 0);
            for (int z = 0; z < 16; ++z) {
                for (int x = 0; x < 16; ++x) {
                    const int expected = getBiomeAt(&ref, 1, cx * 16 + x, 0, cz * 16 + z);
                    assert(expected >= 0 && expected <= 255);
                    assert(ids[z * 16 + x] == expected);
                    ++count;
                }
            }
        }
    }
    ids[0] = 123;
    assert(hpe_legacy_biomes_1_12(0, INT32_MIN, 0, ids, 256) == 1 && ids[0] == 123);
    assert(hpe_legacy_biomes_1_12(0, 0, INT32_MAX, ids, 256) == 1 && ids[0] == 123);
    assert(hpe_legacy_biomes_1_12(0, 0, 0, ids, 255) == 1 && ids[0] == 123);
    assert(hpe_legacy_biomes_1_12(0, 0, 0, NULL, 256) == 1);
    printf("%u columns match pinned Cubiomes point queries; 4 bad arguments rejected\n", count);
}
