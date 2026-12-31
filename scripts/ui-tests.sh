#!/bin/bash
# Runs the iPhone and iPad UI tests on this Mac. A pull request's CI runs only the privacy checks;
# the rest run once a week, and here before you push a change to what people see.
#
#   scripts/ui-tests.sh audit                 the accessibility audit, on an iPad
#   scripts/ui-tests.sh flows                 FlowTests, on an iPhone
#   scripts/ui-tests.sh brain                 BrainFlowTests, on an iPhone
#   scripts/ui-tests.sh privacy               what a pull request runs
#   scripts/ui-tests.sh device                DeviceFlowTests, with invented photos added
#   scripts/ui-tests.sh all                   all of the above but device, one after another
#   scripts/ui-tests.sh audit testTravelPassesTheAudit
#                                             one test of that set
#                                             (or AccessibilityAuditTests/testTravelPassesTheAudit)
#
# A run fails if fewer tests ran than it was given, none included, and a test name the set's
# class doesn't have is refused before anything is built.
#   SHARDS=1 scripts/ui-tests.sh flows        on one simulator, showing the tests as they run
#
# The app is built once. A set's tests are then dealt out to several simulators that run at the
# same time: half as many as the Mac has performance cores, 4 at most, or the number in SHARDS.
# Each simulator's output goes to a log in build/ui-tests, and the lines that say what ran and
# what failed are printed when it finishes.
#
# The iPhone is an iPhone 17 Pro named "Inglenook iPhone 17 Pro", as on CI, made if it's missing.
# IPHONE and IPAD pick other simulators by name, for example IPAD="iPad Air 13-inch (M4)". The
# extra simulators are the same model on the same iOS, named after the first with "shard 2" and
# so on, and made the first time they are needed.
set -euo pipefail
cd "$(dirname "$0")/.."

IPHONE="${IPHONE:-Inglenook iPhone 17 Pro}"
IPAD="${IPAD:-}"
OUT="build/ui-tests"
DERIVED="$OUT/DerivedData"

usage() {
    sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
}

[ $# -ge 1 ] || usage
MODE="$1"
shift
# A test may be given as "testName" or "Class/testName". The class is the set's own either way.
ONLY="${1:-}"
ONLY="${ONLY##*/}"

# Each set takes the lock below for itself, so "all" must not hold it. It used to, and its first
# set then waited for the lock without end.
if [ "$MODE" = all ]; then
    [ -z "$ONLY" ] || usage
    "$0" privacy && "$0" flows && "$0" brain && "$0" audit
    exit
fi

# How many simulators run at once. Half the performance cores, 4 at most, is a guess at what a
# Mac runs without slowing the tests into timeouts. It has not been measured.
if [ -z "${SHARDS:-}" ]; then
    cores="$(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || sysctl -n hw.physicalcpu 2>/dev/null || echo 4)"
    SHARDS=$((cores / 2))
    [ "$SHARDS" -ge 1 ] || SHARDS=1
    [ "$SHARDS" -le 4 ] || SHARDS=4
fi
case "$SHARDS" in
    ''|*[!0-9]*|0) echo "SHARDS is how many simulators to use: 1 or more." >&2; exit 2 ;;
esac

[ -d Inglenook.xcodeproj ] || scripts/setup-mac.sh --no-open

# One run at a time on this Mac, across sessions and worktrees. Two runs at once on the same
# simulator stop each other's app, and a test then fails with "application is not running"
# (22 Dec 2026). A run's own simulators are its alone, so they can go together. A second run
# waits here for the first. A lock whose process has gone is taken over.
LOCK="/tmp/inglenook-ui-tests.lock"
waited=0
until mkdir "$LOCK" 2>/dev/null; do
    holder="$(cat "$LOCK/pid" 2>/dev/null || true)"
    if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
        rm -rf "$LOCK"
        continue
    fi
    [ "$waited" -eq 0 ] && echo "Another UI test run is going (process ${holder:-unknown}). Waiting for it." >&2
    waited=1
    sleep 10
done
echo $$ > "$LOCK/pid"
# shellcheck disable=SC2046 # one process id an argument
trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$LOCK"' EXIT

# The udid of an available simulator: the named one, or for an iPad with no name the first
# the newest runtime has.
simulator() {
    xcrun simctl list devices available -j | python3 -c "
import json, re, sys
want, kind = sys.argv[1], sys.argv[2]
runtimes = json.load(sys.stdin)['devices']
ios = sorted((r for r in runtimes if re.search(r'SimRuntime\.iOS-\d+-\d+$', r)),
             key=lambda r: [int(n) for n in re.findall(r'\d+', r.split('.')[-1])], reverse=True)
for runtime in ios:
    for d in runtimes[runtime]:
        if (want and d['name'] == want) or (not want and d['name'].startswith(kind)):
            print(d['udid'])
            sys.exit()
" "$1" "$2"
}

# The simulator for shard N of a run, left in SIM. Shard 1 is the set's own simulator. The others
# are the same model on the same iOS, named after it. MADE says one was made just now.
MADE=0
shard_simulator() {
    local base="$1" n="$2" found udid name type runtime
    SIM="$base"
    [ "$n" -gt 1 ] || return 0
    found="$(xcrun simctl list devices available -j | python3 -c "
import json, sys
base, n = sys.argv[1], sys.argv[2]
for runtime, devices in json.load(sys.stdin)['devices'].items():
    for d in devices:
        if d['udid'] == base:
            name = d['name'] + ' shard ' + n
            copy = next((c['udid'] for c in devices if c['name'] == name), '')
            print('|'.join([copy, name, d['deviceTypeIdentifier'], runtime]))
" "$base" "$n")"
    IFS='|' read -r udid name type runtime <<< "$found"
    if [ -z "$udid" ]; then
        [ -n "$type" ] || { echo "Can't tell which model simulator $base is, to make another." >&2; exit 1; }
        udid="$(xcrun simctl create "$name" "$type" "$runtime")"
        MADE=1
    fi
    SIM="$udid"
}

# A simulator's name from its udid. Read as JSON, since a name can hold brackets of its own.
simulator_name() {
    xcrun simctl list devices -j | python3 -c "
import json, sys
print(next((d['name'] for ds in json.load(sys.stdin)['devices'].values() for d in ds if d['udid'] == sys.argv[1]), sys.argv[1]))
" "$1"
}

# The tests a set names, one "Class/test" a line. Xcode's own parallel testing deals out whole
# classes, and each set here is one class, so the tests are read from the class's file instead.
tests_of() {
    local spec
    for spec in "$@"; do
        spec="${spec#-only-testing:InglenookUITests/}"
        case "$spec" in
            */*) echo "$spec" ;;
            *)
                [ -f "UITests/$spec.swift" ] || { echo "No UITests/$spec.swift to read the tests from." >&2; return 1; }
                sed -nE "s|^[[:space:]]*func (test[A-Za-z0-9_]*)\(\).*|$spec/\1|p" "UITests/$spec.swift" ;;
        esac
    done
}

# How many tests a log says ran: xcodebuild's last "Executed" line is the whole run's.
executed() {
    { grep -oE "Executed [0-9]+ tests?" "$1" || true; } | tail -1 | grep -oE "[0-9]+" || echo 0
}

# Fails, saying so, when a log ran fewer tests than it was given: a run of none passes otherwise.
ran_all() {
    local ran
    ran="$(executed "$1")"
    if [ "$ran" -lt "$2" ]; then
        echo "Only $ran of $2 tests ran. Log: $1" >&2
        return 1
    fi
}

run() {
    local kind="$1" name="$2" specs="$3" photos="${4:-0}"
    local sim
    sim="$(simulator "$name" "$kind")"
    if [ -z "$sim" ] && [ "$name" = "Inglenook iPhone 17 Pro" ]; then
        local runtime
        runtime="$(xcrun simctl list runtimes available | grep -oE 'com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9]+-[0-9]+$' | sort -t- -k2,2n -k3,3n | tail -1)"
        sim="$(xcrun simctl create "$name" "iPhone 17 Pro" "$runtime")"
    fi
    if [ -z "$sim" ]; then
        echo "No ${name:-$kind} simulator. Make one in Xcode, Window, Devices and Simulators." >&2
        exit 1
    fi

    local tests count
    if [ -n "$ONLY" ]; then
        # One test of the set: the class from the set, the test given.
        local class="${specs%% *}"
        class="${class#-only-testing:InglenookUITests/}"
        tests="${class%%/*}/$ONLY"
        # A name the class doesn't have ran nothing and still passed (25 Dec 2026).
        grep -qE "func $ONLY\(\)" "UITests/${class%%/*}.swift" ||
            { echo "UITests/${class%%/*}.swift has no test called $ONLY." >&2; exit 1; }
    else
        # shellcheck disable=SC2086 # the set is several arguments
        tests="$(tests_of $specs)"
    fi
    count="$(printf '%s\n' "$tests" | grep -c .)" || true
    [ "$count" -ge 1 ] || { echo "No tests found for $specs." >&2; exit 1; }
    local shards="$SHARDS"
    [ "$shards" -le "$count" ] || shards="$count"

    # Dealt out in turn, so each simulator gets tests from all through the file.
    local -a only counts sims pids
    local n i=0 test
    while IFS= read -r test; do
        n=$((i % shards + 1))
        only[n]="${only[n]:-} -only-testing:InglenookUITests/$test"
        counts[n]=$((${counts[n]:-0} + 1))
        i=$((i + 1))
    done <<< "$tests"

    # Built once, for any simulator, as CI's "iPhone and iPad build" job does. Every simulator
    # then runs this build.
    mkdir -p "$OUT"
    echo "Building the app and its tests. Log: $OUT/build.log"
    if ! xcodebuild build-for-testing -project Inglenook.xcodeproj -scheme Inglenook \
        -destination "generic/platform=iOS Simulator" -derivedDataPath "$DERIVED" \
        ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO > "$OUT/build.log" 2>&1; then
        grep -E "error:|BUILD FAILED" "$OUT/build.log" | cut -c1-300 | tail -40 >&2 || true
        echo "The build failed. The whole log is in $OUT/build.log." >&2
        exit 1
    fi
    local xctestrun
    # shellcheck disable=SC2012 # the newest, should an older Xcode have left one
    xctestrun="$(ls -t "$DERIVED"/Build/Products/*.xctestrun 2>/dev/null | head -1 || true)"
    [ -n "$xctestrun" ] || { echo "The build left no .xctestrun file in $DERIVED/Build/Products." >&2; exit 1; }

    for ((n = 1; n <= shards; n++)); do
        shard_simulator "$sim" "$n"
        sims[n]="$SIM"
        xcrun simctl boot "$SIM" 2>/dev/null || true
    done
    local photo_dir=""
    if [ "$photos" = 1 ]; then
        # An old screenshot and two photos from today, all invented (AGENTS.md rule 7).
        photo_dir="$(mktemp -d)"
        swift scripts/make-test-photos.swift "$photo_dir"
    fi
    for ((n = 1; n <= shards; n++)); do
        xcrun simctl bootstatus "${sims[n]}" -b >/dev/null
        # British English and the 24 hour clock, as on CI. The simulator keeps the setting.
        bash scripts/british-simulator.sh "${sims[n]}"
        # As CI does, so the tests can turn Calendars and Reminders on without iOS asking.
        xcrun simctl privacy "${sims[n]}" grant calendar com.thisnamespace.inglenook
        xcrun simctl privacy "${sims[n]}" grant reminders com.thisnamespace.inglenook
        if [ "$photos" = 1 ]; then
            xcrun simctl privacy "${sims[n]}" grant photos com.thisnamespace.inglenook
            xcrun simctl addmedia "${sims[n]}" "$photo_dir"/*
        fi
    done
    # A new simulator spends its first minutes setting itself up, and UI tests started then time out.
    [ "$MADE" = 0 ] || scripts/wait-for-quiet-simulator.sh 10

    local stamp
    stamp="$(date +%H%M%S)"
    if [ "$shards" -eq 1 ]; then
        echo "On $(simulator_name "${sims[1]}"):${only[1]}"
        # shellcheck disable=SC2086 # the test list is several arguments
        local status=0
        TEST_RUNNER_INGLENOOK_SEEDED_PHOTOS="$photos" xcodebuild test-without-building \
            -xctestrun "$xctestrun" -destination "platform=iOS Simulator,id=${sims[1]}" \
            -resultBundlePath "$OUT/$MODE-$stamp.xcresult" \
            ${only[1]} CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$OUT/$MODE-$stamp.log" || status=$?
        ran_all "$OUT/$MODE-$stamp.log" "$count" || status=1
        return "$status"
    fi

    for ((n = 1; n <= shards; n++)); do
        echo "Shard $n of $shards on $(simulator_name "${sims[n]}"), tests: ${counts[n]}. Log: $OUT/$MODE-$stamp-shard$n.log"
        # shellcheck disable=SC2086 # the test list is several arguments
        TEST_RUNNER_INGLENOOK_SEEDED_PHOTOS="$photos" xcodebuild test-without-building \
            -xctestrun "$xctestrun" -destination "platform=iOS Simulator,id=${sims[n]}" \
            -resultBundlePath "$OUT/$MODE-$stamp-shard$n.xcresult" \
            ${only[n]} CODE_SIGNING_ALLOWED=NO > "$OUT/$MODE-$stamp-shard$n.log" 2>&1 &
        pids[n]=$!
    done
    local failed=0
    for ((n = 1; n <= shards; n++)); do
        if wait "${pids[n]}"; then
            echo "Shard $n passed."
        else
            echo "Shard $n FAILED."
            failed=1
        fi
        ran_all "$OUT/$MODE-$stamp-shard$n.log" "${counts[n]}" || failed=1
        grep -E "Test Case .* failed|Executed [0-9]+ tests|error:" "$OUT/$MODE-$stamp-shard$n.log" | cut -c1-300 | tail -20 || true
    done
    if [ "$failed" -ne 0 ]; then
        echo "$MODE: at least one shard failed. Each one's log and .xcresult are in $OUT." >&2
        exit 1
    fi
    echo "$MODE: all $count tests ran on $shards simulators and passed."
}

case "$MODE" in
    audit) run iPad "$IPAD" "-only-testing:InglenookUITests/AccessibilityAuditTests" ;;
    flows) run iPhone "$IPHONE" "-only-testing:InglenookUITests/FlowTests" ;;
    brain) run iPhone "$IPHONE" "-only-testing:InglenookUITests/BrainFlowTests" ;;
    privacy)
        [ -z "$ONLY" ] || { echo "privacy is two classes, so it takes no test name." >&2; exit 2; }
        run iPhone "$IPHONE" "-only-testing:InglenookUITests/PrivacyFlowTests -only-testing:InglenookUITests/AccessibilityAuditTests/testFreshInstallAllowsNoServers" ;;
    device) run iPhone "$IPHONE" "-only-testing:InglenookUITests/DeviceFlowTests" 1 ;;
    *) usage ;;
esac
