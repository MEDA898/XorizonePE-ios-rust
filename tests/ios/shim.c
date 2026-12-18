#include <stdint.h>
static int32_t count, landscape, inventory_mode, show_hud;
extern void check_play(int32_t, int32_t, const char*, int32_t, int32_t, int32_t);
void horizon_prepare(const char *tag, int32_t wide, int32_t fps) { landscape = wide; }
void horizon_display_tick(void) {}
int32_t voxel_play(const char *s, int32_t mode, int32_t delay) {
    check_play(++count, landscape, s, mode, inventory_mode, show_hud);
    return 1;
}
int32_t voxel_unpack_resources(const char *zip, const char *out,
    void *context, void (*progress)(void*,int32_t,uint64_t,uint64_t),
    int32_t (*cancelled)(void*), void (*failure)(void*,const char*)) {
    return 0;
}

void horizon_input_preferences(int32_t mode, int32_t hud) { inventory_mode = mode; show_hud = hud; }
void horizon_gyro_motion(double x, double y) {}
int32_t horizon_addon_action(int32_t op, const char *path, const char *arg,
    void (*failure)(const char*)) {
    failure("Simulator: native addon installer is not linked");
    return 0;
}
