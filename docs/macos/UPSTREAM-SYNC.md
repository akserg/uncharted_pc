# Upstream syncs

Merges of Supermedo/uncharted_pc `main` into the macOS port. Newest last.

## Sync 1 (2026-12-07)

Range: `bbd1b3a..8b6877b` (0.3.12 to 0.3.16, 80 commits), merged on branch `macos-sync` from `macos` at `da34401`.

| Commit | What |
|---|---|
| `ad1d9dd` | merge, with the Darwin build and test fixes below |
| `1aabd02` | no LDS out-of-range sink when it would pass Metal's threadgroup limit |
| `a62e7f1` | clear the pipeline cache when the shader binary version changes |
| `5357661` | `run.sh` follows `run.py` |

### Conflicts (9 places, 7 files)

| File | Resolution |
|---|---|
| `build.sh` | upstream's new `ajm-test`, compiled and run in our `cc`/`testpie` form; our content test kept |
| `buffer_cache.cpp` (1) | upstream's pieces / free runs / bound blocks; arena memory is allocated only with `sparse_arenas` |
| `buffer_cache.cpp` (2) | `BindsForArena` only with `sparse_arenas` |
| `buffer_cache.cpp` (3) | upstream's bind record, queued only with `sparse_arenas` |
| `vk_draw_pipe.h` | both includes (`bbport_frame_trace.h`, `bbport_wait.h`) |
| `vk_instance.h` | our `#include <limits>` kept |
| `vk_swapchain.cpp` | upstream's `Present(u64 latency_id)`, with our frame trace scope first |
| `vk_pipeline_serialization.cpp` | upstream's `ShaderBinaryVersion()`; macOS adds bit 5 (single-u32 LDS) in place of our old constant |
| `vk_rasterizer.cpp` | upstream's barrier code (skips stream buffers), then our `BB_WATCH_GPU_WRITE` range watch; upstream's one-address watch dropped |

Build and test fixes in the merge commit:

- `buffer_cache.cpp`: `std::min<VAddr>` in the readback guard (`VAddr` and `u64` are different types on Darwin).
- `buffer_cache.cpp`: `ReclaimArenaMemory` returns at once without sparse binding.
- `tests/test_pad.c`, `tests/replay_pad_log.c`: stub for `bbgpu_input_sample`.
- `tests/stub_runtime_quit.c` (new) on the seven test link lines that need it: upstream's `runtime_quit` lives in
  `src/probe.c`.

### Review of upstream changes that touch macOS code

| Change | On macOS | Done |
|---|---|---|
| `80e7136` video memory given back | would unbind and zero ranges of plain-buffer arenas | disabled without sparse binding |
| `18b8e17`, `7abee63` compute-ring raycaster, own queue | no spare graphics-family queue on MoltenVK, so the chain queue is off; the CPU ordering toggles (`AscSkipGfxWaits`, `AscLazyDrain`) are active. Our side queue is unchanged | nothing |
| `2f36920` 2 MB views | `_WIN32` only; POSIX gains counters and a `trywrlock` | nothing |
| `92460ee` red zone thunk reserve | `_WIN32` only; `red_zone.c` is not built | nothing |
| `81245c7` readback guard | works with the mach pool (reads the second view). Guards deferred landings only, not the synchronous `DownloadMemory` that round 7 saw, so it is no proven fix for the U3 crash. `BB_READBACK_GUARD=0` | nothing |
| `516e0ef` results written after the region lock | portable | nothing |
| `8ccffac` early submit | on under MoltenVK | measured below |
| `6be392d` LDS range check | the sink made U1 shader `9bd0e806` need 32776 bytes of threadgroup memory: assert on loading a save | `1aabd02` |
| `6be392d` and shader `1c957b01` | does not fix it here: with it enabled, 763 NaN downloads in 2 minutes | skip list unchanged |
| `9c497e2` wave-step barriers | only with `needs_lds_barriers`, which MoltenVK does not set | nothing |
| shader binary version (14, 15) | old pipeline keys revived by newer shaders: U2 asserted after the collection menu | `a62e7f1` |
| PGO (`gpu/CMakeLists.txt`, `build.sh`) | Darwin keeps `BB_PGO=off`; `pgo/merged.profdata` is not used | nothing |
| `f20edbb` fixed subgroup size | may be requested on MoltenVK; no errors seen | nothing |
| `acd4e0c` low latency | no Reflex or Anti-Lag on MoltenVK: inactive | nothing |
| `bbport_wait.h`, `SharedFirstMutex` | `std::atomic::wait` outside Windows | nothing |
| `4da203a` `runtime_quit` | every exit flushes the pipeline cache; the game switch works | nothing |
| guest code patches | byte patches apply (job worker idle wait, job descriptor guard, U2 convoy sink). Thunk-based ones (U1 physics fix, follow camera, job wait) stayed off: no thunk memory near the image | closed in M7 round 10 (`c4729bd`) |

### `run.sh`

- `BB_JITTER_PS` default `f614041e,b2a42acf,1a08df2d`.
- `BB_COPY64_EOP_READBACK=1` for Uncharted 3 unless the caller set it; unset for the others.
- `BB_READBACK_SMALL_GATE` only if the caller set it.
- The `Game uN:` line shows all three.
- A missing executable gives upstream's "No <file> in <game>" message, in checkout and packaged mode and after a switch.
  `eboot.bin` is never started in place of a missing `big2`/`big3`. Upstream's collection folder detection serves
  `BB_GAME_DIR_U1/U2/U3`, which `run.sh` does not have.
- `packaging/macos/package.sh` needed no change: the four copied scripts import nothing new.

`tools/macos/bench.sh` still sets `BB_JITTER_PS=f614041e` itself.

### Verification

All runs on copies of `user/`. Evidence: `out/bench/m7-sync-evidence/`.

| Run | Result |
|---|---|
| Gate | pass |
| U1, collection menu to the cargo ship | 60 fps, 58 guest threads, no `mvk-error`, no assert; frames match round 4 |
| U2, switch from the menu, "Locomotion" | 33 fps against about 20 with the pre-merge package on the same save; 72 guest threads; frames match |
| U3, Cartagena, round 9 scene | about 47 fps against 30 in round 9; 256 guest threads; no errors; frames match |
| U3 download watch | 43 NaN downloads in about 5 minutes, about 8 a minute as in round 9, all one dword of a 10320-byte range; no readback guard line |

### Early submit

U1 chapter 13 benchmark route, 3 runs each (`/check bench`, one uncounted warm-up).

| | mean fps (runs) | median | frames of 33 ms or more (runs) | median | process CPU |
|---|---|---|---|---|---|
| default (on) | 59.99, 59.97, 60.00 | 59.99 | 4, 2, 2 | 2 | 214-225 % |
| `BB_EARLY_SUBMIT=0` | 59.99, 59.98, 59.99 | 59.99 | 7, 8, 7 | 7 | 203-204 % |

Decision: keep upstream's default (on). It is not worse on macOS: same frame rate, fewer hitches, about 10 points more
CPU.

### Package

`packaging/macos/package.sh` built `uncharted-macos-5357661-dirty.zip` (21 MB). U1 from the unzipped copy under `/tmp`
reached the presenter line and ran at 60 fps with no `mvk-error`.

### Open points

- The U3 crash at `0xd9d117` is neither reproduced nor shown fixed.
- U3 cloth is still skipped: M7 round 12 retested all four solvers with the LDS barriers and none draws right.
- Closed in M7 round 10 (`c4729bd`): thunk-based guest patches did not install on macOS (`near_image_memory` returned
  NULL outside Windows; Linux still does).
- Closed in M7 round 11 (`d1e6d45`): the LDS barrier pass, wave-step barriers included, was inactive on MoltenVK. It is
  now on by default there; it fixed the single-frame triangles in U3's desert. Round 12: it does not fix the skipped
  cloth solvers or U2's black guns with `BB_U2_FAST=1`.
- Upstream's pipeline cache probably has the same stale-key problem on other platforms; the fix here is macOS only.
- The first start after this merge rebuilds the shader cache, so it stutters until the cache is warm again.

## Sync 2 (2026-12-26)

Range: `8b6877b..ba90f22` (0.3.16 to 0.3.17), merged on branch `macos-sync2`.

| Commit | What |
|---|---|
| `dbc6f4d` | merge, with stubs for the two pad tests. Alone it crashes Uncharted 1 at start; take it with `15e201f` |
| `15e201f` | `cf_worker_index` reads the guest TCB through `gs` on macOS (the Uncharted 1 start segfault) |
| `6b7fd9e` | a `.DS_Store` in the cache folder no longer blocks the old-cache clean-up |

### Conflicts (12 places, 9 files)

| File | Resolution |
|---|---|
| `shared_memory_range_pass.cpp` (1) | upstream's `#include <atomic>` |
| `shared_memory_range_pass.cpp` (2) | our LDS logic on MoltenVK, upstream's elsewhere |
| `vk_compute_pipeline.cpp` (1) | both includes |
| `vk_compute_pipeline.cpp` (2) | upstream's code, our frame trace scope before it |
| `vk_graphics_pipeline.cpp` | upstream's `PipelineBinaries::CreateGraphics`, our trace scope before it |
| `vk_pipeline_serialization.cpp` (1) | upstream's version 16 plus our macOS bits |
| `vk_pipeline_serialization.cpp` (2) | both log lines |
| `vk_rasterizer.cpp` | our `#endif` and upstream's vertex stride call |
| `bbport_overlay.cpp` | upstream's new menu; our F10 handling is kept |
| `runtime.h` | both sets of declarations |
| `runtime_mutex.c` | upstream's zeroed block, from our low allocator |
| `runtime_pad.c` | upstream's block, then our heap check hook |

### Review of upstream changes that touch macOS code

| Change | On macOS | Done |
|---|---|---|
| `77ae383` LDS sink | not equivalent to ours: ignores wave scratch and drops load checks | ours kept on MoltenVK |
| `41009c8` ballot | used by our wave32 lowering | merged; no visible cloth change claimed |
| `9faefc9` 64-lane subgroups | MoltenVK has none | no change |
| `903d4b1` single stores up to 64 bytes | could in principle be the U3 heap writer; not shown | merged |
| `52bb602`, `4e2646d`, `24889c7`, `52e4006`, `4db835b` cache | works | 256 MB walker buffer and warnings kept |
| `7f8863e`, `c840796` pipeline binaries | MoltenVK lacks the extension; logged as off | nothing |
| `fee2c06` hooks keep registers | hooks install and run | nothing |
| `a20861a`..`aacf9ef` menu | works: pages, a save copy, checkpoint jumps (U1, U2, U3) | F10, Insert, L3 + R3; no clash with F8, F9 |
| `96c0bdc` TSC measurement | portable code; accuracy under Rosetta not verified | nothing |
| `b3ee790` job counters | Uncharted 1 segfaulted at start | `15e201f` |
| mutexes, rwlocks, thread keys, file reads, `ede916e` | no problem seen | nothing |
| `0711914`, `576f9bb`, `f849820`/`5dca06d`, `019238f` hooks | the U1 ones install; one "(output)" variant is not found on 1.02 | nothing |
| `f633f4c` exposure fix | portable shader change | nothing |
| `ad1b066` vertex stride 0 | behaviour on MoltenVK not verified | nothing |

### `run.sh`

No changes: upstream added no per-game defaults.

### Verification

All runs on copies of the user data.

| Run | Result |
|---|---|
| Gate, with both fixes | pass |
| U1 bench route, 1 run (`/check bench m7-sync2b`) | 59.98 fps, p99 16.69 ms, process CPU 230 % (reference 216 %; early-submit runs of sync 1: 214-225 %), peak 11407 MB |
| First start of the packaged app on the owner's data | "Preparing the game" panel from 6.8 to 12.1 s, first frame at 11.8 s after `open`; 18647 old cache files removed in 0.7 s |
| U1 gameplay of that start, minutes 1 to 5 | frames over 34 ms: 6, 7, 4, 4, 1 (3 over 100 ms in minute 1, worst 417 ms). Frames over 33 ms, which includes single missed vblanks: 20, 10, 10, 184, 337 |
| The same counts on the warm bench route (209 s) | 0 over 34 ms, 4 over 33 ms |
| U2 war zone ("Urban Warfare"), about 11 minutes over 6 checkpoints, then 2 restarts | `shaders.pack` 35 MB, 847 of 851 pipelines preloaded in 1.6 s, "SRT walker code after the preload: 4.89 of 256 MB", first frame after 2.7 and 2.6 s. Footprint 13.6 GB at the end of play |
| U2 speed, war-zone route, four passes | 45.5/47.8/47.6/45.0 fps before the merge, 42.6/43.9/45.2/46.6 after; the ranges overlap |

Minutes 4 and 5 of the first-start run were scripted movement after the recorded route had ended; their 33 ms frames
were not investigated. The walker figure comes from a pack much smaller than the one that filled 32 MB in M7 round 15
(4435 pipelines).

### U3 with the cloth solvers on (`BB_SKIP_SHADERS= BB_GPU_MERGE=1`)

- Jackets and satchel looked right; awnings and scarf were not seen well enough to judge.
- No NaN downloads in 180 s at the market, in any of three runs.
- Soak of 31.4 minutes with the heap checker: 0 corruptions, 0 crashes. Laps 3 and 4 of 14 stayed in the menu; its 265
  spike detections are not reviewed.
- One desert run, after a market visit, had a large brown triangle flashing beside Drake on alternate frames for about
  a minute. Two later runs without the market visit and the default settings had none. Two more runs in the same order
  (market, then desert) did not reproduce it: 0 spikes in 6 x 30 s of desert each. The shader or draw is not known.

**Decision: the default stays** (the four solvers skipped, GPU merge off).

### Package

The zip is built from the tree with the docs commit; see the release for its name and checksum.

### Open points

- TSC measurement accuracy under Rosetta: not verified.
- Vertex stride 0 on MoltenVK: not verified.
- `903d4b1` has not been shown to be the U3 heap writer.
- The brown triangle in U3 with the solvers on.
