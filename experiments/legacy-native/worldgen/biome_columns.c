/* Forward-only adapter to the pinned MIT Cubiomes generator. */
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include "generator.h"

enum { CHUNK_WIDTH = 16, CHUNK_CELLS = 256, WORLD_EDGE = 30000000 };

int hpe_legacy_biomes_1_12(uint64_t seed_bits, int32_t chunk_x,
                          int32_t chunk_z, int32_t *out, size_t out_len)
{
    if (!out || out_len != CHUNK_CELLS)
        return 1;
    const int64_t x = (int64_t)chunk_x * CHUNK_WIDTH;
    const int64_t z = (int64_t)chunk_z * CHUNK_WIDTH;
    if (x < -WORLD_EDGE || z < -WORLD_EDGE ||
        x + CHUNK_WIDTH > WORLD_EDGE || z + CHUNK_WIDTH > WORLD_EDGE)
        return 1;

    Generator generator;
    setupGenerator(&generator, MC_1_12, 0); /* Default Overworld world type. */
    applySeed(&generator, DIM_OVERWORLD, seed_bits);
    const Range range = {
        .scale = 1, .x = (int)x, .z = (int)z,
        .sx = CHUNK_WIDTH, .sz = CHUNK_WIDTH, .y = 0, .sy = 1
    };
    int *cache = allocCache(&generator, range);
    if (!cache)
        return 2;
    const int status = genBiomes(&generator, cache, range);
    if (!status) {
        for (size_t i = 0; i < CHUNK_CELLS; ++i)
            out[i] = cache[i];
    }
    free(cache);
    return status ? 3 : 0;
}
