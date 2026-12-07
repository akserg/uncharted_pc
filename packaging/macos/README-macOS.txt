Uncharted PC port for macOS (Apple Silicon)
===========================================

No game files are included.

REQUIREMENTS
  - Apple Silicon Mac (M1 or newer), macOS 15.4 or newer
  - 24 GB of memory or more
  - Rosetta 2:
        softwareupdate --install-rosetta --agree-to-license
  - Apple's Command Line Tools, for python3 (used to prepare the game):
        xcode-select --install
  - Your own decrypted dump of the game, made from your own console and copy.
    The folder you point at must look like this (title ID varies):

        CUSA02344/
          eboot.bin                  Uncharted 1 and the collection menu
          big2-ps4_Shipping.elf      Uncharted 2
          big3-ps4_Shipping.elf      Uncharted 3
          sce_module/libc.prx
          sce_module/libSceFios2.prx
          sce_sys/param.sfo
          shareddata/chunks.txt
          u1data/  u2data/  u3data/  game data

    The executables and .prx files must be decrypted. A game you do not want
    to play may be left out (its .elf and data folder), but not eboot.bin.

INSTALL AND RUN
  1. Unpack the zip.
  2. In Terminal, remove the quarantine flag macOS puts on downloads (the
     programs are not signed by a registered developer):
        xattr -dr com.apple.quarantine /path/to/uncharted-macos
  3. Run:
        cd /path/to/uncharted-macos
        BB_GAME_DIR=/path/to/CUSA02344 BB_EXE=u1 ./run.sh
     BB_EXE is u1, u2 or u3 (default u1).

  The first start prepares the game and compiles shaders, so it is slow; the
  START screen takes over a minute. Stop with Ctrl+C or by closing the window.

CONTROLS
                         Keyboard + mouse        Controller
  Move / camera          W A S D / mouse         sticks
  Jump, confirm (Cross)  Space                   Cross / A
  Circle                 C                       Circle / B
  Square / Triangle      F / E                   X / Y
  Aim / fire             right / left mouse      L2 / R2
  L1 / R1                Q / G                   L1 / R1
  L3 / R3                Left Shift / V          stick clicks
  Pause (Options)        Esc or Return           Options / Start
  D-pad                  arrows, mouse wheel     d-pad
  Settings overlay       F10 or Insert           L3 + R3
  Free the mouse         hold Left Option
  Re-centre the sticks   F9                      LB + RB + right-stick click, 1 s

  On a MacBook press fn with F9/F10. The first click in the window, or W/A/S/D,
  captures the mouse.

KNOWN LIMITS
  - Only Uncharted 1 has been played far. Uncharted 2 has not been tested
    through, and Uncharted 3 is not playable to the end.
  - Uncharted 2 is slow: about 16 fps on an M4 Max in the train level.
    BB_U2_FAST=1 gives about 29 fps there, but guns are drawn black and crashes
    after checkpoints and in cutscenes can come back.
  - Uncharted 3: cloth (jackets, awnings, young Nate's satchel) is static, and
    some meshes flash.
  - Uncharted 3 can crash occasionally, seen after 12 minutes or more of play.
  - Short hitches in all games. No FSR 4, DLSS or XeSS.

LOG, SAVES, SETTINGS
  Everything the game prints is in user/last_run.log, next to run.sh (each start
  overwrites it). Saves are in user/savedata. To update, copy the user folder
  into the new version's folder.

SOURCE CODE AND LICENSES
  https://github.com/akserg/uncharted_pc (branch macos). License texts of the
  port and of the bundled libraries are in licenses/. FFmpeg is version 6.1.1
  (https://ffmpeg.org), built as shared libraries by
  scripts/macos/build-deps.sh in the source repository.
