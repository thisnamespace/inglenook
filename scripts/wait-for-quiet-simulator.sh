#!/bin/bash
# Waits until a newly booted simulator has finished setting itself up. For its first minutes a new
# simulator compiles Metal shaders and runs every system widget and wallpaper extension once, about
# six cores' worth on a Mac with plenty to spare (measured 14 Dec 2026), and far longer on a CI
# runner. UI tests started meanwhile wait for an app that never goes idle, and time out: the
# "runner stalls" of runs 49171109247 and 49184903282.
#
#   scripts/wait-for-quiet-simulator.sh [most minutes, default 15]
#
# Quiet is the simulator's processes using under 80% of one core, three samples in a row, 10
# seconds apart. Past the limit it carries on regardless, and says so.
set -uo pipefail

LIMIT_MINUTES="${1:-15}"
start=$(date +%s)
quiet=0
last_report=0

# Every simulator process runs from the runtime's Profiles/Runtimes folder.
simulator_cpu() {
    ps -Ao pcpu=,command= | awk '/\/Profiles\/Runtimes\// { sum += $1 } END { printf "%d", sum }'
}

if [ "$(ps -Ao command= | grep -c '/Profiles/Runtimes/')" -le 1 ]; then
    echo "::warning::No simulator processes found to watch. Testing without waiting."
    exit 0
fi

while :; do
    cpu="$(simulator_cpu)"
    elapsed=$(( $(date +%s) - start ))
    if [ "$cpu" -lt 80 ]; then
        quiet=$((quiet + 1))
    else
        quiet=0
    fi
    if [ "$quiet" -ge 3 ]; then
        echo "The simulator is quiet (${cpu}% CPU) after $((elapsed / 60))m $((elapsed % 60))s."
        exit 0
    fi
    if [ $((elapsed - last_report)) -ge 60 ]; then
        echo "$((elapsed / 60))m: the simulator is using ${cpu}% CPU."
        last_report=$elapsed
    fi
    if [ "$elapsed" -ge $((LIMIT_MINUTES * 60)) ]; then
        echo "::warning::The simulator was still busy (${cpu}% CPU) after ${LIMIT_MINUTES} minutes. Testing anyway."
        exit 0
    fi
    sleep 10
done
