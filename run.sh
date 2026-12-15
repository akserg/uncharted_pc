#!/usr/bin/env bash
# Adaptação Linux do run.py do uncharted_pc (Windows)

# ---- run.py's per-game settings, chosen for each executable (also after a switch) ----
# The reasons for each are in run.py's main loop. A variable the caller set, even to an empty value, is
# never changed. tools/macos/bench.sh sources this file for these two definitions.
GAME_VARS="BB_GPU_MERGE BB_TINY_READBACK BB_READBACK_SMALL_BUFFERS BB_SCALAR_COPY64_SYNC BB_SCALAR_COPY64_DEFER BB_COPY64_EOP_READBACK BB_READBACK_SMALL_GATE BB_SKIP_SHADERS"
CALLER_VARS=" "
for var in $GAME_VARS; do
    # BB_RUN_SH_SET lists what game_defaults exported: the in-game restart runs run.sh again with the game's
    # environment, and those values are not the caller's.
    case " ${BB_RUN_SH_SET-} " in *" $var "*) unset "$var"; continue ;; esac
    [ -n "${!var+x}" ] && CALLER_VARS="$CALLER_VARS$var "
done

# game_defaults <executable name>: exports the settings of that executable and sets GAME_LINE.
game_defaults() {
    local key merge="" skip="" tiny=0 small=0 sync=0 defer=0 copyeop="" var value overrides="" exported="" note=""
    case "$1" in
        eboot.bin)             key=u1; sync=2; defer=1
                               # macOS differs from run.py: the owner played U1 to "Showdown" without the copy
                               # (no crash), and it costs 8.5 fps here (docs/macos/M7-u2-u3.md, rounds 2 and 3).
                               if [ "$(uname -s)" = Darwin ]; then
                                   sync=0; defer=0
                                   case "$CALLER_VARS" in
                                       *" BB_SCALAR_COPY64_SYNC "*) ;;
                                       *) note=" (macOS default)" ;;
                                   esac
                               fi ;;
        big2-ps4_Shipping.elf) key=u2; merge=0; tiny=1; small=1; sync=2; defer=1
                               # BB_U2_FAST=1: faster, with wrong rendering (black guns; docs/macos/M7-u2-u3.md,
                               # round 4). Aiming stays sharp (tiny read-backs on). A caller's values still win.
                               if [ "${BB_U2_FAST-}" = 1 ]; then
                                   merge=""; small=0; sync=0; defer=0; note=" (BB_U2_FAST)"
                               fi ;;
        big3-ps4_Shipping.elf) key=u3; tiny=1; small=1; copyeop=1
                               # Round 14: round 13 ran the cloth solvers with GPU merge on and nothing skipped; an owner
                               # session crashed in the game's allocator at 0xd9d120 (heap garbage). It could not be
                               # reproduced or fixed (30 min soak, heap checker: 0 events), so the settings the owner
                               # played an hour with are the default again (docs/macos/M7-u2-u3.md, round 14).
                               # macOS differs from run.py: with GPU merge on, Drake's jacket bursts into
                               # screen-filling triangles. Without it the jacket's lower part is still drawn
                               # wrong (docs/macos/M7-u2-u3.md, round 4).
                               if [ "$(uname -s)" = Darwin ]; then
                                   merge=0
                                   case "$CALLER_VARS" in
                                       *" BB_GPU_MERGE "*) ;;
                                       *) note=" (GPU_MERGE=0: macOS default)" ;;
                                   esac
                                   # Cloth solvers that still go wrong on MoltenVK, also with the LDS barriers (round
                                   # 12): 809864d3 bursts the awnings, e0463cdf / 4e4d676b cut Drake's / Sully's
                                   # jacket short, 1c957b01 writes NaN into the game's heap. Skipping leaves cloth
                                   # static (and young Nate's satchel, which follows 809864d3, sticking out).
                                   # A caller's BB_SKIP_SHADERS wins; empty disables.
                                   skip=809864d3,4e4d676b,e0463cdf,1c957b01
                               fi ;;
        *)                     key="$1" ;;
    esac
    # As run.py: a caller's BB_SCALAR_COPY64_SYNC also leaves BB_SCALAR_COPY64_DEFER alone.
    case "$CALLER_VARS" in *" BB_SCALAR_COPY64_SYNC "*) defer="" ;; esac
    for var in $GAME_VARS; do
        case "$var" in
            BB_GPU_MERGE)              value="$merge" ;;
            BB_TINY_READBACK)          value="$tiny" ;;
            BB_READBACK_SMALL_BUFFERS) value="$small" ;;
            BB_SCALAR_COPY64_SYNC)     value="$sync" ;;
            BB_SCALAR_COPY64_DEFER)    value="$defer" ;;
            BB_COPY64_EOP_READBACK)    value="$copyeop" ;;
            BB_READBACK_SMALL_GATE)    value="" ;;   # as run.py: only a caller's value
            BB_SKIP_SHADERS)           value="$skip" ;;
        esac
        case "$CALLER_VARS" in
            *" $var "*) overrides="$overrides${overrides:+ }$var=${!var}" ;;
            *) if [ -n "$value" ]; then export "$var=$value"; exported="$exported $var"; else unset "$var"; fi ;;
        esac
    done
    export BB_RUN_SH_SET="$exported"
    GAME_LINE="Game $key: GPU_MERGE=${BB_GPU_MERGE-unset} TINY_READBACK=${BB_TINY_READBACK-unset}"
    GAME_LINE="$GAME_LINE READBACK_SMALL_BUFFERS=${BB_READBACK_SMALL_BUFFERS-unset}"
    GAME_LINE="$GAME_LINE SCALAR_COPY64_SYNC=${BB_SCALAR_COPY64_SYNC-unset}/DEFER=${BB_SCALAR_COPY64_DEFER-unset}$note"
    GAME_LINE="$GAME_LINE COPY64_EOP_READBACK=${BB_COPY64_EOP_READBACK-unset}"
    GAME_LINE="$GAME_LINE READBACK_SMALL_GATE=${BB_READBACK_SMALL_GATE-unset} JITTER_PS=${BB_JITTER_PS-unset}"
    if [ -n "$skip" ]; then
        case "$CALLER_VARS" in
            *" BB_SKIP_SHADERS "*) ;;
            *) GAME_LINE="$GAME_LINE SKIP_SHADERS=$BB_SKIP_SHADERS (macOS default)" ;;
        esac
    fi
    GAME_LINE="$GAME_LINE (caller overrides: ${overrides:-none})"
}

# Sourced (bench.sh): the definitions above only.
[ "${BASH_SOURCE[0]}" != "$0" ] && return 0

PORT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# A macOS package (packaging/macos/package.sh) is recognised by its bundled driver file.
PACKAGED=""
if [ "$(uname -s)" = Darwin ] && [ -f "$PORT/bin/MoltenVK_icd.json" ]; then PACKAGED=1; fi
if [ -n "$PACKAGED" ] && [ -z "${BB_GAME_DIR:-}" ]; then
    echo "ERROR: BB_GAME_DIR is not set. Set it to your game folder (the one with eboot.bin), for example:" >&2
    echo "  BB_GAME_DIR=/path/to/CUSA02344 ./run.sh" >&2
    exit 1
fi
GAME="${BB_GAME_DIR:?Defina BB_GAME_DIR com a pasta do jogo (com eboot.bin)}"
EXE_NAME="${BB_EXE:-u1}"

case "$EXE_NAME" in
    u1) EXE="eboot.bin" ;;
    u2) EXE="big2-ps4_Shipping.elf" ;;
    u3) EXE="big3-ps4_Shipping.elf" ;;
    *)  EXE="$EXE_NAME" ;;
esac

# Where run.sh writes: next to itself, except inside "Uncharted Collection.app" (packaging/macos), where nothing
# may be written (the app can be read-only, and a changed file breaks its signature).
DATA_DIR="$PORT"
case "$PORT" in
    *.app/Contents/Resources/*)
        DATA_DIR="${BB_APP_DATA_DIR:-$HOME/Library/Application Support/Uncharted Collection}"
        export PYTHONDONTWRITEBYTECODE=1 ;;
esac
USER_DIR="${BB_USER_DIR:-$DATA_DIR/user}"
OUT_ROOT="${BB_OUT_DIR:-$DATA_DIR/out}"
OUT="$OUT_ROOT/${EXE%.*}"
PROBE="$PORT/out/bb-probe"
[ -n "$PACKAGED" ] && PROBE="$PORT/bin/bb-probe"

# As run.py: the executable itself must be there. In a collection folder eboot.bin is Uncharted 1, so a
# missing big2/big3 is an incomplete dump: eboot.bin is never started in its place. Called for each
# executable (prepare_all, also after a switch).
require_exe() {
    if [ ! -f "$GAME/$EXE" ]; then
        echo "ERROR: No $EXE in $GAME: the game dump is incomplete (extract the game again) or the wrong folder is chosen for this game." >&2
        exit 1
    fi
}
require_exe
if [ -n "$PACKAGED" ]; then
    # Without Apple's Command Line Tools, /usr/bin/python3 is only a stub.
    if ! python3 -c '' >/dev/null 2>&1; then
        echo "ERROR: python3 does not work. Install Apple's Command Line Tools: xcode-select --install" >&2
        exit 1
    fi
fi
if [ ! -x "$PROBE" ]; then
    echo "ERRO: bb-probe não encontrado em $PROBE" >&2
    exit 1
fi

mkdir -p "$OUT" "$USER_DIR"

if [ "$(uname -s)" = Darwin ]; then
    # macOS: bb-probe is an x86_64 binary under Rosetta 2; without this cpuid hides AVX and bb-probe stops
    # (Rosetta translates the instructions regardless; docs/macos/M2-memory.md).
    export ROSETTA_ADVERTISE_AVX=1

    # A package carries the loader and MoltenVK in bin/ and neither needs nor reads VULKAN_SDK.
    if [ -z "$PACKAGED" ]; then
        # The same default as build.sh: the LunarG SDK for macOS. Needed at run time for libvulkan (the loader).
        export VULKAN_SDK="${VULKAN_SDK:-$HOME/VulkanSDK/1.4.363.0/macOS}"
        if [ ! -d "$VULKAN_SDK" ]; then
            echo "ERROR: Vulkan SDK not found at $VULKAN_SDK" >&2
            echo "Install the LunarG Vulkan SDK 1.4.363.0 for macOS in ~/VulkanSDK, or set VULKAN_SDK to its macOS folder" >&2
            echo "(e.g. VULKAN_SDK=/path/to/VulkanSDK/<version>/macOS ./run.sh). See docs/MACOS_BUILD.md." >&2
            exit 1
        fi
    fi

    # The Vulkan loader finds no driver on its own ("ErrorIncompatibleDriver"): the SDK's setup-env.sh points it
    # at the SDK's ICD folder. Point it at MoltenVK only (the folder also has KosmicKrisp, which is arm64-only
    # and cannot load into this x86_64 process). VK_ICD_FILENAMES is the name older loaders read. Neither is
    # set if the caller already chose a driver with either variable.
    # Not set, because the game does not need them: DYLD_LIBRARY_PATH (bb-probe and libbbgpu carry an rpath to
    # $VULKAN_SDK/lib from build time), VK_ADD_LAYER_PATH (only for validation layers, which stay off) and PATH.
    if [ -n "$PACKAGED" ]; then
        MVK_ICD="$PORT/bin/MoltenVK_icd.json"
    else
        MVK_ICD="$VULKAN_SDK/share/vulkan/icd.d/MoltenVK_icd.json"
    fi
    if [ -z "${VK_DRIVER_FILES:-}" ] && [ -z "${VK_ICD_FILENAMES:-}" ]; then
        if [ ! -f "$MVK_ICD" ]; then
            echo "ERROR: MoltenVK driver file not found: $MVK_ICD" >&2
            echo "The Vulkan SDK at $VULKAN_SDK looks incomplete; reinstall it, or set VK_DRIVER_FILES to a Vulkan driver (.json)." >&2
            exit 1
        fi
        export VK_DRIVER_FILES="$MVK_ICD"
        export VK_ICD_FILENAMES="$MVK_ICD"
        ICD_STATE=found
    else
        ICD_STATE="set by caller (${VK_DRIVER_FILES:-$VK_ICD_FILENAMES})"
    fi

    # MoltenVK is GPU 0; KosmicKrisp (arm64-only) is not usable under Rosetta.
    export BB_GPU_ID="${BB_GPU_ID:-0}"
    if [ -n "$PACKAGED" ]; then
        [ "$ICD_STATE" = found ] && ICD_STATE=bundled
        echo "macOS: package, MoltenVK ICD $ICD_STATE, BB_GPU_ID=$BB_GPU_ID"
    else
        echo "macOS: VULKAN_SDK=$VULKAN_SDK, MoltenVK ICD $ICD_STATE, BB_GPU_ID=$BB_GPU_ID"
    fi
fi
export PYTHONUTF8=1
export PYTHONIOENCODING=utf-8
export BB_CONFIG="${BB_CONFIG:-$DATA_DIR/bbport.ini}"
export BB_INPUT_CONFIG="${BB_INPUT_CONFIG:-$DATA_DIR/input.ini}"
export BB_GPU_USER_DIR="$USER_DIR"
export BB_VBLANK_HZ="${BB_VBLANK_HZ:-60}"
export BB_VELOCITY_PS="${BB_VELOCITY_PS:-f4b18264}"
export BB_UPSCALE_BEFORE_CS="${BB_UPSCALE_BEFORE_CS:-aec539f0}"
export BB_HUDLESS_PS="${BB_HUDLESS_PS:-484cdbf5}"
export BB_JITTER_PS="${BB_JITTER_PS-f614041e,b2a42acf,1a08df2d}"
export BB_LOADEXEC_FILE="$OUT_ROOT/loadexec.txt"
# After a switch: the arguments the game gave the next executable (one per line, the guest path first).
GUEST_ARGV="$OUT_ROOT/guest-argv.txt"
GUEST_ARGS=()

prepare_all() {
    require_exe
    echo "Preparando $EXE ..."
    python3 "$PORT/scripts/prepare.py" "$GAME" --out "$OUT" --exe "$EXE"
    python3 "$PORT/scripts/link_modules.py" "$GAME" --out "$OUT" --exe "$EXE"
    python3 "$PORT/scripts/content_profile.py" "$GAME" --out "$OUT" --sku "${BB_CONTENT_SKU:-full}"
}

prepare_all

# macOS: the probe output is also written to $USER_DIR/last_run.log (one file per run.sh call,
# appended across loadexec switches). tee ignores the signals that end a run (the app sends SIGTERM to the whole
# process group, Ctrl+C is SIGINT): it must take bb-probe's last lines, or bb-probe gets SIGPIPE while closing.
LAST_RUN_LOG="$USER_DIR/last_run.log"
[ "$(uname -s)" = Darwin ] && : > "$LAST_RUN_LOG"

# macOS: sets FIRST_START to a message when this build has not started this game yet (a new install, an update or a macOS update): Rosetta
# translates the program and Metal compiles the first shaders before anything is drawn. bb-probe writes the stamp when it
# has presented the first frame. The app's launcher looks for "First start of " in this output (launcher.m).
first_start_note() {
    local library="$PORT/out/gpu/libbbgpu.dylib" name
    [ -n "$PACKAGED" ] && library="$PORT/bin/libbbgpu.dylib"
    case "$EXE" in
        eboot.bin)             name="Uncharted 1" ;;
        big2-ps4_Shipping.elf) name="Uncharted 2" ;;
        big3-ps4_Shipping.elf) name="Uncharted 3" ;;
        *)                     name="$EXE" ;;
    esac
    export BB_START_STAMP_FILE="$USER_DIR/started-${EXE%.*}.txt"
    BB_START_STAMP="$(stat -f '%z-%m' "$PROBE" "$library" 2>/dev/null | tr '\n' ' ')macOS $(sw_vers -buildVersion)"
    export BB_START_STAMP
    FIRST_START=""
    if [ "$(cat "$BB_START_STAMP_FILE" 2>/dev/null)" != "$BB_START_STAMP" ]; then
        FIRST_START="First start of $name with this version: preparing shaders, this can take a minute. Later starts are fast."
    fi
}

while true; do
    rm -f "$BB_LOADEXEC_FILE"
    game_defaults "$EXE"
    export BB_EXE="$EXE"    # as run.py: an in-game restart starts the running game again
    if [ "$(uname -s)" = Darwin ]; then
        echo "$GAME_LINE" | tee -a "$LAST_RUN_LOG"
        first_start_note    # exports, so not in a pipe
        [ -n "$FIRST_START" ] && echo "$FIRST_START" | tee -a "$LAST_RUN_LOG"
        "$PROBE" "$OUT/boot-linked.bin" \
            --content-profile "$OUT/content.bin" \
            --app0 "$GAME" \
            --user "$USER_DIR" \
            --timeout "${BB_TIMEOUT:-0}" \
            "${GUEST_ARGS[@]}" \
            "$@" 2>&1 | (trap '' HUP INT TERM; exec tee -a "$LAST_RUN_LOG")
        code=${PIPESTATUS[0]}
    else
        echo "$GAME_LINE"
        "$PROBE" "$OUT/boot-linked.bin" \
            --content-profile "$OUT/content.bin" \
            --app0 "$GAME" \
            --user "$USER_DIR" \
            --timeout "${BB_TIMEOUT:-0}" \
            "${GUEST_ARGS[@]}" \
            "$@"
        code=$?
    fi

    if [ "$code" -ne 101 ] || [ ! -f "$BB_LOADEXEC_FILE" ]; then
        exit "$code"
    fi

    NEW_EXE=$(basename "$(head -n 1 "$BB_LOADEXEC_FILE" | tr -d '\r')")
    if [ -z "$NEW_EXE" ]; then
        echo "ERRO: loadexec.txt vazio" >&2
        exit 1
    fi
    echo ">>> Trocando para $NEW_EXE"
    cp "$BB_LOADEXEC_FILE" "$GUEST_ARGV"
    GUEST_ARGS=(--guest-argv "$GUEST_ARGV")
    EXE="$NEW_EXE"
    OUT="$OUT_ROOT/${EXE%.*}"
    mkdir -p "$OUT"
    prepare_all
done
