#!/bin/sh
# Company logos for a build live in CompanyLogos/, which git ignores: scripts/fetch-company-logos.py puts them
# there. They belong to their companies, so they are never in the repository, and never in a TestFlight or
# App Store build unless scripts/testflight.sh is told so on purpose.
#
#   scripts/company-logos.sh check [PLACE...]  fails if any file sits in a CompanyLogos/ folder in these
#                                              places (by default this checkout's own)
#   scripts/company-logos.sh remove            deletes this checkout's logos, and the copies Xcode put
#                                              inside apps it built on this Mac
#
# scripts/testflight.sh runs the check before it archives, and again on the archive it made.
set -eu

repo="$(cd "$(dirname "$0")/.." && pwd)"
command="${1:-check}"
[ $# -gt 0 ] && shift

case "$command" in
  check)
    [ $# -gt 0 ] || set -- "$repo/CompanyLogos"
    for place in "$@"; do
      [ -e "$place" ] || continue
      # The slash follows a folder that is a link. A place that can't be read all through fails, never passes.
      if ! found="$(find "$place/" -path "*CompanyLogos/*" ! -type d ! -name .keep ! -name .DS_Store -print)"; then
        echo "Couldn't look all through $place, so it may hold company logos." >&2
        exit 1
      fi
      if [ -n "$found" ]; then
        echo "Company logos are in $place. They belong to their companies, so a TestFlight or App Store build leaves them out. Run scripts/company-logos.sh remove, then try again, or pass --with-company-logos to scripts/testflight.sh to include them on purpose." >&2
        exit 1
      fi
    done
    ;;
  remove)
    if [ -d "$repo/CompanyLogos" ]; then
      find "$repo/CompanyLogos/" ! -type d ! -name .keep -exec rm -f {} +
    fi
    # Xcode copies CompanyLogos/ into each app it builds, and may leave an old file there on the next build.
    derived="${COMPANY_LOGOS_BUILDS:-$HOME/Library/Developer/Xcode/DerivedData}"
    if [ -d "$derived" ]; then
      find "$derived" -type d \( -path "*.app/CompanyLogos" -o -path "*.app/*/CompanyLogos" \) -prune -exec rm -rf {} + 2>/dev/null || true
    fi
    echo "Company logos removed. Build again, and each place has its symbol or first letters."
    ;;
  *)
    echo "Unknown command: $command. Use check or remove." >&2
    exit 2
    ;;
esac
