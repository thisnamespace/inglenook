#!/bin/bash
# Xcode Cloud runs this straight after cloning. Inglenook.xcodeproj isn't committed
# (XcodeGen makes it from project.yml), so make it here, as GitHub CI does.
# Xcode Cloud gives the team in CI_TEAM_ID; the setup script saves it to the
# ignored Config/Local.xcconfig.
set -eu

cd "$(dirname "$0")/.."

if [ -n "${CI_TEAM_ID:-}" ]; then
  scripts/setup-mac.sh --no-open --team "$CI_TEAM_ID"
else
  scripts/setup-mac.sh --no-open
fi
