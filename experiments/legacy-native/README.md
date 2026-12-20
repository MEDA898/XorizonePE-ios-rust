# Horizon for iPhone — internal legacy mode

This is an original Rust world and client with a partial 1.12.2 resource and region reader. It runs without a JVM. The production build and the 26.3 engine keep their existing entry points. The internal condition `HPE_NATIVE_LEGACY` is off in shipping builds. A compatible resource pack supplies data only. It does not supply a complete game implementation.

## Launch in Horizon

On macOS with Xcode, Swift 5 mode and the Rust target `aarch64-apple-ios`, run `bash build-horizon-host.sh` from this directory. It compiles the shared launcher, this Swift and Metal host and the Rust static library for iOS 17. Use `bash build-horizon-host.sh --link` only with the normal, prepared Horizon source workspace in `../../engine`. It places an unsigned internal executable under `target/horizon-host`. The build script does not package, sign or upload an app. The standalone `HPE_LEGACY_LAB_APP` entry is separate from this Horizon build.

1. In either launcher layout open «Ресурсы игры». In the experimental 1.12.2 card, «Загрузить» requests the existing version-pinned GitHub archive and verifies it in the separate cache. «Выбрать» rechecks the cached file and loads the supported assets. No automatic request runs on startup, Play or world access.
2. For licensed local assets, «Из Файлов…» selects a compatible ZIP or folder directly. The selection remains in memory until the user returns to 26.3 or closes the process. File access ends after decoding. Selecting again after a restart can reuse the cached download.
3. Check the texture and sound counts. After successful selection the launcher shows «1.12.2 Rust» and an experimental label. «Играть» opens the original title. Choose «Одиночная игра» to create a named world, optionally specify a signed 64-bit seed, or reopen a saved world.
4. Move with the stick, drag to look, jump, select a material and place or remove a block. «Сохранить и выйти» returns to the list after a successful save. Leaving the foreground also attempts a save. A failed save keeps the world open.
5. The read-only action «Выбрать копию региона .mca» opens one supported window from a separate file. «Закрыть просмотр» simply discards the in-memory view.

The existing Horizon settings supply touch positions, sensitivity, FPS cap, field of view, brightness, draw distance, render scale, sky, fog and battery preferences. The host reads these settings without rewriting the shared files. Gyroscope input, shader packs, weather, HDR and the full control set are outside this mode.

## Resource format

Choose an unwrapped directory, a classic single-volume ZIP, or either with one `resources-1.12.2/` wrapper. A single `voxel-legacy-resources.json` must identify game version `1.12.2` and numeric data version `1343`. The game key can be `game_version`, `gameVersion`, `minecraft_version`, `minecraftVersion` or a string `version`. The data key can be `data_version` or `dataVersion`. Assets below `assets/minecraft/` are read selectively. No archive is unpacked. Metadata below `__MACOSX` is never used as game data.

* Supported materials are stone, grass, dirt, cobblestone, oak planks, sand, oak logs and oak leaves. Blockstates resolve one matching unrotated variant. The reader follows model parents and named textures up to 16 levels, handles up to four coincident full cubes, per-face UV ranges, quarter-turn UV rotations and fixed grass or foliage tint. It requires one complete textured cube. Missing materials keep Horizon's original colors.
* The first square PNG frame is resampled to 32 × 32 RGBA. The Rust mesh assigns a texture-array slice to each face. Metal samples that slice with a nearest filter and alpha cutout. Model rotations, multipart geometry, animation, biome-specific colors and physically correct transparency are unsupported.
* The reader follows a bounded subset of `sounds.json` files and event aliases for break, placement and steps across stone, grass, gravel, wood and sand. It picks the first decodable mono or stereo Vorbis cue, up to three seconds and 512 KiB per file. AVAudioPlayer consumes PCM WAV data. Missing edit cues use original tones. Missing steps are silent. No streaming, music, ambient or creature sounds are included.
* Limits include 768 MiB per ZIP, 64,000 directory records, 32 MiB of central-directory data and 32 MiB of selected decompressed input. ZIP64, split archives, external namespaces, symlinks on selected paths and arbitrary asset scripts are unsupported.

## Worlds and isolation

Each new 64 × 64 × 256 world has seeded hills, trees, a starting pavilion, a timber bridge, dry valley and a vaulted hollow. Three ground birds flee from nearby players. Two marmots forage and flee. The eight-material palette, gravity, collisions and editing form a bounded building mode. Larger or streamed worlds, complete legacy generation, dimensions, survival, crafting, inventory progression, a full block and mob registry and remote multiplayer are absent. The existing local simulation slot opens no listener.

Writable worlds live under `Application Support/HorizonLegacyLab/1.12.2/worlds/<16-hex-id>/`. A display name is metadata in `level.dat` and never part of a path. Creation stages that gzip NBT header and `region/r.0.0.mca` together. Subsequent saves replace the private region atomically, including the player and wildlife state. Existing private saves without marmots retain their original terrain and actors. Foreign, extended or stale saves cannot be overwritten. One serial owner is required. Interrupted writes can leave hidden staging files.

A read-only region must have a canonical `r.X.Z.mca` name, be at most 256 MiB, and contain a complete 4 × 4 chunk window. The reader chooses the complete window nearest the region center, checks sector bounds and overlaps, and validates the selected records' coordinates, data version, sections and numeric Blocks, Data and Add arrays. Zlib and gzip records are limited to 1 MiB decompressed each. The viewer substitutes solid gray-purple cubes for unmatched IDs and metadata. It ignores external entities, inventories, lighting, simulation and the rest of the region. The preview has no save destination. Rust rejects edits, save and guest attachment. No source world is converted or migrated.

## Build and verification scope

`cargo build --locked --release` builds the local static library. `bash smoke-resource-play.sh` then uses Python 3, FFmpeg with libvorbis, Swift and disposable files to check synthetic ZIP decoding, the shared play route, material assignment, generated PCM, a named world, editing and reopening. It makes no network request. The earlier `check-ios.sh` checks only the standalone entry. Connecting the full launcher, typechecking Apple frameworks, compiling the Metal shaders, playing audio, actual touch behavior and backgrounding on iPhone require an Apple build and hardware.

The pinned Rust dependencies include fastnbt 2.6.3, serde, serde_json 1.0.157, flate2, png 0.18.1, lewton 0.10.2 and zip 4.6.1. fastanvil 0.32.0 remains a test dependency. Cargo.lock records the exact versions. These sources reference crates directly and include no third-party resource files. Retain each dependency's license and required notices if distributing compiled code. The Apple host reuses this project's TouchProfile and its original Metal setup.
