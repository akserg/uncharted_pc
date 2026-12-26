Uncharted PC port for macOS (Apple Silicon)
===========================================

No game files are included.

REQUIREMENTS
  - Apple Silicon Mac (M1 or newer), macOS 15.4 or newer
  - Memory: 24 GB or more; 16 GB has not been tested and is likely too little
    (about 13 GB in gameplay, about 11.4 GB peak in the U1 benchmark)
  - Rosetta 2 and Apple's Command Line Tools (the app says if one is missing and
    how to install it)
  - Your own decrypted dump of the game, made from your own console and copy.
    The game folder must look like this (title ID varies):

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
  1. Unzip, and drag "Uncharted Collection" to your Applications folder.
  2. Open it. The first time, macOS blocks it, because the app is not signed by
     a registered Apple developer:
       a. Close the message with "Done" (not "Move to Trash").
       b. Open System Settings > Privacy & Security, scroll down to
          "Uncharted Collection was blocked" and click "Open Anyway".
       c. Open the app again and confirm with "Open Anyway".
     This is needed once. (Right-click > Open no longer skips it since macOS 15.)
     If you use Terminal, this does the same:
        xattr -dr com.apple.quarantine "/Applications/Uncharted Collection.app"
  3. Choose your game folder, the one with eboot.bin. The app remembers it.
     To choose another one, hold Option while opening the app.

  After an install, an update or a macOS update the first start is slower:
  the game window stays black for about half a minute (longer on slower Macs)
  while macOS translates the program and shaders are compiled. A small
  "Preparing the game" panel shows that it is working. Later starts show the
  first picture after about 7 seconds. The START screen takes about a minute
  more, because of the game's own logos.

  Quit by closing the game window; quitting "Uncharted Collection" (for
  example at log out) ends the game too.

SAVES, SETTINGS, LOG
  Everything is kept in your Library folder, not in the app:
        ~/Library/Application Support/Uncharted Collection/
  (In Finder: Go > Go to Folder, and paste that line.)
  Saves are in user/savedata there, and everything the game prints is in
  user/last_run.log (each start overwrites it). To update, replace the app; your
  saves stay. If you played an earlier folder version, copy its user folder
  there before the first start.

FOR TERMINAL USERS
  The app contains the same run.sh as earlier packages, which takes the BB_
  variables:
        cd "/Applications/Uncharted Collection.app/Contents/Resources/uncharted-macos"
        BB_GAME_DIR=/path/to/CUSA02344 BB_EXE=u1 ./run.sh
  BB_EXE is u1, u2 or u3 (default u1). It uses the same folder in Library as the
  app. Stop with Ctrl+C. Remove the quarantine flag first (see above).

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
  In-game menu           F10 or Insert           L3 + R3
  Free the mouse         hold Left Option
  Re-centre the sticks   F9                      LB + RB + right-stick click, 1 s

  The in-game menu has Saves (load one, or copy the game in play to a new
  save) and Checkpoints (jump to any one; your own save stays as it was).

  On a MacBook press fn with F9/F10. The first click in the window, or W/A/S/D,
  captures the mouse.

KNOWN LIMITS
  - No game has been finished. Uncharted 1 has been played to "Showdown" and
    Uncharted 3 into chapter 18; Uncharted 2 has not been tested through.
  - Uncharted 2 is slower than 60 fps: on an M4 Max about 29 fps in the train
    level and about 49 fps in the war temple. Started from Terminal,
    BB_U2_FAST=1 is faster, but guns are drawn black and crashes after
    checkpoints and in cutscenes can come back.
  - Uncharted 3 runs below 60 fps in places. The dark triangles in the desert
    are fixed; other meshes may still flash. Jackets and awnings stay still,
    young Nate's satchel sticks out sideways, and the desert scarf can snap to
    its rest pose for a frame: those cloth shaders are skipped to avoid a crash.
  - Uncharted 3 can crash occasionally, seen after 12 minutes or more of play.
    The cause is not found and could not be reproduced.
  - A checkpoint jump to a far level can take a minute or two to arrive.
  - Short hitches in all games. The first start after updating deletes the old
    shader cache and builds a new one, so expect more of them for a while.
    No FSR 4, DLSS or XeSS.

SOURCE CODE AND LICENSES
  https://github.com/akserg/uncharted_pc (branch macos). License texts of the
  port and of the bundled libraries are in the app, in
  Contents/Resources/uncharted-macos/licenses/. FFmpeg is version 6.1.1
  (https://ffmpeg.org), built as shared libraries by
  scripts/macos/build-deps.sh in the source repository.
