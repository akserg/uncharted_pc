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

### Task table, and tasks 1 and 4 (2026-11-15, branch `macos`; table updated 2026-12-13)

| Task | State |
|---|---|
| 1. `run.sh` works from any new terminal | **done**, commit `a104ddc` |
| 2. Packaging (`package.sh`, dylib bundle) | **done**, commit `0bede7e` (see "Task 2" below) |
| 3. `.app` bundle, signing | **done**, commit `e9b48b0` (see "Task 3" below); slow first start and its message: "Task 3c" |
| 4. `docs/MACOS_BUILD.md` | **done**, commit in the docs commit that follows `a104ddc` (`git log -- docs/MACOS_BUILD.md`) |
| 5. Clean-machine test | **done** 2026-12-13, owner test (see "Task 5" below) |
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

### Task 2b: no build-machine paths in the package (2026-12-07, branch `macos`, commit `378f7a9`)

**Found** (package of `cbabf67`; strings with `/Users/` or the user name):

| File | Strings | Source |
|---|---|---|
| `bin/libbbgpu.dylib` | 193 | `__FILE__`: 173 `gpu/shadps4`, 3 `gpu/shim`, 17 from protobuf sources in `$BB_DEPS/src` |
| `bin/libcrypto.3.dylib` | 10 | OpenSSL's `OPENSSLDIR`, `ENGINESDIR`, `MODULESDIR`, CT log list path |
| 5 FFmpeg libraries | 1 each | stored configure line (`--prefix=...`) |
| `bin/libvulkan.1.dylib` | 2 | LunarG's own build folder (`/Users/lunarg/...`), as shipped in the SDK |
| `README-macOS.txt` | 1 | the fork's address, `github.com/<owner>/uncharted_pc` |

No symbol table entry (`nm -ap`), install name, rpath or script held a path (Task 2 had already removed those).

**Fixed:**

- `build.sh` (Darwin only): `-fmacro-prefix-map` for the repository (becomes relative), `$BB_DEPS`
  (`/opt/uncharted-deps/`) and the rest of `$HOME` (`/opt/home/`). Debug information is not mapped.
- `build-deps.sh`: OpenSSL and FFmpeg are configured with `--prefix=/opt/uncharted-deps`, installed with `DESTDIR`, and
  their install names and `.pc` files are then pointed at `$BB_DEPS`. `nasm` is taken from `PATH`. The CMake and Make
  libraries get `-ffile-prefix-map`. FFmpeg links with `-headerpad_max_install_names`.
- `OPENSSLDIR` is `/private/etc/ssl`: macOS ships it, only root can write it, and it has `openssl.cnf` and `cert.pem`.
  The game's network code needs no configuration of its own.
- New default `BB_DEPS`: `~/.local/uncharted-x86_64-v2`. The old folder was not touched; the owner deletes it.
- `package.sh`: `strip -S -x` on the packaged copies, a leak check over every file, and `-dirty` only for tracked
  changes outside submodules. The last two rows of the table are allowed by exact string.
- `bench.sh` takes `BB_JITTER_PS` from `run.sh`.

**Verification:**

- Gate pass. The leak check passes on the new package and fails on the `5357661` package.
- `uncharted-macos-378f7a9.zip`, 20 MB. Every Mach-O in the unzipped copy: only `@loader_path`, `/usr/lib` and
  `/System` references, `codesign -v` passes.
- From the unzipped copy under `/tmp` in a clean environment: U1 into gameplay (cargo ship, 53 to 60 fps), U3 into
  gameplay through the collection menu and again to the presenter line; no `mvk-error`, no assert; all loaded libraries
  from the package or the system.
- Checkout mode: `BB_EXE=u1 BB_TIMEOUT=60 ./run.sh` reaches the presenter line.
- lldb attached to `out/bb-probe`: stopped at `vk_presenter.cpp:722` with source listed.
- U1 benchmark route (chapter 13, `/check bench m6r3-v2 1`): 59.99 fps, p99 16.68 ms, 0.01 % of frames over 20 ms,
  process CPU 212 %, peak 11366 MB. The three default runs of upstream sync 1 had 59.97 to 60.00 fps, 0.00 to 0.02 %,
  214 to 225 % and 11361 to 11379 MB (those used the old `BB_JITTER_PS`).

Open:

- The first start of the freshly unzipped copy took about 3 minutes to its first `PERF` line, later starts 12 s. The
  cause was not examined (a cold Metal shader cache is the guess). Found and fixed in task 3c.
- `docs/macos/README.md` still names the old `$BB_DEPS` default.
- Zips already in `dist/` from before this change still contain the paths: do not publish them.
- Network functions and video playback were not exercised with the rebuilt libraries.


### Task 3: the app (2026-12-08, branch `macos`, commit `e9b48b0`)

`package.sh` now also builds `Uncharted Collection.app`. The release zip holds the app and `README-macOS.txt`
(`uncharted-macos-e9b48b0.zip`, 21 MB). `dist/` also gets the app and, as before, the folder package.

```
Uncharted Collection.app/Contents/
  Info.plist                       io.github.akserg.uncharted-macos, min 15.4, games category, high resolution
  MacOS/uncharted-launcher         packaging/macos/launcher.m, arm64 + x86_64
  Resources/AppIcon.icns           drawn by packaging/windows/make_uncharted_icon.py
  Resources/uncharted-macos/       run.sh, bin/, scripts/, licenses/
```

Decisions:

- **Launcher: Objective-C, not a script.** A script cannot answer the "open" event of a second double-click (to bring
  the game to the front) and has no window server connection for its dialogs and Dock icon. The arm64 half runs
  without Rosetta, so it can report that Rosetta is missing. It uses `NSOpenPanel` and `NSAlert`, not `osascript`.
- **No `LSEnvironment`** (`run.sh` exports `ROSETTA_ADVERTISE_AVX=1`) and **no `LSArchitecturePriority`** (the
  launcher is native; `bb-probe` is x86_64 only).
- **Ad-hoc signature, no hardened runtime, no entitlements.** The game runs under Rosetta like this (checked below).
  The three entitlements of the task list only relax the hardened runtime, which matters with notarization.
- **Data:** `~/Library/Application Support/Uncharted Collection/` (`user/`, `out/`, the `.ini` files,
  `game-folder.txt`, `running.lock`). `run.sh` chooses it when it lies inside an `.app`; `BB_APP_DATA_DIR` overrides
  it and `BB_OUT_DIR` overrides the prepared files' folder. The checkout and the folder package are unchanged.
- The launcher runs `run.sh` with the package as the current folder, because "Apply and restart" runs `bash run.sh`.
- Required for a game folder: the Uncharted 1 files of `GAME_FILES.md`. Missing U2/U3 files only warn.
- On a failed run `user/last_run.log` is replaced by `user/launcher.log` (everything `run.sh` printed): `run.sh`
  starts `last_run.log` after preparing the game and does not stop if preparing fails, so the cause was missing.
- The launcher leaves the Dock once the game has its window; the game shows there as `bb-probe` with a generic icon.
- The icon needs Pillow on the build machine; `package.sh` installs it into `out/icon-venv` if `python3` has none.
- The leak check also allows the bundle identifier, which contains the account name.

Verification (macOS 26.7.3, zips unpacked under `/tmp`, data folders set with `open --env BB_APP_DATA_DIR=`; the owner's
`user/` and Application Support were not used):

- Gate: `CHECK PASS gate [0:20]`. Leak check passes over the app and the folder package.
- `codesign --verify --deep --strict`: `valid on disk`, `satisfies its Designated Requirement`; the 15 Mach-O files
  verify and reference only `@loader_path`, `/usr/lib` and `/System`. `spctl -a -vv`: `rejected` (expected).
- With a quarantine attribute, `open` shows: "“Uncharted Collection” Not Opened. Apple could not verify “Uncharted
  Collection” is free of malware..." with `Done` and `Move to Bin`. The app was translocated.
- Fresh data folder: the folder picker appears. The game folder was then given through `game-folder.txt`. Collection
  menu and U1 New Game into gameplay on the cargo ship (opening video played; 56 to 60 fps), driven with
  `BB_PAD_FILE`, seen through frame dumps. `cpuid avx=1`. Normal quit: exit code 0, no dialog. The app was still
  identical to the zip and verified.
- Second `open` while running: one launcher, one `bb-probe`, the game came to the front. `open -n`: "Uncharted
  Collection is already running". Quitting the launcher ends the game.
- Empty folder: "Game files are missing", listing the six files. Empty files with the right names: "The game stopped
  with an error", and `last_run.log` holds the preparation error.
- Option held while opening (synthetic key event): the picker appears although a folder is saved.
- The app's `run.sh` from a shell (temporary `HOME`), the folder package and the checkout reach the presenter line.
- The `e9b48b0` zip: 60 fps at the first screens, quit, signature still valid. The gameplay run used an earlier build
  of the same session; later changes were in the launcher only.

Unverified:

- No screenshot of the dialogs (this terminal has no Screen Recording permission). Their texts were taken from the
  launcher's stderr and, for Gatekeeper, from accessibility.
- Nothing was clicked in the launcher's dialogs or the picker: choosing a folder, "Show Log", "Install" and the other
  buttons. The Rosetta, Command Line Tools, Intel, old-macOS and "not all three games" dialogs never appeared.
- "Open Anyway" and a run after it, including whether macOS then lets the bundled programs start without removing the
  quarantine attribute.
- "Apply and restart" and switching games from the app. A clean account or second Mac (task 5), and macOS 15.4.

### Task 3b: the game never outlives the launcher (2026-12-13, branch `macos`, commit `2ffbcd6`)

**Problem** (round 5): `SIGTERM` to the launcher left `bb-probe` running. The launcher had no handler for it, so it
died at once, and the game is in its own process group.

**bb-probe on `SIGTERM`** (unchanged). `probe.c` installs no handler; SDL does when the window is created, and turns
`SIGTERM` and `SIGINT` into `SDL_EVENT_QUIT`. That is the path of closing the window: it prints `Window closed (...)`,
flushes the shader cache and saves the driver's pipeline cache (`vulkan_driver.vkc`, if it changed since the last
periodic save), then `_Exit(0)`. It does not wait for a save-data write in progress (closing the window does not
either; only "Quit game" in the settings overlay does). Before the window exists, and on `SIGHUP`, the process just
dies, so the launcher only ever sends `SIGTERM`.

**Fixed:**

- `launcher.m`: on `SIGTERM`, `SIGINT`, `SIGHUP` (handled off the main thread, so a dialog does not block them) and in
  `applicationShouldTerminate` (Quit, log out, shut down) it sends `SIGTERM` to `run.sh`'s process group, waits up to
  5 s for the group to empty, then sends `SIGKILL`.
- Launcher killed by `SIGKILL` or crashing: a second copy of the launcher binary (`--watch <launcher pid> <group>`, its
  own process group) waits for the launcher to exit with kqueue `NOTE_EXIT` and does the same. After a normal run the
  group is already empty and it exits.
- `run.sh`: `tee` ignores `HUP`, `INT` and `TERM`. Without this the group signal killed `tee` first: the last lines
  were lost and `bb-probe` could get `SIGPIPE` before saving its cache. The same applied to Ctrl+C in a terminal.

**Verification** (gate `CHECK PASS gate [0:54]`; a copy of the `e89dc7b` app under `/tmp` with the new launcher and
`run.sh`, re-signed; its own data folder; U1 at the first screens):

| Ended by | Nothing left after | Log |
|---|---|---|
| `SIGTERM` to the launcher | 0.2 s | ends with `Window closed (...)` |
| `osascript -e 'quit app "Uncharted Collection"'` | 0.2 s | the same; `vulkan_driver.vkc` written in the second of the quit |
| `SIGKILL` to the launcher | 0.2 s (the watcher) | the same; cache written in the second of the kill |
| The game window's close button | 0.6 s | the same; `run.sh ended with exit code 0`, no launcher or watcher left |
| `SIGTERM` or `SIGKILL` to the launcher, game made to ignore `SIGTERM` (`trap "" TERM` added to the test copy's `run.sh`) | 5.3 s | `the game is still running after 5 s; killing it` |
| `SIGHUP` with the folder picker up | at once | |
| `SIGINT` to the group of `run.sh` started from a shell | at once | `run.sh` exit 0, `Window closed (...)` |

A second `open` while the game ran still brought it to the front. Not tried: a real log out or shut down, Cmd-Q and
the Dock menu (the same `applicationShouldTerminate` as the `osascript` quit), "Apply and restart" (it replaces
`bb-probe` with `bash run.sh` in the same group), and a quit during a save.

### Task 3c: the black window at the first start (2026-12-14, branch `macos`, commits `a945390`, `580a8ce`)

**Cause.** The 2.5 to 3 minutes were one call: `vkCreatePipelineCache` with the stored `vulkan_driver.vkc`. MoltenVK
compiles every shader library in that file before the call returns, on the main thread, one at a time (`sample`: all of
`bb:main` is in that call; `MTLCompilerService` is at exactly one core; nothing is printed between `Texture cache:` and
`draw preparation workers`). Libraries that Metal's own per-user cache still holds load at once, the others are compiled
again. The file kept the shaders of every older build (86 to 88 MB), and after a change of the shader cache version it
was loaded in full and the cache cleared 0.6 s later. In the owner's start on 2026-12-14 the game was prepared at
17:17:29 and the new cache begun at 17:20:05.

**Timelines** (M4 Max, U1, seconds from `open`; the first frame is the first one the game presents). "Cold Metal": a test
copy whose `bb-probe` has its own bundle identifier, which gives it an empty Metal cache. "New copy": freshly unzipped, so
Rosetta has not translated it yet.

| Phase | Clean Mac (simulated), new build | Update, `c81bb2c` | Update, new build | Later start, new build |
|---|---|---|---|---|
| Launcher, `prepare.py`, linking modules | 1.1 | 0.5 | 0.8 | 0.5 |
| Rosetta translates `bb-probe` and the libraries (new copy only), Vulkan device, window | 5.5 | 0.3 | 5.1 | 0.3 |
| **`vkCreatePipelineCache`** | 0 | **198** | 0 | 0 |
| Presenter, patches to the game's code | 0.8 | 0.4 | 0.4 | 0.3 |
| The game's own start (one thread busy for 5 to 6 s, also on later starts) | 6.0 | 5.8 | 5.8 | 5.8 |
| First pipelines, compiled by Metal if it does not have them | 4.5 | 0.1 | 0.7 | 0.2 |
| **First frame** | **17.9** | **205** | **12.8** | **7.1** |

Rosetta alone is about 4.3 s of its row. Module linking is under 0.1 s, and the CPU patch scan finds nothing to rewrite.

| Case | `c81bb2c` | New build |
|---|---|---|
| Clean Mac: nothing cached | 18 | 18 |
| Update that changes the shader cache version (copy of the checkout's old cache) | 205 | 13 |
| Valid cache, empty Metal cache (350 pipelines; a macOS update should look like this) | 240 | 29 |
| Copy of the owner's cache, ordinary restarts after the update | over 35 twice (stopped), then 95 | 22 (first start), then 7 |
| Large valid cache (4260 pipelines), empty Metal cache | not timed | 51 |
| Later start, everything cached | 7.8 | 7.1 |

So the wait was not limited to the first start: it came back whenever Metal's cache had dropped libraries, and it does
not come with an empty data folder. Task 2b's 3 minutes with a freshly unzipped copy were not reproduced that way; that
run may have had an older cache in its `user/`. An update without a version change keeps the cache and only adds Rosetta's 5 s.

**U2 and U3** share U1's cache folder, so the file hit whichever game started first. First start of each through the
collection menu, new build, their shaders new to Metal: U3 3 s, U2 8 s from the switch to the first frame.

**Shortened** (`vk_pipeline_cache.cpp`): with MoltenVK the file is neither read nor written, and an existing one is
removed. The port's own preload (`StartWarmUp`) builds the same pipelines from the cached SPIR-V on 14 threads while the
game runs: 350 pipelines in 4 s, 4260 in 8 to 12 s with Metal's cache filled, against 0.1 s for 350 with the file. With an empty
Metal cache the game's first pipelines queue behind the preload's, which is the 29 and 51 s in the table; the rest of the
4260 then compiles for about 3 minutes in the background, at 60 fps apart from a few long frames. Other
drivers are unchanged. Left alone: Rosetta's translation (done by macOS, once per copy), the game's own 5 s, and the
first Metal compiles, which need the game's shaders and so cannot be made at build time.

**Telling the player:**

- Signal: `GPU: first frame presented`, printed once by `Presenter::Present` after the first frame that comes from the
  game (not the blank frames before it). That frame is still black; the first logo fades in about 2 s later.
- At the same moment `bb-probe` writes `user/started-<executable>.txt` with the size and time of the two binaries and the
  macOS build. `run.sh` compares it before each game and prints `First start of Uncharted 1 with this version: preparing
  shaders, this can take a minute. Later starts are fast.` if it differs.
- The launcher reads `launcher.log` four times a second. Panel after 5 s if `run.sh` printed that line, after 15 s
  otherwise: a normal start needs 7 s here, so 5 s for every start would have shown it each time. It also follows a
  switch of game and "Apply and restart". It closes on the signal, on quit and when `run.sh` ends.
- The panel is a borderless non-activating `NSPanel` at floating level that cannot become key and ignores the mouse,
  centred on the game's window.

**Verification** (gate pass before each commit; test copies and data under `/tmp`):

- Cold start: the window list shows the panel (380x84, layer 3, over the 1728x1084 game window) from 5.0 s after the
  start of `run.sh` until the first frame; `bb-probe` is the front app all the time. Later start: no panel.
- Quit during the wait, with `osascript` and with `SIGTERM`: no process and no panel 0.2 s later, log ends with
  `Window closed (...)`, no stamp written.
- Switch to U2: the panel showed again from 5 s to 8 s. Switch to U3 (3 s): none.
- Checkout: the line on the first run and not on the second; presenter and first frame both times.
- U1 benchmark route (`m6r7`, one run): 59.99 fps, p99 16.68 ms, 0.01 % of frames over 20 ms (`r10`: 59.99, 16.68,
  0.02 %).

Not verified: a real macOS update, slower Macs ("a minute" is an estimate), a full-screen game, "Apply and restart" with
the panel, a screenshot of the panel on the screen (no Screen Recording permission; its drawing was checked offscreen),
and short freezes when a player with a large cache loads a save before the preload has finished.

### Task 5: clean-machine test (2026-12-13, owner test of `uncharted-macos-e9b48b0.zip`)

The owner tested the `e9b48b0` release zip (the app and `README-macOS.txt`), marked as downloaded (quarantine
attribute), in two setups. The app in that zip is the one task 3 verified; `5b17a42` changed only docs.

| Setup | What was done | Result |
|---|---|---|
| New standard (non-admin) account `uctest` on the owner's Mac (M4 Max, 48 GB, macOS 26) | unzip; open (blocked); System Settings > Privacy & Security > Open Anyway; folder picker; U1; switch to U2 and to U3 through the collection menu; open with Option held | all worked, no crash |
| A second Mac (M4 Pro, 24 GB) | the same | all worked, no crash; U1 had some short freezes, no other issue |

What this proves:

- **No SDK or libraries from the build machine are needed.** `uctest` cannot read `~/VulkanSDK` or
  `~/.local/uncharted-x86_64-v2` of the owner's account, and the second Mac has no copy of the owner's build folders. The game started
  and rendered, so the bundled MoltenVK, Vulkan loader and libraries were used. (`/opt/homebrew` is shared by all
  accounts of the owner's Mac; task 2b's `lsof` check showed that nothing is loaded from there.)
- **The Gatekeeper path of `README-macOS.txt` works:** blocked open, then "Open Anyway", after which the bundled
  programs (`bb-probe`, the libraries) start without removing the quarantine attribute by hand. This closes the
  "Open Anyway" point that task 3 left unverified.
- **The launcher's dialogs work when clicked:** the folder picker accepts a chosen folder (task 3 had set it through
  `game-folder.txt`), and Option at open shows the picker again.
- **Game switching from the app works:** U1 to U2 and to U3 through the collection menu (task 3 had not tried it
  from the app).
- **A 24 GB Mac runs it**, including U1 gameplay. The short freezes there fit the known first-run behaviour (the
  shader cache of a new account or Mac is empty and fills as scenes appear) and the known hitches on new scenes; they
  were not measured or logged.

Not covered by this test:

- macOS 15.4 to 25 (the owner's Mac runs macOS 26; the second Mac's version was not recorded), and a 16 GB Mac.
- The dialogs for a missing Rosetta 2 or missing Command Line Tools (both Macs had them), "Show Log" and
  "Apply and restart".
- Whether the second Mac ever had the Vulkan SDK or Homebrew installed was not recorded.

### Release preparation (2026-12-13)

- `docs/macos/RELEASE-NOTES.md`: the first release notes, for players.
- The release zip is built by `packaging/macos/package.sh` from the commit that adds this text, with a clean tree
  (only the `fsr-vulkan` submodule change), so its name is `uncharted-macos-<commit>.zip` without `-dirty`. Its size and
  SHA-256 go into the GitHub release text. Older zips in `dist/` stay; do not publish those from before `378f7a9` (they
  hold build-machine paths).
- Found while writing the notes, not fixed here (docs outside this step): `docs/MACOS_BUILD.md` section 10 still
  says the package "has not been tried on a second Mac yet"; its Known limits give U2 at about 16 fps (33 fps in the
  same scene since upstream sync 1, about 49 fps on the U2 route in round 10) and "about 13 GB" in gameplay (the U1
  benchmark peaks at about 11.4 GB); and `README-macOS.txt` and `MACOS_BUILD.md` ask for 24 GB while the release notes
  suggest 16 GB or more (tested only on 24 and 48 GB). These go into the zip's README with the next package.
- Fixed with task 3b (2026-12-13). Owner decision: 24 GB or more stays the requirement; the release notes,
  `README-macOS.txt` and `MACOS_BUILD.md` now say "24 GB or more; 16 GB has not been tested and is likely too little
  (about 13 GB in gameplay, about 11.4 GB peak in the U1 benchmark)". `MACOS_BUILD.md` section 10 and the Uncharted 2
  speed are updated, also in `README-macOS.txt`. Bug reports go to the fork's issue tracker. The release zip is now
  built from the commit that adds this line.

### Acceptance

| Item | State |
|---|---|
| Clean-machine test passed | **met** (task 5: clean account and a second Mac). macOS 15.4 itself is not tested. |
| `docs/MACOS_BUILD.md` exists and is accurate | **met** (2026-12-13: the three stale statements are fixed). The from-scratch build steps have not been run on a machine without the SDK and libraries (task 4). |
| Release zip attached to a GitHub release on the fork | **open, the owner's step**: create the tag and release, attach the zip, paste the release notes. |

Task 6 (rebase onto upstream, PR decision) is still not started.
