#!/usr/bin/env bash
# macOS benchmark (M5b, M7): a fixed starting point (U1: a chapter from "Chapters"; U2: "Continue"), then the
# owner's recorded pad route (BB_PAD_REPLAY) with BB_PERF_LOG=1. BB_EXE=u1 (default) or u2. One run writes
# out/bench/<label>-<n>.txt: mean fps, frame-time p50/p99,
# GPU-command-thread CPU and peak footprint over the replay window only. The game is quit afterwards.
#
#   tools/macos/bench.sh <label> [runs=1]
#
# Environment (all optional):
#   BB_EXE               u1 (default, route user/bench-route.pad) or u2 (route user/m7-u2-route.pad); the prepared
#                        image out/<executable name> must exist (run.sh writes it)
#   BB_GAME_DIR          game dump (default /Users/akserg/Projects/CUSA02344)
#   BENCH_USER_DIR       user directory of the runs (default out/bench/user-<game>, copied once from user/)
#   BENCH_BIN            directory with bb-probe and gpu/libbbgpu.dylib (default <repo>/out); lets variants
#                        built earlier keep their binaries (out/variants/<name>)
#   BENCH_ROUTE          pad recording (default: see BB_EXE); a route recorded at another checkpoint needs its own
#                        BENCH_USER_DIR and BENCH_SNAPSHOT, and gets its own reference frame
#   BENCH_SNAPSHOT       save data restored before every run (default out/bench/save-snapshot-<game>, taken from
#                        BENCH_USER_DIR if missing)
#   BENCH_U1_CHAPTER     U1 starting point: that chapter's start, from the "Chapters" menu (default 13, "Sanctuary?",
#                        the chapter user/bench-route.pad was recorded in; the save must have it unlocked);
#                        0 = "Continue" (the save's current checkpoint)
#   BENCH_FRAME_AT       replay second of the reference frame dump (default 60, u2: 30; 0 = none)
#   BENCH_SAMPLE_AT      replay second at which `sample <pid> ${BENCH_SAMPLE_S:-10}` runs (BENCH_SAMPLE_S: seconds, default 10) (default off); the report goes to
#                        BENCH_SAMPLE_FILE (default out/bench/<label>-<n>.sample.txt)
#   BENCH_ALLOW_BUSY=1   run although another bb-probe is running (exploration only: the numbers are not valid)
# A measured run refuses to start next to another bb-probe (waits, re-checking every 60 s); the Unity Editor state
# is recorded in the result file. BB_PAD_FILE makes the game ignore the host controller (BB_PAD_HOST unset).
#   BENCH_TRACE=1        BB_FRAME_TRACE=1: per-frame timing in out/bench/frames-<label>-<n>.txt (see gpu/shim/bbport_frame_trace.h)
#   BENCH_WARMUP=0       no warm-up. Default: every series starts with one replay that is run but not counted
#                        (out/bench/<label>-warmup.txt, header "warmup"): a rebuilt binary can invalidate the
#                        pipeline/shader cache, and a cold-cache run is 2-4 fps slower than a warm one.
#   any BB_* variable is passed on to the game (settings sweeps). The per-game settings are run.sh's
#                        (game_defaults); a value set by the caller wins, and each result file records them.
# user/ itself is never written: the runs use their own copy, and its save data is restored from a snapshot
# (BENCH_SNAPSHOT, taken on the first run) before every run, so every run starts from the same
# checkpoint. Delete the user directory and the snapshot to take the current save of user/ instead.
# BB_JITTER_PS is run.sh's default. Benchmarks made before cbabf67 used the old value, f614041e.
set -uo pipefail
export LC_ALL=C
PORT=$(cd -- "$(dirname -- "$0")/../.." && pwd)
label=${1:?usage: bench.sh <label> [runs]}
runs=${2:-1}
BIN=${BENCH_BIN:-$PORT/out}
GAME=${BB_GAME_DIR:-/Users/akserg/Projects/CUSA02344}
OUT=$PORT/out/bench
# Per game: the prepared image (as run.sh), the pad route, the first menu press (seconds after launch; the path
# itself is in menus() below) and the reference frame time.
key=${BB_EXE:-u1}
case $key in
    u1) exe=eboot; file=eboot.bin; route=bench-route.pad; menu_at=85; frame_at=60 ;;
    u2) exe=big2-ps4_Shipping; file=big2-ps4_Shipping.elf; route=m7-u2-route.pad; menu_at=40; frame_at=30 ;;
    *) echo "BB_EXE=$key: no menu path for this game (u1 or u2)" >&2; exit 1 ;;
esac
U1_CHAPTER=${BENCH_U1_CHAPTER:-13}
IMAGE=$PORT/out/$exe
ROUTE=${BENCH_ROUTE:-$PORT/user/$route}
FRAME_AT=${BENCH_FRAME_AT:-$frame_at}
USER_DIR=${BENCH_USER_DIR:-$OUT/user-$key}
SNAPSHOT=${BENCH_SNAPSHOT:-$OUT/save-snapshot-$key}
# The reference frame belongs to a route: another route than the game's default has its own.
REFERENCE=$OUT/reference-frame-$key.raw
[[ -n ${BENCH_ROUTE:-} ]] && REFERENCE=$OUT/reference-frame-$key-$(basename "$BENCH_ROUTE" .pad).raw
mkdir -p "$OUT"
[[ -f $IMAGE/boot-linked.bin && -f $IMAGE/content.bin ]] || { echo "no prepared image in $IMAGE (start BB_EXE=$key ./run.sh once)" >&2; exit 1; }
[[ -x $BIN/bb-probe && -f $BIN/gpu/libbbgpu.dylib || -x $BIN/bb-probe && $BIN == "$PORT/out" ]] || { echo "no bb-probe in $BIN" >&2; exit 1; }
[[ -f $ROUTE ]] || { echo "no pad recording $ROUTE" >&2; exit 1; }
route_ms=$(awk 'END {print $1}' "$ROUTE")

# Same environment as run.sh.
export VULKAN_SDK=${VULKAN_SDK:-$HOME/VulkanSDK/1.4.363.0/macOS}
if [[ -z ${VK_DRIVER_FILES:-} && -z ${VK_ICD_FILENAMES:-} ]]; then
    export VK_DRIVER_FILES=$VULKAN_SDK/share/vulkan/icd.d/MoltenVK_icd.json
    export VK_ICD_FILENAMES=$VK_DRIVER_FILES
fi
export ROSETTA_ADVERTISE_AVX=1 BB_GPU_ID=${BB_GPU_ID:-0} BB_PERF_LOG=1
export BB_CONFIG=${BB_CONFIG:-$PORT/bbport.ini} BB_INPUT_CONFIG=${BB_INPUT_CONFIG:-$PORT/input.ini}
export BB_GPU_USER_DIR=$USER_DIR BB_VBLANK_HZ=${BB_VBLANK_HZ:-60}
export BB_VELOCITY_PS=${BB_VELOCITY_PS:-f4b18264} BB_UPSCALE_BEFORE_CS=${BB_UPSCALE_BEFORE_CS:-aec539f0}
export BB_HUDLESS_PS=${BB_HUDLESS_PS:-484cdbf5} BB_LOADEXEC_FILE=$PORT/out/loadexec.txt
. "$PORT/run.sh"           # sourced: GAME_VARS and game_defaults only
# run.sh sets this default below the point where sourcing returns: take its line (a caller's value wins).
jitter_default=$(grep '^export BB_JITTER_PS=' "$PORT/run.sh") || { echo "no BB_JITTER_PS default in run.sh" >&2; exit 1; }
eval "$jitter_default"
game_defaults "$file"
echo "$GAME_LINE"
export BB_PAD_REPLAY=$ROUTE

if [[ ! -d $USER_DIR ]]; then
    rsync -a --exclude='*.log' --exclude='*.pad' --exclude=screenshots "$PORT/user/" "$USER_DIR/" || exit 1
    echo "user directory copied: $USER_DIR"
fi
if [[ ! -d $SNAPSHOT ]]; then
    cp -R "$USER_DIR/savedata" "$SNAPSHOT" || exit 1
    echo "save data snapshot taken: $SNAPSHOT"
fi

now() { python3 -c 'import time; print(time.time())'; }
lines() { wc -l < "$1" | tr -d ' '; }
press() { # press <tokens> : hold 0.3 s, release
    echo "$1" > "$PAD"; sleep 0.3; : > "$PAD"
}
tap() { # tap <token> <count> : single steps in a menu (a 0.3 s hold repeats and moves two entries)
    local i
    for (( i = 0; i < $2; i++ )); do echo "$1" > "$PAD"; sleep 0.1; : > "$PAD"; sleep 0.9; done
}
# From the title screen to the starting point. Status 1: the collection menu started another game.
u1_rights=0   # "right" presses from the collection menu's first entry (the last played game) to U1; found by trying
menus() {
    if [[ $key == u2 ]]; then   # title; Continue; "Friend Stats" OK, then the load
        press cross; sleep 10; press cross; sleep 10; press cross; sleep 45
        return 0
    fi
    press cross; sleep 11                                   # title -> collection menu
    tap right $u1_rights; press cross; sleep 10             # pick a game
    grep -aq "load executable" "$LOG" && return 1           # U2 or U3 start another executable, U1 does not
    sleep 15; press cross; sleep 8                          # U1 title -> main menu
    if (( U1_CHAPTER > 0 )); then
        tap down 3; press cross; sleep 5                    # Chapters
        tap right $((U1_CHAPTER - 1)); press cross; sleep 2 # the chapter selector opens on chapter 1
        tap down 3; press cross; sleep 4                    # Start Chapter
    else
        press cross; sleep 4                                # Continue
    fi
    press cross; sleep 40                                   # "Friend Stats" OK, then the load
}

proc_cpu_s() { ps -o time= -p "$1" 2>/dev/null | awk -F: '{t=0; for (i=1; i<=NF; i++) t=t*60+$i; printf "%.2f", t}'; }   # CPU seconds of a process
unity_cpu() { ps -axo pcpu,command | awk '/Unity\.app\/Contents\/MacOS\/Unity( |$)/ && !/awk/ {cpu+=$1} END {printf "%.0f", cpu}'; }
good=0
warm=$(( ${BENCH_WARMUP:-1} != 0 ))
while (( good < runs || warm )); do
    is_warm=$warm
    if (( is_warm )); then
        n=warmup; tag=$OUT/$label-warmup; rm -rf "$tag".*
    else
        n=1; while [[ -e $OUT/$label-$n.txt || -e $OUT/$label-$n.invalid.txt ]]; do ((n++)); done
        tag=$OUT/$label-$n
    fi
    PAD=$tag.pad; LOG=$tag.log; FRAMES=$tag.frames; DUMP=$tag.dump
    : > "$PAD"; rm -rf "$DUMP"; mkdir -p "$DUMP"; rm -f "$FRAMES"
    # No measured run next to another game copy: any bb-probe (the owner's included) makes us wait, re-checked every 60 s.
    if [[ ${BENCH_ALLOW_BUSY:-0} != 1 ]]; then
        while [[ -n $(pgrep -x bb-probe) ]]; do
            echo "$(date +%H:%M:%S) another bb-probe is running, waiting 60 s:"; pgrep -lx bb-probe | cut -c1-100
            sleep 60
        done
    fi
    # Unity Editor: a busy one (compiling, > 100% CPU) delays the run too, re-checked every 60 s; its state is recorded.
    if [[ ${BENCH_ALLOW_BUSY:-0} != 1 ]]; then
        while (( $(unity_cpu) > 100 )); do echo "$(date +%H:%M:%S) Unity Editor busy ($(unity_cpu)% CPU), waiting 60 s"; sleep 60; done
    fi
    unity_state=$(ps -axo pid,pcpu,comm | awk '/Unity\.app\/Contents\/MacOS\/Unity( |$)/ && !/awk/ {c++; cpu+=$2} END {printf "%d process(es), %.0f%% CPU", c, cpu}')
    load_before=$(uptime | sed 's/.*load averages*: //')
    if ioreg -n Root -d1 | grep -q 'CGSSessionScreenIsLocked"=Yes'; then screen_locked=yes; else screen_locked=no; fi
    rsync -a --delete "$SNAPSHOT/" "$USER_DIR/savedata/"
    echo "== $label run $n: $BIN"
    [[ ${BENCH_TRACE:-0} == 1 ]] && export BB_FRAME_TRACE=1 BB_FRAME_TRACE_FILE=$OUT/frames-$label-$n.txt
    export BB_PAD_FILE=$PAD BB_PERF_FRAMES=$FRAMES BB_FRAME_DUMP_TRIGGER=$tag.trigger BB_DUMP_DIR=$DUMP
    "$BIN/bb-probe" "$IMAGE/boot-linked.bin" --content-profile "$IMAGE/content.bin" \
        --app0 "$GAME" --user "$USER_DIR" --timeout 0 > "$LOG" 2>&1 < /dev/null &
    pid=$!
    start=$(now)
    # Contention monitor for the whole run: a busy Unity Editor (> 100% CPU) or a second bb-probe makes it invalid.
    ( while kill -0 $pid 2>/dev/null; do
          echo "$(unity_cpu) $(pgrep -x bb-probe | grep -vc "^$pid$")" >> "$tag.mon"; sleep 3
      done ) &
    monpid=$!
    elapsed() { python3 -c "import time; print(int(time.time()-$start))"; }
    # Menus: the title ("Press X to Begin") shows ~65 s after launch in U1, ~25 s in U2.
    while (( $(elapsed) < menu_at )); do kill -0 $pid 2>/dev/null || break; sleep 1; done
    if ! menus; then
        kill -TERM $pid 2>/dev/null; wait $pid 2>/dev/null; wait $monpid 2>/dev/null
        rm -rf "$DUMP" "$tag.mon"
        (( u1_rights < 2 )) || { echo "U1 not found in the collection menu"; exit 1; }
        u1_rights=$((u1_rights + 1))
        echo "the collection menu started another game: again with $u1_rights x right"
        continue
    fi
    if ! kill -0 $pid 2>/dev/null; then echo "game exited before the replay"; tail -5 "$LOG"; exit 1; fi
    touch "$tag.trigger"; sleep 3; raw=$(ls "$DUMP"/display_*.raw 2>/dev/null | head -1)
    [[ -n $raw ]] && python3 "$PORT/tools/macos/raw2png.py" "$raw" "$tag-start.png" --half; rm -f "$DUMP"/*.raw
    first=$(lines "$FRAMES")
    t_replay=$(now); cpu0=$(proc_cpu_s $pid)
    echo replay > "$PAD"
    until grep -aq "pad replay of" "$LOG" 2>/dev/null; do sleep 0.2; done
    grep -a "pad replay of" "$LOG"
    framed=0; sampled=0
    until grep -aq "pad replay finished" "$LOG"; do
        kill -0 $pid 2>/dev/null || { echo "game exited during the replay"; break; }
        at=$(python3 -c "print(int(time.time()-$t_replay))" 2>/dev/null || python3 -c "import time; print(int(time.time()-$t_replay))")
        if (( FRAME_AT > 0 && framed == 0 && at >= FRAME_AT )); then touch "$tag.trigger"; framed=1; fi
        if [[ -n ${BENCH_SAMPLE_AT:-} ]] && (( sampled == 0 && at >= BENCH_SAMPLE_AT )); then
            sampled=1
            sample $pid ${BENCH_SAMPLE_S:-10} -file "${BENCH_SAMPLE_FILE:-$tag.sample.txt}" > "$tag.sample.out" 2>&1
        fi
        if (( at > route_ms / 1000 + 90 )); then echo "replay did not finish"; break; fi
        sleep 0.5
    done
    last=$(lines "$FRAMES"); cpu1=$(proc_cpu_s $pid); t_end=$(now)
    # the reference frame (guest display buffer, 1920x1080)
    raw=$(ls "$DUMP"/display_*.raw 2>/dev/null | head -1)
    if [[ -n $raw ]]; then
        python3 "$PORT/tools/macos/raw2png.py" "$raw" "$tag.png" --half
        [[ -f $REFERENCE ]] || cp "$raw" "$REFERENCE"
        python3 "$PORT/tools/macos/imgdiff.py" "$REFERENCE" "$raw" > "$tag.imgdiff" 2>&1
    fi
    kill -TERM $pid 2>/dev/null; wait $pid 2>/dev/null; wait $monpid 2>/dev/null
    rm -rf "$DUMP" "$tag.trigger"
    {
        (( is_warm )) && echo "warmup=1 (not counted)"
        echo "label=$label run=$n"
        echo "game=$key"
        [[ $key == u1 ]] && echo "u1_chapter=$U1_CHAPTER"
        echo "route=$ROUTE snapshot=$SNAPSHOT"
        echo "settings=$GAME_LINE"
        echo "side_queue=$(grep -a -m1 '^GPU: side queue' "$LOG" || echo "no extra family taken")${BB_SIDE_QUEUE+ BB_SIDE_QUEUE=$BB_SIDE_QUEUE}"
        echo "screen_locked=$screen_locked (at start)"
        echo "bin=$BIN"
        echo "date=$(date '+%Y-%m-%d %H:%M:%S')"
        echo "unity=$unity_state (at start; load avg $load_before)"
        pgrep -x bb-probe | wc -l | awk '{print "bb_probe_processes_at_end=" $1}'
        python3 "$PORT/tools/macos/bench_report.py" "$FRAMES" "$LOG" "$first" "$last"
        python3 -c "print('process_cpu_pct=%.0f' % (100*($cpu1-$cpu0)/($t_end-$t_replay)))" 2>/dev/null
        [[ -f $tag.imgdiff ]] && echo "frame_vs_reference: $(cat "$tag.imgdiff")"
        awk '{if ($1 > u) u = $1; if ($2 > p) p = $2} END {printf "max_unity_cpu_pct=%d max_other_bb_probe=%d\n", u, p}' "$tag.mon"
    } > "$tag.txt"
    read -r max_unity max_other < <(awk '{if ($1 > u) u = $1; if ($2 > p) p = $2} END {print u + 0, p + 0}' "$tag.mon")
    if (( is_warm )); then
        warm=0; echo "warm-up done (not counted): $(grep -E 'mean_fps|frames_over_20ms' "$tag.txt" | tr '\n' ' ')"
    elif [[ ${BENCH_ALLOW_BUSY:-0} != 1 ]] && (( max_unity > 100 || max_other > 0 )); then
        mv "$tag.txt" "$tag.invalid.txt"
        echo "run $n INVALID (Unity up to ${max_unity}% CPU, other bb-probe: $max_other): redone"
        (( good == 0 )) && rm -f "$REFERENCE"
    else
        cat "$tag.txt"; good=$((good + 1))   # not ((good++)): its status 1 failed a one-run series
    fi
done
