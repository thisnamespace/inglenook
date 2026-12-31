#!/bin/bash
# Sets a booted simulator to British English with the 24 hour clock, which the app is written in and the UI tests
# expect. Every app started afterwards reads it, the tests' own runner too, and it stays through a restart.
#
#   bash scripts/british-simulator.sh <simulator udid>
set -euo pipefail

xcrun simctl spawn "$1" defaults write -g AppleLocale en_GB
xcrun simctl spawn "$1" defaults write -g AppleLanguages -array en-GB
xcrun simctl spawn "$1" defaults write -g AppleICUForce24HourTime -bool true
