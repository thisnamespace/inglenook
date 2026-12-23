#!/bin/bash
# Runs a branch's Mac checks on this Mac and records them in its pull request's description, so a
# reviewer sees what ran before it lands. GitHub's macOS runners are too few for this repository,
# so a pull request and a merge use none (Michael's decision, 23 Dec 2026): Xcode Cloud's "Pull
# request" workflow builds the iPhone app and runs the Privacy test plan on Apple's machines, and
# the full set runs in GitHub CI once a week. This is for the rest: both builds, and the UI test
# sets the change touches.
#
#   scripts/local-checks.sh                       swift test, both builds and the privacy checks
#   scripts/local-checks.sh audit flows           the same, then those UI test sets as well
#   scripts/local-checks.sh --pr 162 audit        the same, and writes the result into #162
#
# The sets after the options are those of scripts/ui-tests.sh: audit, flows, brain, device.
# Run it on the branch as pushed, with nothing uncommitted, so the record names the commit that
# was tested.
set -euo pipefail
cd "$(dirname "$0")/.."

START="<!-- local-checks:start -->"
END_PREFIX="<!-- local-checks:end"

usage() {
    sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
}

PR=""
SETS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --pr) PR="${2:?--pr needs a pull request number}"; shift 2 ;;
        audit|flows|brain|device) SETS+=("$1"); shift ;;
        -h|--help) usage ;;
        *) echo "Unknown: $1" >&2; usage ;;
    esac
done

if [ -n "$(git status --porcelain)" ]; then
    echo "Commit or stash your changes first, so the record names the commit that was tested." >&2
    exit 1
fi
SHA="$(git rev-parse HEAD)"
[ -d Inglenook.xcodeproj ] || scripts/setup-mac.sh --no-open
LOGS="build/local-checks"
mkdir -p "$LOGS"
ROWS=()
STATUS=pass

row() { ROWS+=("| $1 | $2 |"); }
failed() { STATUS=fail; row "$1" "**failed**: $2"; }

# How many tests passed, failed and were skipped in an xcodebuild log.
counts() {
    python3 - "$1" <<'EOF'
import re, sys
text = open(sys.argv[1], errors="replace").read()
n = {k: len(re.findall(rf"Test Case '.*' {k} \(", text)) for k in ("passed", "failed", "skipped")}
parts = [f"{n['passed']} passed"] + [f"{n[k]} {k}" for k in ("failed", "skipped") if n[k]]
print(", ".join(parts))
EOF
}

echo "Core tests"
if swift test > "$LOGS/swift-test.log" 2>&1; then
    row '`swift test`' "$(grep -oE 'Test run with [0-9]+ tests' "$LOGS/swift-test.log" | tail -1 | grep -oE '[0-9]+') passed"
else
    failed '`swift test`' "see $LOGS/swift-test.log"
fi

build() {
    local name="$1" scheme="$2" destination="$3" log="$LOGS/$4.log"
    echo "$name"
    if xcodebuild build-for-testing -project Inglenook.xcodeproj -scheme "$scheme" -destination "$destination" \
        -derivedDataPath "build/local-checks/$4" CODE_SIGNING_ALLOWED=NO > "$log" 2>&1; then
        local warnings
        warnings="$(grep -E ': warning: ' "$log" | grep -vc appintentsmetadataprocessor || true)"
        row "$name" "succeeded, $warnings compiler warnings"
    else
        failed "$name" "see $log"
    fi
}
build "iPhone build" Inglenook "generic/platform=iOS Simulator" ios
build "Mac build" InglenookMac "platform=macOS" mac

uitests() {
    local name="$1" set="$2" log="$LOGS/$2.log"
    echo "$name"
    if scripts/ui-tests.sh "$set" > "$log" 2>&1; then
        row "$name" "$(counts "$log")"
    else
        failed "$name" "$(counts "$log"), see $log"
    fi
}
uitests "Privacy checks" privacy
for set in "${SETS[@]+"${SETS[@]}"}"; do
    case "$set" in
        audit) uitests "Accessibility audit (iPad${IPAD:+, $IPAD})" audit ;;
        flows) uitests "Flows" flows ;;
        brain) uitests "Brain flows" brain ;;
        device) uitests "Device flows" device ;;
    esac
done

XCODE="$(xcodebuild -version | head -1)"
MACOS="macOS $(sw_vers -productVersion)"
RECORD="$LOGS/record.md"
{
    echo "$START"
    echo "## Run on the Mac"
    echo
    echo "Commit \`${SHA:0:7}\`, $(date '+%-d %b %Y %H:%M'), $XCODE, $MACOS, by \`scripts/local-checks.sh${SETS[*]+ ${SETS[*]}}\`."
    echo
    echo "| Check | Result |"
    echo "| --- | --- |"
    printf '%s\n' "${ROWS[@]}"
    echo
    echo "$END_PREFIX sha=$SHA status=$STATUS -->"
} > "$RECORD"
cat "$RECORD"

if [ -n "$PR" ]; then
    # Replaces the record already in the description, or adds it at the end.
    gh pr view "$PR" --json body --jq .body > "$LOGS/body.md"
    python3 - "$LOGS/body.md" "$RECORD" <<'EOF'
import re, sys
body, record = (open(p).read() for p in sys.argv[1:3])
pattern = re.compile(r"<!-- local-checks:start -->.*?<!-- local-checks:end[^>]*-->\n?", re.S)
body = pattern.sub(lambda _: record, body, count=1) if pattern.search(body) else body.rstrip() + "\n\n" + record
open(sys.argv[1], "w").write(body)
EOF
    gh pr edit "$PR" --body-file "$LOGS/body.md" > /dev/null
    echo "Written into #$PR."
fi

[ "$STATUS" = pass ]
