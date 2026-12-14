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
