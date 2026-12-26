# Uncharted: The Nathan Drake Collection for macOS (Apple Silicon)

> [!WARNING]
> **This is an unofficial hobby fork of [Supermedo/uncharted_pc](https://github.com/Supermedo/uncharted_pc) for Macs.
> It is not the official project.**
>
> - **Windows and Linux users:** use [upstream](https://github.com/Supermedo/uncharted_pc).
> - **Problems on a Mac:** report them [on this fork](https://github.com/akserg/uncharted_pc/issues), never to
>   SuperMedo or in the issue channels of the upstream Discord.

This is [SuperMedo](https://github.com/Supermedo)'s native port of the PS4 Uncharted collection, built here for
x86-64 macOS. It runs under Rosetta 2, and graphics go through Vulkan on MoltenVK (Metal). It comes as one app,
**Uncharted Collection**, which asks for your game folder on first start and starts the collection menu.

No game has been finished on this port. State per game, from the
[release notes](docs/macos/RELEASE-NOTES.md):

- **Uncharted 1:** played from the start to "Showdown"; a steady 60 fps on an M4 Max apart from short freezes.
- **Uncharted 2:** not played through; below 60 fps (about 29 and 49 fps in two measured scenes on an M4 Max).
- **Uncharted 3:** played into chapter 18; below 60 fps in places, some cloth stays still, and it can crash, rarely.

## Download

**[Latest macOS release](https://github.com/akserg/uncharted_pc/releases/latest)** ·
[Full release notes](docs/macos/RELEASE-NOTES.md) ·
[Windows and Linux (upstream)](https://github.com/Supermedo/uncharted_pc)

> **No game files are included.** You need your own decrypted dump of the collection, made from your own console and
> copy. The folder layout is in [docs/macos/GAME_FILES.md](docs/macos/GAME_FILES.md).
> This project is not affiliated with Sony Interactive Entertainment or Naughty Dog.

## This fork

It is based on upstream **0.3.17**. All game-side work is upstream's and its contributors'. The macOS port adds:

- **Rosetta 2 support:** the build for x86-64 macOS and a memory layout that works under Rosetta.
- **MoltenVK workarounds** for what Vulkan on Metal does not provide or does differently.
- **A Mac app:** the `.app` launcher and the packaging, with the libraries bundled.
- **A controller stick fix:** a worn right stick that makes the camera creep is re-centred.
- **A heap checker** for diagnosing the Uncharted 3 crash (`BB_HEAP_CHECK=1`, off by default).

Some fixes found on the way may matter upstream too. They have not been built or tested on Windows or Linux:

- **Shared-memory (LDS) barriers on 32-lane GPUs:** upstream's barriers, turned on for MoltenVK as well. Apple GPUs
  run a 64-thread group as two halves of 32.
- **Range checks on compute shader buffers** where the driver lacks `robustBufferAccess2`, as MoltenVK does.
- **A larger SRT walker code buffer** (256 MB instead of 32 MB): a large shader cache filled it and the game aborted.

The port follows upstream by merging its `main` branch; each merge is recorded in
[docs/macos/UPSTREAM-SYNC.md](docs/macos/UPSTREAM-SYNC.md). Engineering notes (plan, milestones, measurements) are in
[docs/macos/](docs/macos/README.md).

## Requirements

- An Apple Silicon Mac (M1 or newer). Intel Macs are not supported.
- macOS 15.4 or newer. Tested on macOS 26.
- Rosetta 2 and Apple's Command Line Tools (for `python3`). The app tells you if one is missing and how to install it.
- **24 GB of memory or more.** 16 GB has not been tested and is likely too little. Tested on Macs with 24 GB and 48 GB.
- About 60 GB of free disk space for the game files, plus room for the shader cache.

## Install and first open

1. Download the zip from the [latest release](https://github.com/akserg/uncharted_pc/releases/latest), unzip it, and
   drag **Uncharted Collection** to your Applications folder.
2. Open it. macOS blocks it the first time, because the app is not signed by a registered Apple developer. Close the
   message with **Done**, open **System Settings > Privacy & Security**, click **Open Anyway**, then open the app
   again and confirm.
3. Choose your game folder (the one with `eboot.bin`). Hold **Option** while opening the app to choose another one.

After an install or an update the first start is slower: the window stays black for a while, with a "Preparing the
game" panel over it. More on the app, including the Terminal way past the block, is in
[docs/MACOS_BUILD.md](docs/MACOS_BUILD.md#11-app). To update, replace the app; saves and settings stay.

## Controls

Keyboard, mouse, and Xbox, DualSense and DualShock 4 controllers work (tested with a wired Xbox controller). The keys
that matter on a Mac:

| Action | Keyboard | Controller |
|---|---|---|
| In-game menu (settings, saves, checkpoints) | F10 or Insert | L3 + R3 together |
| Re-centre the sticks | F9 | LB + RB + right-stick click, held 1 s |
| Mark this moment in the log | F8 | |
| Free the mouse pointer | hold left Option | |

On a MacBook, press fn with F8, F9 and F10. The full list is in
[docs/MACOS_BUILD.md](docs/MACOS_BUILD.md#6-controls).

## Known issues in this port

- **Uncharted 3 cloth is partly static:** jackets and awnings stay still, young Nate's satchel sticks out sideways,
  and in the desert the scarf can snap to its rest pose for a frame.
- **Uncharted 3 can crash, rarely:** seen three times. The cause is not found and it has not been reproduced.
- **Uncharted 2 is slower than 60 fps:** on an M4 Max about 29 fps in the train level and 49 fps in the war temple.
  `BB_U2_FAST=1` (from Terminal) is faster, but guns are drawn black and some crashes can come back.
- **Short freezes** when a new scene or effect appears, more of them while the shader cache fills.
- **First start after an update** is slower and may rebuild the shader cache.
- **The Dock shows the running game as `bb-probe`** with a generic icon, not as Uncharted Collection.
- **No FSR 4, DLSS or XeSS upscalers.**
- **Tested Macs only:** M4 Max with 48 GB and M4 Pro with 24 GB. macOS 15.4 to 25 has not been tested.
- **Rosetta 2** is fully supported by Apple through macOS 27; after that this build may stop working.

Details are under "Known limits" in the [release notes](docs/macos/RELEASE-NOTES.md).

## Reporting a problem

Open an issue [on this fork](https://github.com/akserg/uncharted_pc/issues), not on upstream. Attach:

- `~/Library/Application Support/Uncharted Collection/user/last_run.log` (each start overwrites it, so copy it right
  after the problem), and `user/launcher.log` from the same folder if the game did not start;
- your Mac model (chip and memory), the macOS version and the app's version (Finder > Get Info);
- which game, where in it, and what happened.

Do not attach game files.

## Building from source

Build on an Apple Silicon Mac, on branch `macos`, after the one-time setup (Rosetta 2, Vulkan SDK, libraries):
`bash build.sh`, then `bash packaging/macos/package.sh`.
The full steps are in [docs/MACOS_BUILD.md](docs/MACOS_BUILD.md).

## Features

The games and the in-game menu are upstream's; see
[upstream's README](https://github.com/Supermedo/uncharted_pc#readme) for the whole project. In the Mac app:

- All three games: Drake's Fortune, Among Thieves and Drake's Deception, switched from the collection menu.
- Keyboard, mouse and controller together.
- An in-game menu with your saves and a jump to any checkpoint.

The Windows launcher is not part of the Mac build, and neither are the things it sets up (among them cheats, trophy
lists and another render resolution). FSR 3 is not part of the tested Mac setup.

## Credits

Built on [bbport](https://github.com/deadinside28/bloodborne_pc), the native Linux port of
Bloodborne by deadinside28, and on the [shadPS4](https://github.com/shadps4-emu/shadPS4)
renderer. Video decoding (Videodec2) and the DLSS bridge come from
[IFreemz/shadPS4-Bloodborne-DLSS-FSR](https://github.com/IFreemz/shadPS4-Bloodborne-DLSS-FSR).
Thanks to Mindro for the shadPS4 Uncharted build that showed which problems to look for.
Several fixes come from BilalReloaded's
[Uncharted port](https://github.com/bc160201983/Uncharted-The-Nathan-Drake-Collection-PC-port)
(GPL v2): the Uncharted 3 cloth solver barriers (Sully's shirt), guest memory committed as the
game allocates it (error 1450), the Uncharted 3 look-at reset and the garbage descriptor fixes.
Many of the 0.3.10 fixes were found and made by drakolordx7 in the
[community build](https://github.com/drakolordx7/uncharted_pc), and the FSR 3 frame generation
memory leak fix is from Mevlock, the NVIDIA crash fix above 55 FPS (large compute
workgroups) from Umar-Qayyum-dev.
Most 0.3.11 fixes come from Mevlock's [dev builds](https://github.com/Mevlock/uncharted_pc-dev).
The 0.3.12 fixes are pull requests by Jhojan Jiménez, FerManjarres, dbcalo and mato215, and picks
from drakolordx7's community build (Mevlock, Alex, iannitram).
0.3.13: the Uncharted 3 sinking characters fix is drakolordx7's, the Quit game button dbcalo's.
0.3.14: crash, freeze and speed fixes from Mevlock's dev builds, drakolordx7's community build and
Lalit Shankar Chowdhury; the job guard for 1.02 games follows BilalReloaded's port.
0.3.15: speed-ups from mato215 (#803, #804) and DarkBl4zer (#827), fixes from Mevlock's dev builds.
0.3.16: shader, barrier and CPU fixes from Umar-Qayyum-dev (#697 and his fork); from
BilalReloaded's port the 2 MB memory views, video memory give-back, readback guard, red zone and
linked-file fixes; DarkBl4zer's #824, #841, #844 and #859.
0.3.17: from Mevlock's [dev builds](https://github.com/Mevlock/uncharted_pc-dev) the cutscene freeze
fix, the one-file shader cache (shaders.pack) with AMD pipeline binaries, the checkpoint jumps and
their checkpoint list, and many shader, memory and thread fixes; #905 and #906.

The Mac build also bundles MoltenVK and the Vulkan loader (from the LunarG Vulkan SDK),
[SDL3](https://github.com/libsdl-org/SDL), [FFmpeg](https://ffmpeg.org) 6.1.1 and OpenSSL, and uses fmt, xxHash,
Zydis, protobuf, miniupnpc, Boost, [Dear ImGui](https://github.com/ocornut/imgui),
[sirit](https://github.com/shadps4-emu/sirit),
[Vulkan Memory Allocator](https://github.com/GPUOpen-LibrariesAndSDKs/VulkanMemoryAllocator),
[LibAtrac9](https://github.com/Thealexbarney/LibAtrac9),
[magic_enum](https://github.com/Neargye/magic_enum), [xbyak](https://github.com/herumi/xbyak),
[FSR-Vulkan](https://github.com/FireBurn/FSR-Vulkan) and other libraries whose licenses are in the app. The app icon
is original artwork drawn by code; no official art or game images are included.

## License

GNU GPL version 2 or later ([LICENSE](LICENSE)), like upstream. The source code of the Mac port is
[this fork](https://github.com/akserg/uncharted_pc), branch `macos`. Third-party components keep their own licenses;
the app holds the texts in `Contents/Resources/uncharted-macos/licenses/`.
