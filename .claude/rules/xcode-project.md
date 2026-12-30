---
paths:
  - "project.yml"
  - "Shared/**"
  - "Widget/**"
  - "ShareExtension/**"
  - "Watch/**"
  - "WatchWidget/**"
  - "UITests/**"
  - "MacUITests/**"
---

# The Xcode project is made, not kept

`Inglenook.xcodeproj` is not in the repository: XcodeGen makes it from `project.yml`.

- After adding, moving or deleting a file in these folders, or changing `project.yml`, run
  `scripts/setup-mac.sh --no-open` before building. Until then Xcode builds the old list of files.
- Run UI tests with `scripts/ui-tests.sh`, never with `xcodebuild` directly: it lets one run go at
  a time on this Mac, and deals that run's tests out to several simulators. `SHARDS=1` keeps a
  run to one simulator.
