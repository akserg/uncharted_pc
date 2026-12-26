# Uncharted Collection for macOS: release notes

## 0.2.0 (based on upstream 0.3.17)

Everything in the 0.1.x notes below still applies, except what is said here.

- **New in-game menu.** F10 (fn+F10 on a MacBook), Insert, or both stick clicks (L3 + R3). Pages: Picture, Display,
  Saves, Checkpoints, Advanced. L1 / R1 or Page Up / Page Down change page; Esc or Circle closes.
  - **Saves:** your saves for the running game. Load restarts the game into one; the game in play can be copied to a
    new save. Nothing there writes over or deletes a save.
  - **Checkpoints:** jump to any checkpoint. A jump plays on a practice copy, so your save stays as it was. A far jump
    can take a minute or two to arrive.
- **Upstream fixes**, among them a freeze at the start of some movies and cutscenes, and one-frame camera snaps in
  Uncharted 3.
- **Uncharted 1 start.** As merged, upstream 0.3.17 crashed when Uncharted 1 started on macOS; this release has the fix.
- **The shader cache is one file now.**
- **Updating: the first start deletes the old shader cache and builds a new one, so expect stutter for a while.** Saves
  and settings stay.
- **Known limits are unchanged:** Uncharted 3 cloth stays static (jackets, awnings, the satchel), and Uncharted 3 can
  still crash, rarely (see Known limits of 0.1.1).

## 0.1.2

Everything in the 0.1.1 and 0.1.0 notes below still applies.

- **Crash after loading a save, once the shader cache had grown large, is fixed.** It was seen in Uncharted 2: the game
  closed a few seconds after loading a save, and the log said "code is too big". Anyone who hit it can update and keep
  their shader cache. There are no other changes.

## 0.1.1

Everything in the 0.1.0 notes below still applies, except what they say about the slow first start.

- **The black window at the start no longer lasts minutes.** After an update, and sometimes on later starts too, the
  game could show a black window for two to four minutes: it compiled old shaders again before drawing anything. On an
  M4 Max the first picture now comes after about 13 to 30 seconds on the first start after an install, an update or a
  macOS update (about 50 seconds after a macOS update with a shader cache from many hours of play), and after about 7
  seconds on later starts. Slower Macs take longer.
- **Uncharted 3 cloth.** The out-of-range buffer accesses of its cloth solvers are fixed (the port checks buffer
  ranges itself), but one owner session crashed with the solvers running and GPU merge on, and the cause was not found
  (see Known limits). So Uncharted 3 starts, as in 0.1.0, with GPU merge off and the jacket, awning and satchel cloth
  solvers skipped: jackets and awnings stay still, young Nate's satchel sticks out sideways, and in the desert the
  scarf can snap to its rest pose for a frame. The first start rebuilds the shader cache.
- **The app says what it is doing.** During that first start a small "Preparing the game" panel is shown over the black
  window until the first picture. Started from Terminal, `run.sh` prints a line instead.

**First open:** the steps are those of 0.1.0 (blocked once, then **Open Anyway**, then choose the game folder). After
that the window stays black for about half a minute; wait for the panel to go away. The START screen comes about a
minute later, after the game's own logos.

**Updating from 0.1.0:** replace the app. Saves and settings stay. The first start removes a shader cache file of up to
90 MB that is no longer needed.

## 0.1.0 (first release, based on upstream 0.3.16)

### What this is

The [Uncharted PC port](https://github.com/Supermedo/uncharted_pc) (a native port of the PS4 Uncharted: The Nathan
Drake Collection), ported to Apple Silicon Macs. It is built from upstream version 0.3.16 with the macOS changes on
top. The program is an x86-64 Mac program that runs under Rosetta 2; graphics go through Vulkan on MoltenVK (Metal).

It comes as one app, **Uncharted Collection**, which starts the collection menu; Uncharted 1, 2 and 3 are switched
from there.

**No game files are included.** You need your own copy of the game (see below).

### Requirements

- An Apple Silicon Mac (M1 or newer). Intel Macs are not supported.
- macOS 15.4 or newer (Rosetta 2 translates AVX from 15.4 on). Tested on macOS 26.
- Rosetta 2 and Apple's Command Line Tools (for `python3`, which prepares the game files). The app tells you if one
  is missing and how to install it.
- **Memory: 24 GB or more;** 16 GB has not been tested and is likely too little (about 13 GB in gameplay, about
  11.4 GB peak in the U1 benchmark). Tested on Macs with 24 GB and 48 GB.
- About 60 GB of free disk space for the game files, plus room for the shader cache.

### Your own game dump

You need a decrypted dump of Uncharted: The Nathan Drake Collection made from your own console and your own copy.
The folder the app asks for is the one with `eboot.bin` in it (for example `CUSA02344`). It must hold `eboot.bin`
(Uncharted 1 and the collection menu), `big2-ps4_Shipping.elf` (Uncharted 2), `big3-ps4_Shipping.elf` (Uncharted 3),
`sce_module/libc.prx`, `sce_module/libSceFios2.prx`, `sce_sys/param.sfo`, `shareddata/chunks.txt` and the
`u1data`, `u2data`, `u3data` folders; executables and `.prx` files must be decrypted. A game you do not want to play
may be left out, but not `eboot.bin`. This project does not provide game files or say where to get them.

### Install and first open

1. Unzip, and drag **Uncharted Collection** to your Applications folder.
2. Open it. The first time, macOS blocks it, because the app is not signed by a registered Apple developer:
   - close the message with **Done** (not "Move to Trash");
   - open **System Settings > Privacy & Security**, scroll down to "Uncharted Collection was blocked" and click
     **Open Anyway**;
   - open the app again and confirm with **Open Anyway**.

   This is needed once. Right-click > Open no longer skips it since macOS 15. In Terminal, this does the same:
   `xattr -dr com.apple.quarantine "/Applications/Uncharted Collection.app"`
3. Choose your game folder (the one with `eboot.bin`). The app remembers it; hold **Option** while opening the app
   to choose another one.

The first start prepares the game and compiles shaders, so it is slow: the window can take a few minutes to appear,
and the START screen over a minute more. Later starts take seconds. Quit by closing the game window; quitting
**Uncharted Collection** (for example at log out) ends the game too.

To update, replace the app. Saves and settings are not inside the app, so they stay.

### Controls and controllers

Keyboard and mouse: W A S D and the mouse to move and look, Space for Cross (jump, confirm), C, F and E for Circle,
Square and Triangle, right and left mouse button to aim and fire, Esc or Return for the pause menu, F10 for the
settings overlay, hold Left Option to free the mouse (on a MacBook, press fn with F9 and F10). Xbox, DualSense and
DualShock 4 controllers work (tested with a wired Xbox controller), also while another app is in front. **Stick fix:** if a
controller's right stick does not rest at its centre (a worn stick that makes the camera creep), the port learns
where it rests after it has stayed still for 3 seconds and treats that spot as the centre; full deflection still
reaches the full range. F9, or LB + RB + right-stick click held for a second, re-centres by hand. Healthy controllers
are not affected. The full key table is in `README-macOS.txt`.

### Known limits

- **Uncharted 2 is slower than 60 fps**: on an M4 Max about 29 fps in the heaviest measured scene (the train level)
  and about 49 fps in another (the war temple). Started from Terminal, `BB_U2_FAST=1` is faster (37 and 56 fps) but
  draws guns black, and crashes after checkpoints and in cutscenes can come back. Uncharted 2 has not been played
  through.
- **Uncharted 3** runs below 60 fps in places. The dark triangles that flashed across the screen for single frames
  (seen in the desert chapter) are fixed; other meshes may still flash. Uncharted 3 has been played into chapter 18,
  not finished.
- **Uncharted 3 can crash, rarely**: seen three times (the last with the cloth solvers running and GPU merge on). The
  cause is not found. Two 30-minute scripted runs that load a chapter every two minutes (round 14), with a heap checker
  on, had no crash and no heap damage, so the crash is not reproduced; the defaults that the owner played an hour with
  are back.
- **Short freezes** when a new scene or effect appears, in all games, and more of them on the first runs while the
  shader cache fills. The first start after updating from an earlier build rebuilds that cache. Uncharted 1 runs at a
  steady 60 fps on an M4 Max apart from these.
- **The Dock shows the running game as `bb-probe`** with a generic icon, not as Uncharted Collection.
- No FSR 4, DLSS or XeSS upscalers.
- Rosetta 2 is fully supported by Apple through macOS 27; after that this build may stop working until there is a
  native port.

### Logs and bug reports

Everything the app writes is in `~/Library/Application Support/Uncharted Collection/` (in Finder: Go > Go to Folder,
and paste that line):

- `user/last_run.log`: everything the game printed in the last run (each start overwrites it, so copy it right after
  the problem);
- `user/launcher.log`: the complete output of the last start that failed;
- `user/savedata/`: your saves.

To report a bug, open an issue on [the macOS fork](https://github.com/akserg/uncharted_pc/issues) (not on upstream)
and attach `user/last_run.log` (and `user/launcher.log` if the game did not start). Say which Mac you have (chip and
memory), the macOS version, the app's version (Finder > Get Info on the app, or the `Build:` line at the end of
`README-macOS.txt`), which game and where in it, and what happened. Do not attach game files.

### Credits

This is a port of [Supermedo/uncharted_pc](https://github.com/Supermedo/uncharted_pc). All game-side work is
upstream's and its contributors', as upstream credits them: [bbport](https://github.com/deadinside28/bloodborne_pc)
by deadinside28, the [shadPS4](https://github.com/shadps4-emu/shadPS4) renderer, IFreemz's video decoding, Mindro,
BilalReloaded's [Uncharted port](https://github.com/bc160201983/Uncharted-The-Nathan-Drake-Collection-PC-port),
drakolordx7's community build, Mevlock, Umar-Qayyum-dev, Jhojan Jiménez, FerManjarres, dbcalo, mato215, Alex,
iannitram, Lalit Shankar Chowdhury and DarkBl4zer. The full list is in upstream's README.

The Mac build also bundles [MoltenVK](https://github.com/KhronosGroup/MoltenVK) and the
[Vulkan loader](https://github.com/KhronosGroup/Vulkan-Loader) (from the LunarG Vulkan SDK),
[SDL3](https://github.com/libsdl-org/SDL), [FFmpeg](https://ffmpeg.org) 6.1.1 and [OpenSSL](https://www.openssl.org),
and uses fmt, xxHash, Zydis, protobuf, miniupnpc, Boost, Dear ImGui, sirit, VMA and the other libraries listed in
`licenses/`.

### License

GPL version 2, like upstream. The source code is on [the fork](https://github.com/akserg/uncharted_pc), branch
`macos`. The license texts of the port and of every bundled library are inside the app, in
`Contents/Resources/uncharted-macos/licenses/`. FFmpeg is built as shared libraries (LGPL 2.1) by
`scripts/macos/build-deps.sh` in the source repository.
