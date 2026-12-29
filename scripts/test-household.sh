#!/bin/bash
# Keeps an invented family on a simulator, so each new build is tried on what an older one wrote.
#
#   scripts/test-household.sh fill <simulator> [Inglenook.app]   installs the app if given, and adds the family once
#   scripts/test-household.sh update <simulator> <Inglenook.app> installs over it and opens it, adding nothing
#   scripts/test-household.sh save <simulator> <name>            writes Tests/Household/Vaults/<name>.json
#
# <simulator> is a name or an identifier. Unlock Inglenook yourself when it asks: a simulator needs Face ID
# enrolled (Features, Face ID, Enrolled). It never erases or uninstalls, and it won't fill the simulators that are
# signed in to an Apple Account for syncing.
set -euo pipefail
cd "$(dirname "$0")/.."
APP_ID=com.thisnamespace.inglenook

usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
[ $# -ge 2 ] || usage
MODE="$1" WHICH="$2"

line="$(xcrun simctl list devices available | grep -F "$WHICH (" || xcrun simctl list devices available | grep -F "($WHICH)" || true)"
[ "$(printf '%s\n' "$line" | grep -c .)" = 1 ] || { echo "Name one simulator: \"$WHICH\" matches none or several." >&2; exit 1; }
ID="$(printf '%s' "$line" | grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}')"
case "$line" in
    *"Sync iPhone"*|*"Sync iPad"*|*"Family iPhone"*) echo "That simulator is kept for syncing. Use another." >&2; exit 1 ;;
esac

xcrun simctl bootstatus "$ID" -b >/dev/null
install() { xcrun simctl install "$ID" "$1"; }
open_with() { xcrun simctl launch --terminate-running-process --console-pty "$ID" "$APP_ID" "$@"; }

case "$MODE" in
    fill)
        [ $# -lt 3 ] || install "$3"
        xcrun simctl privacy "$ID" grant calendar "$APP_ID"
        xcrun simctl privacy "$ID" grant reminders "$APP_ID"
        echo "Unlock Inglenook. Wait for \"test household: added\", then press Control-C."
        open_with -InglenookTestHousehold "$PWD/Tests/Household/Statements"
        ;;
    update)
        [ $# -eq 3 ] || usage
        install "$3"
        xcrun simctl launch --terminate-running-process "$ID" "$APP_ID"
        ;;
    save)
        [ $# -eq 3 ] || usage
        echo "Unlock Inglenook. Wait for \"test household: saved\", then press Control-C."
        open_with -InglenookSaveHousehold "$PWD/Tests/Household/Vaults/$3.json"
        ;;
    *) usage ;;
esac
