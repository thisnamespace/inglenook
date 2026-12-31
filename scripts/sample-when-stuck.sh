#!/bin/bash
# Runs beside the UI tests on a CI Mac. When Inglenook in the simulator keeps a core busy for a minute, it prints
# where the main thread is, so a test that ends with "main thread busy" or "Timed out while evaluating UI query" says
# which screen did it. The report with the screenshots can't be read from every place an agent works, and the log can.
#
#   scripts/sample-when-stuck.sh & ... kill $!
#
# At most three samples in a run, each of 3 seconds and cut to the main thread's busiest path. The simulator has only
# invented names in it (AGENTS.md rule 7), and a sample holds function names, not what is on screen.
set -uo pipefail

busy=0
taken=0
while [ "$taken" -lt 3 ]; do
    sleep 10
    # The newest one: a test ends the last app before it starts another.
    line="$(ps -Ao pid=,pcpu=,comm= | awk '/\/Inglenook\.app\/Inglenook$/ { p = $1; c = $2 } END { if (p) printf "%d %d", p, c }')"
    pid="${line%% *}"
    cpu="${line##* }"
    if [ -n "$pid" ] && [ "$cpu" -ge 80 ]; then busy=$((busy + 1)); else busy=0; fi
    # Or waiting on something that never comes, which takes no CPU: the test log has had nothing new for five minutes.
    quiet=0
    if [ -n "$pid" ] && [ -f tests.log ] && [ $(($(date +%s) - $(stat -f %m tests.log))) -ge 300 ]; then quiet=1; fi
    [ "$busy" -ge 6 ] || [ "$quiet" -eq 1 ] || continue
    busy=0
    taken=$((taken + 1))
    out="$(mktemp)"
    sample "$pid" 3 -mayDie -file "$out" >/dev/null 2>&1 || { rm -f "$out"; continue; }
    echo "--- Inglenook seems stuck (${cpu}% CPU, test log quiet: $quiet). Its main thread, sample $taken:"
    awk '/^Call graph:/ { on = 1; next } on && /^    [0-9]+ Thread_/ { n++; if (n > 1) exit } on { print }' "$out" \
        | grep -E 'Inglenook|SwiftUI|UIKit|AttributeGraph' | cut -c1-240 | awk 'NR <= 60 || /in Inglenook/' | head -160
    echo "--- The functions it spent longest in:"
    awk '/^Sort by top of stack/ { on = 1 } on { print } /^Binary Images/ { exit }' "$out" | head -20
    rm -f "$out"
    # One quiet spell isn't to use all three samples.
    [ "$quiet" -eq 0 ] || sleep 300
done
