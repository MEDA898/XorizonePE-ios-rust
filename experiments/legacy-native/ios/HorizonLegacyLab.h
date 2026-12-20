#ifndef HPE_LEGACY_LAB_H
#define HPE_LEGACY_LAB_H
#include <stdint.h>
#include <stddef.h>
// Serialize access. The sandbox root must be an existing absolute UTF-8 path.
// Copy the mesh before the next operation. Close exactly once after saving.
typedef struct HPELabSession HPELabSession;
HPELabSession *hpelab_open(const char *root, uint64_t id, int64_t seed, uint8_t create);
// Names are UTF-8 metadata. The storage key is always the numerical ID.
HPELabSession *hpelab_open_named(const char *root, uint64_t id, int64_t seed, uint8_t create, const char *title);
size_t hpelab_world_title(const char *root, uint64_t id, uint8_t *bytes, size_t capacity);
// Read-only. Details contain first chunk X, first chunk Z, substituted cell count.
HPELabSession *hpelab_preview_region(const char *path, int32_t *details, size_t count);
// Seat zero is the host. A nonzero seat is a process-local simulation index.
uint64_t hpelab_attach_guest(HPELabSession *);
void hpelab_detach_guest(HPELabSession *, uint64_t seat);
uint8_t hpelab_step(HPELabSession *, uint64_t seat, float seconds, float right, float forward, float yaw, float pitch, uint8_t jump);
uint8_t hpelab_camera(const HPELabSession *, uint64_t seat, float *six_floats, size_t count);
uint8_t hpelab_edit(HPELabSession *, uint64_t seat, uint8_t material);
// 384 floats request 32 boxes, 768 request the full scene (64 boxes). Returns box count.
size_t hpelab_instances(const HPELabSession *, uint64_t seat, float *data, size_t count);
const uint32_t *hpelab_mesh(HPELabSession *, size_t *word_count);
// Borrowed until next mesh-chunk call. A chunk uses local X/Z corners 0...16.
size_t hpelab_mesh_chunk_count(const HPELabSession *);
const uint32_t *hpelab_mesh_chunk(HPELabSession *, size_t slot,
                                  int32_t *origin_x, int32_t *origin_z, size_t *word_count);
uint8_t hpelab_save(HPELabSession *);
void hpelab_close(HPELabSession *);
// Borrowed buffers remain valid until the corresponding pack is closed.
typedef struct HPELabPack HPELabPack;
HPELabPack *hpelab_pack_open(const char *selected_path, uint8_t *status);
uint8_t hpelab_pack_validate_texture_overlay(const char *overlay_path);
HPELabPack *hpelab_pack_open_overlay(const char *selected_path, const char *overlay_path, uint8_t *status);
const uint8_t *hpelab_pack_tiles(const HPELabPack *, size_t *side, size_t *layers, uint32_t *mask);
const uint8_t *hpelab_pack_audio(const HPELabPack *, uint8_t material, uint8_t action, size_t *len);
// RGBA, six panorama faces, ASCII grid, Horizon logo, normal and pressed controls, Cyrillic grid.
const uint8_t *hpelab_pack_title(const HPELabPack *, size_t index, size_t *width, size_t *height);
void hpelab_pack_close(HPELabPack *);
void hpelab_texture_mask(HPELabSession *,uint32_t mask);
uint8_t hpelab_changed_material(const HPELabSession *);
uint8_t hpelab_ground(const HPELabSession *);

// Native region-oracle copy API. The caller retains access to a selected
// read-only source for the lifetime of the handle. Writes use app_support.
typedef struct HPELabNativeSession HPELabNativeSession;
typedef struct HPELabNativeMeshView {
    int32_t origin_x;
    int32_t origin_z;
    const uint32_t *words;
    size_t word_count;
} HPELabNativeMeshView;
uint8_t hpelab_solo_seed(const uint8_t *text, size_t length, int64_t random_seed, int64_t *result);
// For a new world pass NULL,0. Reopen with exactly five doubles (XYZ, yaw, pitch).
HPELabNativeSession *hpelab_solo_open(const char *support, uint64_t world_id, int64_t seed,
    uint8_t radius, const double *view, size_t count);
// Flags 0 = original Horizon, otherwise 16 | flat(1) | structures(2) | caves(4) | starter chest(8).
HPELabNativeSession *hpelab_solo_open_config(const char *support, uint64_t id, int64_t seed,
    uint8_t radius, const double *view, size_t count, uint8_t flags);
// One restore on open. Flags = gathering(1) | local grant(2) | unclaimed chest(4).
uint8_t hpelab_bag_restore(HPELabNativeSession *,uint8_t flags,const uint16_t *pairs,size_t words);
// First word is the chest flag, then (wire, count) pairs. Zero means error.
size_t hpelab_bag_snapshot(HPELabNativeSession *,uint16_t *out,size_t capacity);
uint8_t hpelab_bag_action(HPELabNativeSession *,uint8_t action,uint16_t target);
int32_t hpelab_native_cell(const HPELabNativeSession *, int32_t x, int32_t y, int32_t z);
HPELabNativeSession *hpelab_native_open_copy(const char *app_support, const char *snapshot_world,
    uint64_t world_id, int64_t seed, uint8_t radius, double x, double y, double z);
// Step: 0 failure, 1 accepted, 2 accepted with edit.
uint8_t hpelab_native_step(HPELabNativeSession *, double dt, double right, double forward,
    double yaw_delta, double pitch_delta, uint8_t jump, uint8_t action, uint16_t id,
    uint8_t metadata);
uint8_t hpelab_native_camera(const HPELabNativeSession *, double *output, size_t capacity);
// Revisions are unique within one session. Zero means invalid index.
uint64_t hpelab_native_mesh_revision(HPELabNativeSession *, size_t index);
// Pass a 768-float buffer. Returns at most 64 boxes of 12 floats each.
size_t hpelab_native_instances(const HPELabNativeSession *, float *boxes, size_t count);
uint16_t hpelab_native_changed_id(const HPELabNativeSession *);
size_t hpelab_native_chunk_count(const HPELabNativeSession *);
// View words must be copied before another mesh call or close.
uint8_t hpelab_native_mesh(HPELabNativeSession *, size_t index, HPELabNativeMeshView *output);
// Signed native pack mapping. C layout matches Rust repr(C).
typedef struct HPELabNativeMaterial {
    uint16_t id;
    uint8_t metadata;
    uint8_t slot;
    uint8_t opaque;
} HPELabNativeMaterial;
uint8_t hpelab_native_materials(HPELabNativeSession *,const HPELabNativeMaterial *,
    size_t count,uint32_t pack_mask);
uint8_t hpelab_native_save(HPELabNativeSession *);
void hpelab_native_close(HPELabNativeSession *);
size_t hpelab_pack_choices(const HPELabPack *);
size_t hpelab_pack_choice(const HPELabPack *, size_t index, uint16_t *row, size_t words, uint8_t *title, size_t bytes);
uint8_t hpelab_native_palette(HPELabNativeSession *, const uint16_t *records, size_t words, size_t layers);
#endif
