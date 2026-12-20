# Launcher artwork in the IPA

The iPhone packaging script copies **every PNG in Artwork/**, not just images shown on the default screen. It also copies `Assets.xcassets/AppIcon.appiconset/Icon.png` and generates two resized copies from it. Inventory of the review branch:

| Bundled asset | Evidence and release check |
| --- | --- |
| Artwork/Blossom.png | `Artwork/Backgrounds.md` records it as an original procedural render without reused game textures or screenshot pixels. Keep the provenance record. |
| Artwork/Orchard.png, Artwork/Twilight.png | Same source note records these as original procedural landscape renders. Keep the provenance record. |
| Artwork/Valley.png | Source note gives an earlier repository commit but does not state the original asset source or distribution terms. Verify or replace before public release. |
| Artwork/SplashLandscape.png, Artwork/SplashPortrait.png | Bundled by the wildcard; origin not established by the current Backgrounds note. Verify or replace before public release. |
| Assets.xcassets/AppIcon.appiconset/Icon.png | Current branded app icon. Review origin and approved brand when choosing final release name. |

Repository history traces Valley.png and the two splash images to [commit 66d91ffc](https://github.com/MEDA898/XorizonePE-ios-rust/commit/66d91ffc35cb58bd764d1111b7ffd1888102b569), titled “Package Horizon PE for iPhone with original artwork and IPA integrity checks”. This is a provenance lead rather than an individual artist credit or license for each file. No asset was changed in this audit.

This inventory describes what the packager copies; it is not legal clearance. It does not cover engine resources, extracted mod data, or downloaded game packages. A person's image imported from Files is described as local-only in Backgrounds.md, not distributed in the IPA. Do not treat an image as owned solely because it is in this repo.
