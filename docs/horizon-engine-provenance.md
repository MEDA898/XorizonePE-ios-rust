# Horizon engine provenance review

Build 40 (`dae967ff1e51c5dd123e294be8c9a4e4f4258647`) uses the iOS engine at `meehandaniel4/horizon-iOS@69462f01ee04c2d1040eb553fdbfc70217f71ff3`. Its iOS client directly depends on horizon-core and horizon-world. Both questioned modules are declared in those crates. This is a source and build-graph check, not an inspection of final linked symbols.

| Module | Original Horizon replacement | Status against the iOS pin |
| --- | --- | --- |
| Math (`jmath.rs` and companion files) | [Horizon #11944](https://github.com/horizon-rust/horizon/pull/11944), merge `97c9d1a14ff52ea0adcf88420fede8cc337dfbf0` | Existing Rust source contexts checked by text comparison; separate notice hunk needs a manual merge. Include new fdlibm module and Sun notice. |
| Map (`java_hash_map.rs`) | [Horizon #12043](https://github.com/horizon-rust/horizon/pull/12043), merge `ec298576f66b0600c0172dac1c56b70c7f135f82` | At least one source context differs. Do not blindly apply the patch or replace the file without checking fork-only changes and its callers. |

The upstream root LICENSE at both merge commits is MIT. The replacement fdlibm module also includes a separate Sun notice. Keep the upstream notices verbatim and append rather than overwrite the fork's existing notices. The current upstream tree has since changed licensing; do not assume the same license applies to files from current main.

Next: review and port the two narrow historical changes, run the focused core/world tests and one arm64 iPhone packaging run, then verify the notices inside the packaged IPA. Check the actual contents of enabled optional components and the separate Orbital integration as part of the same release review. This note does not modify the engine, validate the entire release, or change any public download.
