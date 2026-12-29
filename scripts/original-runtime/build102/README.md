# Horizon PE C42 + Main FPS (source candidate, no IPA)

Exact B101 commit 120f7acbc4ea9001a16e577173c318135b102162 tree a95d986b770f87f90a2d9270a59e9c1d0755d66f. B101 already includes C40 + standalone FunTime diagnostic overlay. C42 source archive SHA 6a911177c0a60f0b2da023097340e876ed465879fc5d1b8b3f49574433c526fa. Main FPS kit SHA ee5f35aaa5ea2dd4f042dd35977688f82971ce1d593ea16d8d21fe9ec0f3ac50. Do not separately reapply FunTime diagnosis, C34–C40, or optional Sky.

## Staging and reversal
Use only disposable exact fully staged B101 after all existing gates. Verify SHA256SUMS. Apply C41/C42 using c41-c42/apply.py STAGE check/apply/verify, preserving all 119 checks. Then fps-main/apply.py STAGE check/apply/verify, and fps-main/check_transition.py STAGE. Before any historical verification of B101, reverse fps-main first, then c41-c42; run existing historical checks, reapply C41/C42 and FPS in order and verify each. Do not bypass original manifest checks. Any new C43+ changes require fresh preimage review. Do not publish, push or compile merely from this archive.

## Adaptation
All 7 actual C41/C42 changed paths and all 6 render input hashes independently rebuilt; C41/C42 apply/reverse/reapply tested. Main FPS changes exactly 3 renderer files. 01 canvas and 03/04 non-gfx patches retain original post-hashes. Adapted gfx.rs preserves C42 selection and shared backdrop: full-frame fallback both while spatial and screen lenses coexist and on the shader-pack hand fallback. No shader changes; all three shader hashes remain exact. Combined unique 9 touched source paths reverse/reapply verified. Full 119-file gate retained for CI; full 119 locally materialized stage not independently rebuilt.

## Evidence
Linux CPU Vulkan Mesa llvmpipe, pinned Rust/wgpu probe; no iPhone, Apple Metal compiler/runtime or full production game replay. 76+96 RGBA pairs byte-identical C42 vs adapted main, including disjoint dual-lens transition, offscreen pane, shader-pack hand flag, near plane, clip/cover, ordinary full blur, radius/release/resize/grade, glyphs. Synthetic probe invokes actual renderer expressions and graphics modules with synthetic scene; shader-pack actual hand pipeline not reproduced. 5/5 actual host unit tests both baseline/candidate; 128 actual C42 pass decisions; archived C41 143 frames/292 touches and C42 44 frames/58 touches audits rerun, C42 original brightness swing 9.16→0.20. No actual user-device FPS claim.

Main paired 14×19: ordinary menu 9.912→8.467 ms 14/14 faster; pinned 9.409→5.513 ms 14/14; offscreen 8.749→1.223 ms 14/14; edge 9.767→5.511 ms 14/14; pinned+100+sky0 12.040→7.913 ms 14/14. HUD-only mixed: first HUD100+sky0 3.295→3.501ms 4/14, independent reverse 32-pair 3.266→3.148ms 18/32 (regression not reproduced); no-sky HUD100 reverse round 2.408→2.554 ms 10/32, opposite initial sample. Canvas-only 01 focused HUD100+sky0 2.948→2.926ms 17/32, no sky 1.903→1.884ms 17/32. No stable comparable closed-menu regression, no guarantee.

02 experimental Sky was independently tested on separate copy against same main (two 32×5 runs, exact 172 RGBA pairs and 5/5). Sky-enabled scenes improved but disabled-sky control p50 worsened 0.556→0.585ms and 0.564→0.576ms, while other controls mixed. Under strict no-regression criterion and unknown Metal, 02 remains EXCLUDED. This archive contains no 02 source patch.

## Device acceptance
Same iPhone/world/resolution/temperature, unchanged C42 appearance, reopen from pinned view at center/edge/offscreen, pack-owned hand, ordinary menu, release/resize/radius, multiple lenses, 1/100 HUD panels, all six original sky presets, 30s A/B frame intervals p50/p95/p99 and thermal state. No public release authorized.
