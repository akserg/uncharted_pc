# M6 — Ship

## Goal
A zip that a macOS 15.4+ user can unpack and run.

## Preconditions
- M5 done.

## Tasks
1. `run.sh`: export `ROSETTA_ADVERTISE_AVX=1` on Darwin (Rosetta reads it at launch). Make it work on Darwin (BSD `sed`/`readlink` differences, `arch -x86_64`
   not needed for a native x86_64 binary — Rosetta picks it up automatically).
2. Packaging: `packaging/macos/package.sh` producing `dist/uncharted-macos/` with `bb-probe`,
   `gpu/libbbgpu.dylib`, bundled `libMoltenVK.dylib`, `libSDL3.dylib`, `libvulkan.dylib` and the other
   `$BB_DEPS` dylibs (`otool -L` walk, `install_name_tool` to `@loader_path`), `licenses/`, `run.sh`.
   No DLSS/XeSS/FSR4 binaries.
3. `.app` bundle (optional for first release): `Info.plist`, `LSMinimumSystemVersion 15.4`,
   `LSArchitecturePriority x86_64`, `LSEnvironment` → `ROSETTA_ADVERTISE_AVX=1` (verify it takes effect; else a tiny launcher that re-execs `bb-probe` with it); entitlements `com.apple.security.cs.allow-jit`,
   `com.apple.security.cs.allow-unsigned-executable-memory`, `com.apple.security.cs.disable-library-validation`;
   `codesign --force --deep --sign - --entitlements ...`. Ad-hoc signing is enough for a GitHub release;
   note the Gatekeeper right-click-Open step in the README.
4. `docs/MACOS_BUILD.md` (user-facing, sibling of `LINUX_BUILD.md`): requirements, Vulkan SDK + `scripts/macos/build-deps.sh`, build,
   run, known problems, the Rosetta sunset note.
5. Test on a clean user account (or second Mac): unpack, run, reach the menu.
6. Rebase `macos` onto current `upstream/main`; open a draft PR to upstream with the milestone docs
   linked, or keep it on the fork if upstream doesn't want it — record the decision.

## Acceptance
- Clean-machine test passed.
- `docs/MACOS_BUILD.md` exists and is accurate.
- Release zip attached to a GitHub release on the fork.

## Result

### Tasks 1 and 4 (2026-11-15, branch `macos`)

| Task | State |
|---|---|
| 1. `run.sh` works from any new terminal | **done**, commit `a104ddc` |
| 2. Packaging (`package.sh`, dylib bundle) | **done**, commit `0bede7e` (see "Task 2" below) |
| 3. `.app` bundle, signing | not started |
| 4. `docs/MACOS_BUILD.md` | **done**, commit in the docs commit that follows `a104ddc` (`git log -- docs/MACOS_BUILD.md`) |
| 5. Clean-machine test | not started |
| 6. Rebase onto upstream, PR decision | not started |

**Task 1.** The Darwin block of `run.sh` now defaults `VULKAN_SDK` (as `build.sh`; stops with a message if the folder
is missing), sets `VK_DRIVER_FILES` and `VK_ICD_FILENAMES` to `$VULKAN_SDK/share/vulkan/icd.d/MoltenVK_icd.json`
(only when the caller set neither; stops if the file is missing), defaults `BB_GPU_ID=0`, and prints
`macOS: VULKAN_SDK=..., MoltenVK ICD found, BB_GPU_ID=0`. Not set, because not needed: `DYLD_LIBRARY_PATH`
(binaries carry an rpath to `$VULKAN_SDK/lib`), `VK_ADD_LAYER_PATH` (validation stays off). The Linux path is unchanged.
Note: `vk_platform.cpp` only sets `VK_DRIVER_FILES` itself when an ICD json sits next to the executable; run.sh's
setting takes precedence, so a packaged build (task 2) must not rely on run.sh's SDK default.

Verification (clean environment, `env -i HOME PATH=/usr/bin:/bin:/usr/sbin:/sbin TERM`, `BB_GAME_DIR=.../CUSA02344
BB_EXE=u1 bash run.sh`). With `BB_TIMEOUT=40` the watchdog fired before the presenter line (GPU init was still
running, line 39 of `user/last_run.log`: `STOP: watchdog timeout`); with `BB_TIMEOUT=100` (exit 142 = the watchdog ending the run):
```
macOS: VULKAN_SDK=/Users/akserg/VulkanSDK/1.4.363.0/macOS, MoltenVK ICD found, BB_GPU_ID=0
GPU: device 0: Apple M4 Max, driverID Moltenvk, 1.4.2
GPU: window and Vulkan presenter ready; SDK 0x02508051, 1738 HLE symbols
Entering original x86-64 code at guest offset 0x350d70
Runtime: guest thread 'NdJobWorkerThread 0' created (stack=65536, prio=767)
```
No `ErrorIncompatibleDriver`. `GetInstanceLayers: Failed to query layer properties: Success` still appears (harmless
now). Gate: `CHECK PASS gate [1:40]`.

**Task 4.** `docs/MACOS_BUILD.md` written (sections: what this is and requirements, game files, one-time setup, build,
run, controls, controller stick fix, known limits, troubleshooting). Unverified: the exact names of the SDK
installer's components (the guide says only what to untick in general terms), and a from-scratch run of the guide on a
machine without the SDK/deps.

### Task 2 (2026-12-07, branch `macos`, commit `0bede7e`)

`packaging/macos/package.sh` (builds nothing; uses `out/`) writes `dist/uncharted-macos/` and
`dist/uncharted-macos-<git describe --always --dirty>.zip` (`ditto -c -k --keepParent`).

Layout (a deviation from the task list, which names `gpu/libbbgpu.dylib`: one flat `bin/` keeps every reference
`@loader_path/<name>`):

```
uncharted-macos/
  run.sh  README-macOS.txt
  bin/       bb-probe, libbbgpu.dylib, MoltenVK_icd.json ("./libMoltenVK.dylib"), libvulkan.dylib -> libvulkan.1.dylib
             libMoltenVK, libvulkan.1, libSDL3.0, libavcodec.60, libavformat.60, libavutil.58, libswscale.7,
             libswresample.4, libssl.3, libcrypto.3, libZydis.4.0, libZycore.1.4   (55 MB)
  scripts/   prepare.py, link_modules.py, link_libc.py, content_profile.py
  licenses/  30 files
```
At run time `out/`, `user/` and the `.ini` files appear next to `run.sh`. Zip: **21 MB**
(`uncharted-macos-0bede7e-dirty.zip`; `-dirty` comes from the local `fsr-vulkan` submodule change).

- Install names are `@loader_path/...`; all build-machine rpaths are removed; only `bb-probe` and `libbbgpu` get
  `@loader_path` (for `dlopen` by bare name). `strip -S`, then ad-hoc signing. The script fails on any other
  absolute reference, rpath, bad signature or non-x86_64 file.
- `dlopen`: the Vulkan loader and MoltenVK are bundled. Not bundled: RenderDoc, SDL3's EGL/GLES and Steam names.
- `run.sh` packaged mode is detected by `bin/MoltenVK_icd.json`; it neither needs nor reads `VULKAN_SDK`.
- The package needs the system `python3`, so the user needs Apple's Command Line Tools (`run.sh` checks).

Verification (zip unpacked under `/tmp`, `env -i HOME PATH=/usr/bin:/bin:/usr/sbin:/sbin TERM`, `BB_TIMEOUT=120`):
- every Mach-O: only `@loader_path`, `/usr/lib`, `/System` references; `codesign -v` passes.
- U1: `macOS: package, MoltenVK ICD bundled, BB_GPU_ID=0`, `GPU: window and Vulkan presenter ready`, guest threads;
  loader: `Found ICD manifest file .../uncharted-macos/bin/MoltenVK_icd.json`; no `ErrorIncompatibleDriver`.
- Loaded libraries (`lsof` on the running process, and `DYLD_PRINT_LIBRARIES=1` on `bin/bb-probe` started directly,
  because macOS drops `DYLD_*` when `run.sh` goes through `/bin/bash`): all from the package's `bin/` or the system;
  none from the SDK, `~/.local`, `/opt/homebrew`, `/usr/local` or the repository.
- U3: `Game u3: GPU_MERGE=0 ... SKIP_SHADERS=809864d3,4e4d676b,e0463cdf,1c957b01 (macOS default)`, presenter ready.
- Checkout mode (`BB_TIMEOUT=60 ./run.sh`): presenter ready. Gate: `CHECK PASS gate [0:17]`.
- These runs used the build before the commit; the zip rebuilt afterwards passed a U1 run (presenter, guest threads).

Unverified / open:
- Not run on another Mac or a clean account (task 5): this machine still has the SDK, `$BB_DEPS` and Homebrew on disk.
- macOS 15.4 itself (binaries say `minos 15.4`; tested on macOS 26 only). Quarantine removal on a downloaded zip.
- Gameplay, audio, video playback, controller and game switching were not exercised from the package.
- **The binaries contain build-machine paths, including the account name** (`__FILE__` strings in `libbbgpu`,
  configure paths in FFmpeg and OpenSSL). Rebuild with neutral paths before publishing if that matters.
- The MoltenVK and Vulkan-Loader license files are written by the script (Apache 2.0; the SDK ships none).
