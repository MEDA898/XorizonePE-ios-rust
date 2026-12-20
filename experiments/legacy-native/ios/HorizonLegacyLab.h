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
uint8_t hpelab_save(HPELabSession *);
void hpelab_close(HPELabSession *);
// Borrowed buffers remain valid until the corresponding pack is closed.
typedef struct HPELabPack HPELabPack;
HPELabPack *hpelab_pack_open(const char *selected_path, uint8_t *status);
const uint8_t *hpelab_pack_tiles(const HPELabPack *, size_t *side, size_t *layers, uint32_t *mask);
const uint8_t *hpelab_pack_audio(const HPELabPack *, uint8_t material, uint8_t action, size_t *len);
void hpelab_pack_close(HPELabPack *);
void hpelab_texture_mask(HPELabSession *,uint32_t mask);
uint8_t hpelab_changed_material(const HPELabSession *);
uint8_t hpelab_ground(const HPELabSession *);
#endif
