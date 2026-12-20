# Horizon for iPhone — internal legacy mode

This is an original Rust world and client with a partial 1.12.2 resource and region reader. It runs without a JVM. The production build and the 26.3 engine keep their existing entry points. The internal condition `HPE_NATIVE_LEGACY` is off in shipping builds. A compatible resource pack supplies data only. It does not supply a complete game implementation.

## Launch in Horizon

On macOS with Xcode, Swift 5 mode and the Rust target `aarch64-apple-ios`, run `bash build-horizon-host.sh` from this directory. It compiles the shared launcher, this Swift and Metal host and the Rust static library for iOS 17. Use `bash build-horizon-host.sh --link` only with the normal, prepared Horizon source workspace in `../../engine`. It places an unsigned internal executable under `target/horizon-host`. The build script does not package, sign or upload an app. The standalone `HPE_LEGACY_LAB_APP` entry is separate from this Horizon build.

1. In «Ресурсы игры», «Загрузить» manually requests the version-pinned package. The alternative «Импорт ZIP» accepts an authorized local archive. The launcher stores the accepted archive in a version-specific cache. Selecting «1.12.2 Rust» saves the choice. Play requires a successfully loaded package.
2. «Играть» uses the launcher splash and its orientation preference before showing the Horizon 1.12.2 title. «Одиночная игра» displays saved worlds. Select a row and play it, or double tap the row. Rename and reversible removal update the private index. Archived worlds stay on disk.
3. «Создать новый мир» opens a separate screen for the display name and play rules. Additional world options set a numeric or text seed, flat terrain, building placement and caves. An empty seed or numeric zero requests a random seed. Recreating a world copies its parameters into the creation form and generates a new world with the current generator.
4. Move with the stick and gestures. Tap a quickbar slot or press 1–9. The F3 button or key shows the position, current chunk, resident count and frame rate. «Сохранить и выйти» returns to the world list after a successful save. Backgrounding attempts a save. No import or multiplayer shortcut is part of this route.

The title settings use the existing Horizon HUD editor, layout, sensitivity, gyroscope, frame cap and render scale. The optional local field of view, brightness, sky, fog and two audio gains use the hpe.solo preference prefix. The world reads these values on entry. Weather, entity audio, music and full controller support are outside this implementation.

### Optional title images

The client reads a caller-supplied base package. It includes no game artwork. The paths below are relative to the unwrapped pack. Settings show unavailable or rejected images. Missing assets leave the original Horizon fallback visible.

| Path | Consumer |
| --- | --- |
| assets/minecraft/textures/gui/title/background/panorama_0.png through panorama_5.png | Six equally sized square faces from 16 to 512 pixels. The title uses a SceneKit environment and respects Reduce Motion. |
| assets/minecraft/textures/font/ascii.png | 16 by 16 grid for ASCII title text |
| assets/minecraft/textures/font/unicode_page_04.png | 16 by 16 grid for Cyrillic title buttons. Other screens retain system type. |
| assets/horizon/textures/gui/title/logo.png | Optional single-image Horizon header |
| assets/horizon/textures/gui/title/button.png and button_pressed.png | Optional normal and pressed backgrounds |

The last three files are independent Horizon extensions. The loader does not assemble the commercial title sheet, decode the widgets atlas, or implement full legacy glyph metrics. Available artwork in the actual user's archive has not been established.

## Resource format

Choose an unwrapped directory, a classic single-volume ZIP, or either with one `resources-1.12.2/` wrapper. A single `voxel-legacy-resources.json` must identify game version `1.12.2` and numeric data version `1343`. The game key can be `game_version`, `gameVersion`, `minecraft_version`, `minecraftVersion` or a string `version`. The data key can be `data_version` or `dataVersion`. Assets below `assets/minecraft/` are read selectively. No archive is unpacked. Metadata below `__MACOSX` is never used as game data.

* When present, `voxel-legacy-registries.json` must specify schema 1, version 1.12.2, protocol 340 and data version 1343. Each supported state round-trips through a 12-bit numeric ID, a 4-bit metadata value and `metadata_to_state`. The reader exposes at most 4,096 choices and 2,048 unique or reserved texture slices. Without this registry the fallback list covers stone, grass, dirt, cobblestone, oak planks, sand, oak logs and oak leaves. Blockstates resolve one matching unrotated variant. The reader follows model parents and named textures up to 16 levels, handles up to four coincident full cubes, per-face UV ranges, quarter-turn UV rotations and fixed grass or foliage tint. It requires one complete textured cube. Unresolved solid blocks render in neutral gray.
* The first square PNG frame is resampled to 32 × 32 RGBA. The Rust mesh assigns a texture-array slice to each face. Metal samples that slice with a nearest filter and alpha cutout. Model rotations, multipart geometry, animation, biome-specific colors and physically correct transparency are unsupported.
* The reader follows a bounded subset of `sounds.json` files and event aliases for break, placement and steps across stone, grass, gravel, wood and sand. It picks the first decodable mono or stereo Vorbis cue, up to three seconds and 512 KiB per file. AVAudioPlayer consumes PCM WAV data. Missing edit cues use original tones. Missing steps are silent. No streaming, music, ambient or creature sounds are included.
* Limits include 768 MiB per ZIP, 64,000 directory records, 32 MiB of central-directory data and 32 MiB of selected decompressed input. ZIP64, split archives, external namespaces, symlinks on selected paths and arbitrary asset scripts are unsupported.

## Worlds and isolation

The launcher path uses a moving 5 × 5 window of 16 × 16 × 256 columns at signed world coordinates. On a boundary edit, the renderer replaces the geometry for the touched column and its affected neighbors. The generator uses independent seed-based climate bands, hills, underground channels, groves and occasional wooden lookouts. Ground birds and marmots react to nearby players within their home chunks. The nearest animals share a 64-box draw budget. Existing Preview 33 worlds keep generator revision 1. Revision 2 adds terrain ridges, dunes, deeper caves, checks for tree support and selectable flat terrain and structures. This is an original Horizon generator. No Java parity is claimed.

Building allows free placement. Gathering uses a Rust-owned count table keyed by numeric block state. Placing a block costs one item only on success. Mining transfers the block to the table. An optional starter chest gives materials when broken. The local grant option adds 16 of the selected material. The HUD offers available recipes for oak planks, sandstone and a workbench block, with no interactive crafting grid. The inventory holds at most 4,096 distinct states with a per-state count up to 9,999. Health, hunger, tools, hostile mobs, Java survival progression and other dimensions remain unimplemented.

Generated worlds have their own `Application Support/HorizonSolo/1.12.2` namespace. The ID-named JSON index stores the generator revision, rules, seed, display name, camera, quickbar, selection, items and starter chest status. Private `HorizonLegacyChunks/1.12.2/<id>` subdirectories inside it hold changed `.hpc` columns and animal snapshots. Each changed file is replaced separately on eviction or explicit save. Saves are not atomic across the entire world. Imported copies and the older standalone 64 × 64 development saves retain separate storage. The generated save format cannot be opened as vanilla Anvil.

## Build and verification scope

Run the locked release build followed by bash check-solo.sh --creation to run the focused Linux Swift and Rust scenario using generated images. The scenario exercises the launch adapter, optional art, profile values, inventory, rules, old record loading and terrain determinism. It compares output between Horizon worlds only. No device UI interaction occurs.

`cargo build --locked --release` followed by `bash check-solo.sh` runs the host-side Swift and Rust play route using disposable, self-generated ZIP data. This exercises text and numeric seed input, a material above ID 255, texture layers above 255, editing across x = −1 and x = 0, chunk eviction, camera, animal motion, quickbar and reopen. It does not run UIKit. Compile the iOS static library with `IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo build --locked --release --target aarch64-apple-ios`. Xcode and an Apple device are still required to verify application linkage, signed package delivery, Metal presentation, real audio and controls. No Java reference-world match is claimed.

The pinned Rust dependencies include fastnbt 2.6.3, serde, serde_json 1.0.157, flate2, png 0.18.1, lewton 0.10.2 and zip 4.6.1. fastanvil 0.32.0 remains a test dependency. Cargo.lock records the exact versions. These sources reference crates directly and include no third-party resource files. Retain each dependency's license and required notices if distributing compiled code. The Apple host reuses this project's TouchProfile and its original Metal setup.
