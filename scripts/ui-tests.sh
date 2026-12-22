#!/bin/bash
# Runs the iPhone and iPad UI tests on this Mac. A pull request's CI runs only the privacy checks;
# the rest run on pushes to main, and here before you push a change to what people see.
#
#   scripts/ui-tests.sh audit                 the accessibility audit, on an iPad
#   scripts/ui-tests.sh flows                 FlowTests, on an iPhone
#   scripts/ui-tests.sh brain                 BrainFlowTests, on an iPhone
#   scripts/ui-tests.sh privacy               what a pull request runs
#   scripts/ui-tests.sh device                DeviceFlowTests, with invented photos added
#   scripts/ui-tests.sh all                   all of the above but device, one after another
#   scripts/ui-tests.sh audit testTravelPassesTheAudit
#                                             one test of that set
#
# The iPhone is an iPhone 17 Pro named "Inglenook iPhone 17 Pro", as on CI, made if it's missing.
# IPHONE and IPAD pick other simulators by name, for example IPAD="iPad Air 13-inch (M4)".
set -euo pipefail
cd "$(dirname "$0")/.."

IPHONE="${IPHONE:-Inglenook iPhone 17 Pro}"
IPAD="${IPAD:-}"

usage() {
    sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
}

[ $# -ge 1 ] || usage
MODE="$1"
shift
ONLY="${1:-}"

[ -d Inglenook.xcodeproj ] || scripts/setup-mac.sh --no-open

# One run at a time on this Mac, across sessions and worktrees. Two runs at once stop each
# other's app, and a test then fails with "application is not running" (22 Dec 2026). A second
# run waits here for the first. A lock whose process has gone is taken over.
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
trap 'rm -rf "$LOCK"' EXIT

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

run() {
    local kind="$1" name="$2" tests="$3" photos="${4:-0}"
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
    if [ -n "$ONLY" ]; then
        # One test of the set: the class from the set, the test given.
        local class="${tests%% *}"
        class="${class#-only-testing:InglenookUITests/}"
        class="${class%%/*}"
        tests="-only-testing:InglenookUITests/$class/$ONLY"
    fi
    echo "On $(xcrun simctl list devices | grep "$sim" | sed -E 's/ \(.*//;s/^ *//'): $tests"
    xcrun simctl boot "$sim" 2>/dev/null || true
    xcrun simctl bootstatus "$sim" -b >/dev/null
    # As CI does, so the tests can turn Calendars and Reminders on without iOS asking.
    xcrun simctl privacy "$sim" grant calendar com.thisnamespace.inglenook
    xcrun simctl privacy "$sim" grant reminders com.thisnamespace.inglenook
    if [ "$photos" = 1 ]; then
        # An old screenshot and two photos from today, all invented (AGENTS.md rule 7).
        local dir
        dir="$(mktemp -d)"
        xcrun simctl privacy "$sim" grant photos com.thisnamespace.inglenook
        swift scripts/make-test-photos.swift "$dir"
        xcrun simctl addmedia "$sim" "$dir"/*
    fi
    # shellcheck disable=SC2086 # the test list is several arguments
    TEST_RUNNER_INGLENOOK_SEEDED_PHOTOS="$photos" xcodebuild test \
        -project Inglenook.xcodeproj -scheme Inglenook \
        -destination "platform=iOS Simulator,id=$sim" \
        -resultBundlePath "build/ui-tests/$MODE-$(date +%H%M%S).xcresult" \
        $tests CODE_SIGNING_ALLOWED=NO
}

case "$MODE" in
    audit) run iPad "$IPAD" "-only-testing:InglenookUITests/AccessibilityAuditTests" ;;
    flows) run iPhone "$IPHONE" "-only-testing:InglenookUITests/FlowTests" ;;
    brain) run iPhone "$IPHONE" "-only-testing:InglenookUITests/BrainFlowTests" ;;
    privacy)
        [ -z "$ONLY" ] || { echo "privacy is two classes, so it takes no test name." >&2; exit 2; }
        run iPhone "$IPHONE" "-only-testing:InglenookUITests/PrivacyFlowTests -only-testing:InglenookUITests/AccessibilityAuditTests/testFreshInstallAllowsNoServers" ;;
    device) run iPhone "$IPHONE" "-only-testing:InglenookUITests/DeviceFlowTests" 1 ;;
    all)
        [ -z "$ONLY" ] || usage
        "$0" privacy && "$0" flows && "$0" brain && "$0" audit ;;
    *) usage ;;
esac
