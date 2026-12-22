# Working on Inglenook

Read this before changing anything.

## The promise

**We never see your data.** There is no Inglenook server, and nothing goes to us.

**Inglenook may keep and learn what makes it better for your family**, on your devices and encrypted in the vault: profiles, preferences, facts it has learned, gift ideas, prices it has seen. You can see, correct and delete all of it.

**You control, in detail, what sees your data and what it can do.**
- What sees it: each source, each brain, at each level.
- What it can do: each kind of action, from Never to Allow and tell me.

Every rule below serves that promise. When a new feature doesn't obviously fit, the promise decides.

## Rules that do not bend

1. No Inglenook server, ever. Data leaves the device only through a channel the user switched on: Apple (iCloud, device to device, Apple Maps and Apple Weather when the user switches on a source that uses them, or Private Cloud Compute when the user chooses it as the brain), a provider's own API with the user's key, or the user's home network. Apple Maps and Apple Weather joined on 13 Dec 2026, Michael's decision 4 in `docs/plans/out-and-about.md`; MapKit and WeatherKit make their own requests, so each lookup is listed in the Sent log instead of passing `NetworkGuard`. Apple Health joined on 22 Dec 2026 (Michael's decisions 13 and 14 in `docs/plans/meals.md`): nutrition figures are read from and written to Health on the device, by HealthKit, with no request at all, and only for the adult whose device it is.
2. Every network request goes through `NetworkGuard` (`GuardedHTTP.send` in the app). Never call `URLSession` anywhere else.
3. A new source is a `ConnectorManifest` entry with its hosts declared. Its default is off.
4. The brain proposes; Inglenook decides. Every action passes `ActionValidator` against the user's grant. Never add a path where model output runs without that check. Some actions always wait for the user's tap, whatever the grant says: deletes, anything that leaves the house (a message, an email, an invite, running a Shortcut), anything that came from an email, and anything an AI app on the Mac proposes (rule 8). The user may let other actions run without asking, but only for Apple's on-device brain unless they choose otherwise for cloud brains, and Inglenook then tells them and offers undo.
5. Skills are data. No downloaded or generated code, no `JavaScriptCore`, no dynamic loading. App Store guideline 2.5.2 forbids it, and it would break rule 4.
6. The vault may hold what Inglenook has learned about the family: profiles, preferences, memory facts, gift ideas, prices seen. Each learned item is listed in Settings, What Inglenook knows, with where it came from, and can be edited or deleted there. Learning from each source has its own switch (Off, Ask me, or Learn and show me), and starts at Ask me. Calendar, reminder, email and photo contents, and Apple Health's figures, are still read live, never copied: learning keeps the fact ("Sam swims on Tuesdays"), not the event or the message. The vault also holds the family's own meal entries: recipes, the week's meals, the shopping list, the cupboard, shop rules and product labels looked up by barcode, listed in Settings, Meals. One exception to "never copied": an item added to a shopping list the user connected in Settings, Meals, Add by voice (a Reminders list they picked) is copied onto Inglenook's shopping list, since that is what connecting it is for (Michael's decision, 22 Dec 2026, section 7 of `docs/plans/meals.md`).
7. No real family data in the repository, tests or screenshots. Invent names and dates.
8. AI apps using the Mac connector are treated as cloud brains: they see each source at its cloud visibility, and every action they propose is queued for the user, never run directly. Only Claude, ChatGPT or Gemini on the user's own key may see a source up to its `ownKeyMaxCloudVisibility`; Mac apps, Private Cloud Compute, Ollama and the Claude app hand-over keep `maxCloudVisibility`. Ask `AccessPolicy.cloudVisibility(for:yourKey:)`, never a grant's raw value.
9. Code in `Shared/` builds for iOS and macOS. Wrap platform-only APIs in `#if os(iOS)` or `#if os(macOS)`.
10. Only `LockScreenSettings`, the check-in ledger, check-in voice clips and Capture's sealed inbox may be stored outside the vault. The inbox (`CaptureInbox`) holds a public key and at most 10 items sealed to it, each the text the share extension read on the device (never the image), deleted when Inglenook next unlocks or after 24 hours; only the private key in the vault opens them, and switching Capture off deletes the key and the inbox (Michael's decision, 13 Dec 2026). A clip (`CheckInClipStore`) is a short sound file iOS plays as a notification's sound; it says no more than the briefing level allows, and is deleted with its check-in (Michael's decision, 12 Dec 2026). `LockScreenSettings` holds only what the user's briefing level allows, and the widget, Siri intents and notifications show nothing beyond that level. The ledger (`CheckInLedger`) is the one thing written from the lock screen: Done on a check-in, from its notification, the widget or Siri, adds a line with the check-in's random id, the day and the time, and never a title, name or question. Unlocking moves the lines into the vault and empties the file (Michael's decision, 12 Dec 2026). Anything else that changes data opens the app and goes through Face ID and rule 4.
11. `Shared/Briefing/` is compiled into the widget. Keep it free of the vault, keys, the brain and the network.
12. Inglenook must stay useful with no brain. Reading, the Board, the briefing and adding events by hand are plain code. The iOS app needs iOS 27 or later (raised from iOS 18 on 12 Dec 2026), so wrap anything newer in `#available`.

## The name

The app is Inglenook, renamed from Homebase on 10 Dec 2026. Words people see or hear say Inglenook. Code names followed on 12 Dec 2026 (roadmap M5): the Xcode project and targets, `InglenookCore` and the other modules, bundle ids (`com.thisnamespace.inglenook`), the app group, the `inglenook-mcp` helper and its `inglenook_` tools, the widget's kind, and the `Inglenook` folders that hold the vault and lock-screen settings. The GitHub repository followed on 12 Dec 2026 (`thisnamespace/inglenook`; GitHub redirects the old address). The family encryption labels (`homebase-family-key-v1` and the others in `FamilyCrypto.swift`) keep the old name because they are protocol constants. Changing a bundle id, the app group, the widget's kind or the vault folder again would drop people's widgets or lose the vault, so don't.

The assistant answers to "Inglenook" and to "Ingle", the old word for a hearth fire, so that one name fits whichever voice is picked. Michael chose a spoken name on 12 Dec 2026: first "Nook", then "Ingle" later that day, because Nook is Barnes & Noble's e-reader brand. Write "Inglenook" on screen. "Ingle" is for speech: it is an app-name synonym for Siri (`INAlternativeAppNames` in `project.yml`), so every phrase works with either name, and people may say it in Ask. It has no other name, no face and no personality, and it never stands in for the brain's name: the boundary badge still says which model answered. "Ingle" is "good for now" and no trade mark register has been checked for it, so keep it out of the App Store listing and the public page until that check is done.

## Plans and the roadmap

The roadmap, the hand-off notes, the research plans and the draft public page are not in this repository. They live on the owner's Mac, outside the checkout, and `.gitignore` keeps them out if they are copied back. Never commit them. Code comments that cite `docs/plans/` or a roadmap number refer to those notes.

## Before you push

- `swift test` passes.
- Anything with UI keeps `performAccessibilityAudit()` passing in `UITests`. A pull request's CI runs only the privacy checks, so run `scripts/ui-tests.sh audit` and the flows your change touches on the Mac first. The flows run on main, and a failure there is fixed forward (Michael's decision, 14 Dec 2026). The accessibility audit is not run on a merge: CI runs it once a week, on Monday, and when someone asks for it with `gh workflow run ci.yml --ref <branch>` (Michael's decision, 22 Dec 2026). Text in section headers and footers uses `Color.primary`, not the hierarchical `.primary`, which resolves against the footer grey.
- A view you add or change is checked at the largest accessibility text size, in light and dark, before you push: in an Xcode preview with `.environment(\.dynamicTypeSize, .accessibility5)`, or with `scripts/ui-tests.sh audit`. Labels wrap, nothing is clipped, and controls keep one layout. If you can't run Xcode where you are, say so in the pull request.
- A new host or source updates the table in README.md.
- Prose follows the Humanise skill: British English, no em dashes, no filler.

## Commits

Conventional Commits with a capital subject, as in the other thisnamespace repositories. Agents work on branches and pull requests. Michael reviews and merges.

One piece of work, one branch from main. Finished branches go to main together through one landing pull request (`land/22-dec`), not one pull request each: GitHub gives this repository few macOS runners, and a job that queues for about 15 minutes is cancelled and shown as failed (Michael's decision, 22 Dec 2026). The steps are in `.claude/skills/land/SKILL.md`. Michael reviews the landing pull request. Once he has said to land it, turn on auto-merge and carry on with the next piece of work: don't wait for CI to merge it (12 Dec 2026; his yes first, 22 Dec 2026).

## Skills

Shared skills live in `.claude/skills/`, one folder each with a `SKILL.md`. Claude Code loads them in the terminal, in VS Code and in Xcode; GitHub Copilot and other agents that follow the Agent Skills standard can read the same folders. Shared agents go in `.claude/agents/`, one Markdown file each.

- `land`: send finished branches to main through one pull request.
- `hand-over`: write the note the next session starts from, and pick one up.
- `retro-ledger`: a retrospective that keeps score, copied from `thisnamespace/retro-ledger` at `c3233d1` (20 Dec 2026). It needs Node 18 or later. Its ledger is `.retro/ledger.json`, which is committed; your own choices about what to share stay on your machine. To update it, copy `skills/retro-ledger` from that repository again and change the commit here.

## Rules for one part of the code

`.claude/rules/` holds short rules that apply to some folders only, each naming its paths at the top. Claude Code loads one when it opens a matching file. Any other agent: read the ones for the folders you are changing. `CLAUDE.md` only imports this file, so that Claude Code loads it whatever sits in the folders above the checkout; put nothing else there.

- `core-on-linux.md`: `Sources/` and `Tests/` also build on Linux.
- `xcode-project.md`: the Xcode project is made from `project.yml`.
