# Building and running on macOS (Apple Silicon)

Just want to play? Start with the [README](../README.md): download, install, known issues and bug reports.

## 1. What this is

The game is a PS4 program (x86-64 code). This port runs it inside an **x86_64 macOS build** of the loader
(`bb-probe` plus `libbbgpu.dylib`), which runs on Apple Silicon under **Rosetta 2**. Graphics go through
Vulkan on **MoltenVK** (Vulkan on top of Metal).

Requirements:

- Apple Silicon Mac (M1 or newer), **macOS 15.4 or newer** (Rosetta must translate AVX/AVX2, which it does from 15.4 on)
- **Memory: 24 GB or more;** 16 GB has not been tested and is likely too little (about 13 GB in gameplay, about
  11.4 GB peak in the U1 benchmark)
- Rosetta 2
- Xcode Command Line Tools (`xcode-select --install`)
- About 60 GB of free disk space for the game files

Rosetta: Apple supports it fully through macOS 27; after that it is limited to older, unmaintained software.
A native arm64 port would be a separate, later project.

Tested on a MacBook Pro M4 Max, 48 GB, macOS 26. No game has been finished; section 8 says how far each was played.

## 2. Game files

You need your own decrypted dump of the game, made from your own console and copy. It is never part of this
project. The folder layout the loader expects is in [macos/GAME_FILES.md](macos/GAME_FILES.md). The folder with
`eboot.bin` in it is what you pass as `BB_GAME_DIR` below.

## 3. One-time setup

**Rosetta 2:**

```bash
softwareupdate --install-rosetta --agree-to-license
```

**Vulkan SDK.** Install the LunarG Vulkan SDK **1.4.363.0 for macOS** from <https://vulkan.lunarg.com/sdk/home#mac>
into the default location, `~/VulkanSDK/1.4.363.0`. It provides the Vulkan loader, MoltenVK, glslang and
SPIRV tools (all universal binaries). In the installer:

- Leave **System Global Installation off.** `build.sh` and `run.sh` use the SDK from your home folder; a global
  install copies files into `/usr/local`, needs administrator rights, and is deliberately ignored by the build.
- Untick the optional components you do not need (the iOS parts, for example). The macOS runtime, MoltenVK and
  the command line tools are the parts used here.

You do **not** need to run the SDK's `setup-env.sh`: `run.sh` sets what the game needs by itself. If the SDK is
somewhere else, set `VULKAN_SDK=/path/to/VulkanSDK/<version>/macOS` for both `build.sh` and `run.sh`.

**Build tools** (arm64 Homebrew is fine; these only run on your Mac and are never linked into the game):

```bash
brew install cmake ninja pkg-config nasm
```

There is no x86_64 Homebrew: Homebrew dropped x86_64 installs on Apple Silicon. Libraries therefore do **not**
come from Homebrew. The build never looks in `/opt/homebrew` or `/usr/local`.

**Libraries.** This builds SDL3, fmt, xxhash, Zydis, FFmpeg, protobuf and miniupnpc as x86_64 into
`~/.local/uncharted-x86_64-v2` (override with `BB_DEPS`). It takes a while and can be re-run safely (finished
libraries are skipped). If you have an older `~/.local/uncharted-x86_64`, it is no longer used: run the script again,
delete `out/gpu` (its CMake cache names the old folder), then build:

```bash
bash scripts/macos/build-deps.sh
```

## 4. Build

From the repository folder:

```bash
bash build.sh
```

Output goes to `out/` (`out/bb-probe`, `out/gpu/libbbgpu.dylib`). To build and run the tests:

```bash
ROSETTA_ADVERTISE_AVX=1 bash build.sh --test
```

(`ROSETTA_ADVERTISE_AVX=1` makes Rosetta report AVX to the test programs; see Troubleshooting.)

**Debugging.** `__FILE__` strings (asserts, log lines) are relative to the repository, but the debug information keeps
full paths (`out/bb-probe.dSYM`, and the object files in `out/gpu` for `libbbgpu`), so `lldb` finds the sources
without a source map. lldb could not launch `bb-probe` under Rosetta here (`attach failed`); start the game first and
attach with `lldb -p <pid>`, then for example `breakpoint set --file vk_presenter.cpp --line 722`.

## 5. Run

```bash
BB_GAME_DIR=/path/to/CUSA02344 BB_EXE=u1 ./run.sh
```

`BB_GAME_DIR` is the folder with `eboot.bin`. `BB_EXE` is `u1`, `u2` or `u3` (default `u1`). The first start
after a build, or after a macOS update, keeps the window black for about half a minute on an M4 Max, at most a minute (longer on slower
Macs) while Rosetta translates the program and Metal compiles shaders; `run.sh` then prints `First start of Uncharted 1
with this version: ...`. Later starts show the first frame after about 7 s (`GPU: first frame presented` in the log).
The menus take about 75 s to reach the START screen.
Stop with Ctrl+C in the terminal or by closing the window.

On macOS `run.sh` sets these itself, and each can be overridden by putting your own value in front of the command:

| Variable | Default | Why |
|---|---|---|
| `VULKAN_SDK` | `~/VulkanSDK/1.4.363.0/macOS` | the Vulkan loader library; `run.sh` stops with a message if the folder is missing |
| `VK_DRIVER_FILES`, `VK_ICD_FILENAMES` | `$VULKAN_SDK/share/vulkan/icd.d/MoltenVK_icd.json` | tells the loader where MoltenVK is (without it: `ErrorIncompatibleDriver`). Set only if you set neither yourself |
| `BB_GPU_ID` | `0` | MoltenVK; the SDK's other driver (KosmicKrisp) is arm64-only and cannot load under Rosetta |
| `ROSETTA_ADVERTISE_AVX` | `1` | without it Rosetta hides AVX and `bb-probe` stops |

It prints one line at the start, for example
`macOS: VULKAN_SDK=/Users/you/VulkanSDK/1.4.363.0/macOS, MoltenVK ICD found, BB_GPU_ID=0`.

**Settings per game** (all platforms; the same as the Windows launcher `run.py`, where the reasons are
explained, except for U1's scalar copy on macOS). They are chosen for the executable that is about to start, so
they change when you switch games:

| Variable | U1 | U2 | U3 | What it is for |
|---|---|---|---|---|
| `BB_GPU_MERGE` | not set | `0` | not set | U2: grenade, vehicle and convoy results the game reads back |
| `BB_TINY_READBACK` | `0` | `1` | `1` | U2, U3: blur while aiming |
| `BB_READBACK_SMALL_BUFFERS` | `0` | `1` | `1` | U2, U3: guns drawn black |
| `BB_SCALAR_COPY64_SYNC` / `_DEFER` | macOS `0` / `0`, elsewhere `2` / `1` | `2` / `1` | `0` / `0` | U1, U2: crashes after checkpoints, in the Customs House and in cutscenes |

On macOS U1 starts with the scalar copy off: it was played from the start to "Showdown" without it and without a
crash, and it costs frame rate. If U1 crashes in a cutscene or after a checkpoint, turn it on with
`BB_SCALAR_COPY64_SYNC=2 BB_SCALAR_COPY64_DEFER=1 BB_EXE=u1 ./run.sh`. The U1 line says `(macOS default)`.

**Buffer range checks (all games).** MoltenVK has no `robustBufferAccess2`, so compute shaders check each buffer index
against the bound size themselves: a read past it gives 0 and a write is dropped, as on the PS4. Without this Uncharted 3's
cloth solvers computed NaN and wrote into other buffers (`docs/macos/M7-u2-u3.md`, round 13). `BB_BUFFER_BOUNDS=0` turns
it off, for tests; delete `user/cache` when you change it. With the checks the cloth solvers no longer write NaN, but U3 on
macOS starts again with `BB_GPU_MERGE=0` and `BB_SKIP_SHADERS=809864d3,4e4d676b,e0463cdf,1c957b01` (round 14): a session
with the solvers running crashed in the game's heap. A caller's value wins; `BB_SKIP_SHADERS=` and `BB_GPU_MERGE=1` give
the round 13 behaviour.

**Heap checker (diagnosis, `BB_HEAP_CHECK=1` or a period in ms).** Hooks the game allocator's alloc and free and walks
every heap seen under the game's own lock (U3: 12 heaps, about 10,400 blocks, 30-50 us a walk, 1-3 % of a core at the
default 16 ms). On damage it logs the block, the bytes and every GPU-side guest write there since the last good walk
with its caller (`HEAP CHECK:` lines).

**Compute shader barriers (all games).** On MoltenVK the port adds barriers to compute shaders that share memory inside a
64-thread group, as on NVIDIA: Apple GPUs run such a group as two halves of 32. Without them Uncharted 3 drew dark
triangles across the screen for single frames (desert chapter; `docs/macos/M7-u2-u3.md`, round 11).
`BB_LDS_BARRIERS=0` turns them off, for tests; delete `user/cache` when you change it, cached shaders keep the old code.
The first start of a build with this change rebuilds the shader cache. (MoltenVK's own cache file, `vulkan_driver.vkc`, is
no longer used: loading it could take minutes; `docs/macos/M6-ship.md`, task 3c.)
They do not fix U2's black guns with the fast settings (round 12).

**U2 fast settings.** `BB_U2_FAST=1 BB_EXE=u2 ./run.sh` trades correct rendering for speed: GPU merge on,
small-buffer read-backs and the scalar copy off, so **guns are drawn black** and what the settings above protect
against (grenade, vehicle and convoy results, crashes after checkpoints and in cutscenes) can come back. Aiming
stays sharp. Your own values still win, and the U2 line says `(BB_U2_FAST)`.

**Side queue (macOS).** With `BB_GPU_MERGE=0` (U2) the port asks MoltenVK for a second GPU queue, which it only
offers under Rosetta when its semaphores are switched to CPU callbacks; the log then says
`GPU: side queue from queue family ...`. `BB_SIDE_QUEUE=0` turns this off (try it if U2 hangs or misbehaves),
`BB_SIDE_QUEUE=1` turns it on for any game (U1 is untested with it).

`BB_JITTER_PS=f614041e,b2a42acf,1a08df2d` is set for all three (it only matters with an upscaler). A value you set yourself is
never changed, for example `BB_TINY_READBACK=0 BB_EXE=u2 ./run.sh`. As in `run.py`, if you set
`BB_SCALAR_COPY64_SYNC`, set `BB_SCALAR_COPY64_DEFER` too if you want it: `run.sh` then leaves it alone.
Each launch prints what it uses, for example
`Game u2: GPU_MERGE=0 TINY_READBACK=1 READBACK_SMALL_BUFFERS=1 SCALAR_COPY64_SYNC=2/DEFER=1 (caller overrides: none)`.

**Switching games.** Picking another game in the collection menu ends the program and `run.sh` starts that game's
executable with its settings and the arguments the menu gave it (`out/guest-argv.txt`).

Not done by `run.sh`, unlike `run.py`: trophies, cheats, `BB_GAME_RES` (another render size) with its memory
settings, and per-game dump folders (`BB_GAME_DIR_U1`/`U2`/`U3`).

Other variables (`BB_USER_DIR`, `BB_TIMEOUT`, `BB_CONTENT_SKU`, ...) work as in [LINUX_BUILD.md](LINUX_BUILD.md).

**Logs and saves.** Everything the game prints is in `user/last_run.log` (each `run.sh` start overwrites it).
Save data is in `user/savedata`. Both are under `BB_USER_DIR` (default `user/` in the repository folder).
Add `BB_PERF_LOG=1` for a `PERF:` line (fps, frame times, memory) every 5 s.

## 6. Controls

| | Keyboard + mouse | Controller (Xbox, DualSense, DualShock 4) |
|---|---|---|
| Move / camera | W A S D / mouse (I J K L also turn) | sticks |
| Jump / confirm (Cross) | Space | Cross / A |
| Circle | C | Circle / B |
| Square / Triangle | F / E | Square / X, Triangle / Y |
| Aim / fire | right mouse / left mouse | L2 / R2 |
| L1 / R1 | Q / G | L1 / R1 |
| L3 / R3 | Left Shift / V | stick clicks |
| Pause menu (Options) | Esc or Return | Options / Start |
| D-pad | arrow keys, mouse wheel | d-pad |
| In-game menu (settings, saves, checkpoints) | F10 (fn+F10 on a MacBook) or Insert | L3 + R3 together |
| Free the mouse pointer | hold Left Option (Alt) | |
| Re-centre the sticks | F9 (fn+F9 on a MacBook) | LB + RB + right-stick click, held 1 s |

- **Function keys on a MacBook:** a bare F9/F10 is a media key the game never sees. Hold fn, or enable System
  Settings → Keyboard → "Use F1, F2, etc. keys as standard function keys".
- **Mouse capture:** the pointer is not captured at launch. Your first left/right click in the game window (that click
  does not fire or aim) or first W/A/S/D press captures it. Hold Left Option to free it; it is also released when
  the window loses focus, and the next click captures it again. `BB_MOUSE_CAPTURE_AT_LAUNCH=1` captures at launch.
- **Focus:** the controller keeps working while another app is in front. Keyboard and mouse only work while the
  game window is in front (macOS delivers them to the frontmost app only).

## 7. Controller stick fix

Some controllers have a stick that does not rest at its centre (a worn or faulty stick), which makes the camera
creep. Every stick has a deadzone. On top of that, on macOS the **right stick** has a fix (`BB_STICK_FIX=right`, the
default): if a stick's raw value stays still outside its deadzone for 3 s, the port treats that spot as the stick's
centre ("stuck" detection). It remembers up to four such rest points per controller and snaps to one within 250 ms
when the stick settles there, and it adds a dead corridor between the true centre and the fault so the camera does
not drift while the stick slides back. Full deflection still reaches the full range.

The learned points are saved per controller in `user/pad_rest_points.txt` and loaded at the next start; delete
that file to forget them. F9 or the LB + RB + right-stick-click chord re-centres by hand. `BB_STICK_FIX=left`,
`both` select other sticks; **`BB_STICK_FIX=none` turns the fix off** (the deadzone stays). Healthy controllers
are not affected: with a healthy stick nothing is learned. `BB_PAD_LOG=1` prints the raw and corrected stick values
once a second in `user/last_run.log`.

## 8. Known limits

- **Hitches:** about 1–2 % of frames take 33 ms instead of 16.7 ms (otherwise a steady 60 fps was measured in
  Uncharted 1 gameplay on an M4 Max with the scalar copy off, the macOS default). The cause is MoltenVK's
  synchronous encoding of heavy frames; no fix is known.
- **Uncharted 1 speed with the scalar copy on:** `BB_SCALAR_COPY64_SYNC=2` (off by default on macOS, section 5)
  costs frame rate: in one measured scene (chapter 13) 51 fps on average instead of 60, with stretches at 41 fps.
- **Uncharted 2 speed:** below 60 fps with correct rendering (sharp aiming, textured guns). On an M4 Max, averaged
  over recorded routes: about **29 fps** in the train level (chapter "Locomotion") and **49 fps** in the war temple
  (round 12). `BB_U2_FAST=1` (section 5) gives 37 and 56 fps there, but still draws guns black.
- **Uncharted 3 speed:** below 60 fps in places (about 52 fps on average over the round 14 soak, which includes
  menus and loads; the desert is slower). With the default settings the jacket, awning and satchel cloth is static, the
  satchel sticks out, and the desert scarf can snap to its rest pose for a frame; starting with `BB_SKIP_SHADERS= BB_GPU_MERGE=1` (round 13) shows the cloth moving at a few fps less.
- **Uncharted 3 crash:** two crashes after 12 minutes or more of play, on a job worker in the game's heap free
  routine (rounds 5 to 8 of `docs/macos/M7-u2-u3.md`). Round 13 stopped stray writes by the cloth solvers, a possible cause. The
  cause is not proven and it has not been reproduced, so it **may still occur**. A third crash, with round 13's
  settings (solvers running, GPU merge on), is in round 14; 60 minutes of scripted chapter loads with the heap checker on
  (30 with the round 13 settings, 30 with the final defaults) gave no crash and no damaged heap. To capture it, play
  with `BB_HEAP_CHECK=1` and send `user/last_run.log` (`HEAP CHECK: corruption` lines).
- **Uncharted 3 triangles:** the dark triangles that flashed across the screen for single frames (desert chapter)
  are fixed (round 11). Other meshes may still flash.
- **Shader cache after an update:** the cache is one file, `shaders.pack`. The first start of this build deletes the
  loose cache files of an earlier build and begins with an empty pack, so expect stutter until it has filled.
- **Checkpoint jumps** (in-game menu) to a far level can take a minute or two to arrive; the old scene keeps running
  meanwhile (seen in Uncharted 3).
- **Uncharted 3 with the cloth solvers on** (`BB_SKIP_SHADERS= BB_GPU_MERGE=1`): in one desert run a large brown
  triangle flashed beside Drake on alternate frames for about a minute (sync 2); not reproduced in four later runs, two
  of them in the same order (market, then desert).
- **Games:** Uncharted 1 has been played from the start to "Showdown". Uncharted 2 has not been tested through.
  Uncharted 3 has been played into chapter 18; it has not been finished.
- **Upscalers:** FSR 4, DLSS and XeSS are not available. FSR 3 is not part of the tested setup.
- **Memory:** 24 GB or more; 16 GB has not been tested and is likely too little (about 13 GB in gameplay, about
  11.4 GB peak in the U1 benchmark). At the START menu the game uses about 7 GB.
- **Rosetta:** see section 1.

## 9. Troubleshooting

- **`GetInstanceLayers: Failed to query layer properties` followed by `CreateInstance: ... ErrorIncompatibleDriver`:**
  the Vulkan loader found no driver. Cause: `VK_DRIVER_FILES` is not set and MoltenVK is not where the loader looks.
  `run.sh` sets it; if you start `bb-probe` yourself, set
  `VK_DRIVER_FILES=$HOME/VulkanSDK/1.4.363.0/macOS/share/vulkan/icd.d/MoltenVK_icd.json`. With a working driver
  the first line can still appear in the log (it is harmless).
- **"missing AVX" (the CPU check lists AVX as missing) / `bb-probe` stops at start:** Rosetta hides AVX unless `ROSETTA_ADVERTISE_AVX=1` is set in the
  environment of the process. `run.sh` sets it; set it yourself when you run `bb-probe` or tests by hand.
- **Controller does not react:** the controller works while another app is in front, but check that the right
  one is connected (`BB_PAD_LOG=1`, then `grep -E 'gamepad backend|PAD:' user/last_run.log`). On a wired Xbox
  controller (USB-C) the LED may keep blinking on macOS; that is normal. Keyboard and mouse need the game window
  in front.
- **Camera creeps by itself:** see section 7; press F9 (or the chord) with the sticks at rest, or raise
  `BB_STICK_DEADZONE_RIGHT` (default 8689, up to 32767).
- **A crash or odd behaviour that may come from a game patch:** at start the port patches the game's code (the
  `Callbacks:`, `Job wait:` and `U1 physics:` lines in `user/last_run.log`): crash fixes, the Uncharted 2 Chapter
  Select weapons and the mouse camera. **`BB_CALLBACKS=0`** turns off every patch listed on a `Callbacks:` line;
  **`BB_CALLBACKS_SKIP=<text>`** only those whose name contains the text (e.g. `BB_CALLBACKS_SKIP=mouse`). The job
  wait has its own switch, `BB_JOB_LOCK_WAIT_MS=0`; the Uncharted 1 physics frame-rate scaling has
  `BB_U1_STICKY=0`, `BB_U1_SETTLE=0` and `BB_U1_DAMPING=0`.

## 10. Packaged build

A packaged build runs on a Mac without the Vulkan SDK, the libraries of `scripts/macos/build-deps.sh` or Homebrew.
Make it after a build (the script itself builds nothing):

```bash
bash build.sh
bash packaging/macos/package.sh
```

It needs `VULKAN_SDK` and `BB_DEPS` (same defaults as `build.sh`; the library licenses are read from
`$BB_DEPS/src`). It writes:

- `dist/uncharted-macos-<version>.zip`, the release: `Uncharted Collection.app` and `README-macOS.txt` (the
  instructions for players). No game files are included.
- `dist/Uncharted Collection.app`, the same app.
- `dist/uncharted-macos/`, the folder package: `run.sh`, `bin/` (the program, its libraries, MoltenVK and the Vulkan
  loader), `scripts/`, `licenses/`. Rebuilding refreshes it and keeps its `user/`, `out/` and `.ini` files.

The app icon needs Pillow: if `python3` has none, the script installs it from PyPI into `out/icon-venv`.

The script fails, and prints the matches, if any file in the package contains `/Users/`, your home folder or your user
name. It allows three strings that do not come from your build: the source address in `README-macOS.txt`, the app's
bundle identifier and the folder LunarG compiled into their Vulkan loader. The version in the zip name ends in `-dirty` when tracked files differ from
the commit (submodules are ignored).

The `e9b48b0` release zip was tested as a download on a second Mac (M4 Pro, 24 GB) and in a fresh standard account on
the build Mac (M4 Max, 48 GB): all three games started from the app without a crash; Uncharted 1 had some short
freezes on the second Mac ([macos/M6-ship.md](macos/M6-ship.md), task 5). macOS 15.4 to 25 has not been tested.

## 11. App

`Uncharted Collection.app` is for players who do not use Terminal. On first open it asks for the game folder (the one
with `eboot.bin`) and remembers it; hold **Option** while opening to choose again. It starts the collection at
Uncharted 1, and the in-game menu switches games. Before starting it checks the macOS version, the processor, Rosetta 2
and `python3`, and says what to do if one is missing. If the game ends with an error, it offers to show the log. Only
one copy runs at a time. In the Dock the running game appears as `bb-probe`.

**Quitting.** The game never outlives the app. Quit (Dock menu, Cmd-Q, log out, shut down) and `SIGTERM`, `SIGINT` or
`SIGHUP` to the launcher send `SIGTERM` to the game, which closes as if its window were closed; a game still running
after 5 seconds is killed. While the game runs there is a second `uncharted-launcher` process (`--watch`): it does the
same if the launcher is killed outright.

**First open of a download.** The app is signed ad hoc, not notarized, so macOS blocks it once: close the message
with "Done", then System Settings > Privacy & Security > "Open Anyway". Or remove the flag:
`xattr -dr com.apple.quarantine "/Applications/Uncharted Collection.app"`.

**First start.** After an install, an update or a macOS update the window stays black for about half a minute on an M4
Max, at most a minute, longer on slower Macs. From 5 seconds on the app shows a small "Preparing the game" panel over it until the first
frame; on later starts only if one takes more than 15 seconds. The same goes for the first switch to another game.

**Data.** Nothing is written inside the app. Saves, log, shader cache, prepared files and `.ini` files are in
`~/Library/Application Support/Uncharted Collection/` (`user/last_run.log`; `user/launcher.log` is the last start's
complete output).

**From Terminal**, with the `BB_` variables of section 5:

```bash
cd "/Applications/Uncharted Collection.app/Contents/Resources/uncharted-macos"
BB_GAME_DIR=/path/to/CUSA02344 BB_EXE=u1 ./run.sh
```

**Testing it** without touching your own data: `open --env BB_APP_DATA_DIR=/tmp/somewhere "dist/Uncharted Collection.app"`.
The launcher prints each dialog it shows to stderr (`open --stderr <file>`). The source is `packaging/macos/launcher.m`.

More on the history and design of the port: [macos/README.md](macos/README.md).
