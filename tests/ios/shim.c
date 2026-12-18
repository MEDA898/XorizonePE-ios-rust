#include <stdint.h>
static int32_t count, landscape;
extern void check_play(int32_t, int32_t, const char*, int32_t);
void horizon_prepare(const char *tag, int32_t wide, int32_t fps) { landscape = wide; }
void horizon_display_tick(void) {}
int32_t voxel_play(const char *s, int32_t mode, int32_t delay) {
    check_play(++count, landscape, s, mode);
    return 1;
}
int32_t voxel_unpack_resources(const char *zip, const char *out,
    void (*progress)(int32_t,uint64_t,uint64_t), void (*failure)(const char*)) {
    return 0;
}
