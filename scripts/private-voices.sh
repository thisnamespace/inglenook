#!/bin/sh
# Private voices live in VoiceModel/private/, which git ignores (see the top of
# Sources/InglenookCore/Voice/MadeVoice.swift). Each is for one family's devices only: never in the
# repository, a TestFlight build or the App Store. Today there are two, family.json ("Family voice 1")
# and family-male.json ("Family voice 2"); the check refuses any file at all, so a new one is covered.
#
#   scripts/private-voices.sh check [PLACE...]  fails if any file sits in a VoiceModel/private/ folder
#                                               in these places (by default this checkout's own)
#   scripts/private-voices.sh remove            deletes this checkout's private voices, and the copies
#                                               Xcode put inside apps it built on this Mac
#
# scripts/testflight.sh runs the check before it archives, and again on the archive it made.
set -eu

repo="$(cd "$(dirname "$0")/.." && pwd)"
command="${1:-check}"
[ $# -gt 0 ] && shift

case "$command" in
  check)
    [ $# -gt 0 ] || set -- "$repo/VoiceModel/private"
    for place in "$@"; do
      [ -e "$place" ] || continue
      found="$(find "$place" -type f -path "*VoiceModel/private/*" -print 2>/dev/null | head -1)"
      if [ -n "$found" ]; then
        echo "A private voice is in $place. It is for one family's devices only, and never goes in a TestFlight or App Store build. Run scripts/private-voices.sh remove, then try again." >&2
        exit 1
      fi
    done
    ;;
  remove)
    rm -rf "$repo/VoiceModel/private"
    # Xcode copies VoiceModel/ into each app it builds, and may leave an old file there on the next build.
    derived="${PRIVATE_VOICES_BUILDS:-$HOME/Library/Developer/Xcode/DerivedData}"
    if [ -d "$derived" ]; then
      find "$derived" -type d -path "*VoiceModel/private" -prune -exec rm -rf {} + 2>/dev/null || true
    fi
    echo "Private voices removed. Build again, and a voice that used one speaks as Crisp and cheerful."
    ;;
  *)
    echo "Unknown command: $command. Use check or remove." >&2
    exit 2
    ;;
esac
