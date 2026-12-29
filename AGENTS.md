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

Each rule keeps its number: code comments and tests cite them. Rules 1, 6 and 10 each give a test that a new case must pass, and name where the cases are listed. A new kind of case needs Michael's yes before it is built.

1. No Inglenook server, ever. Data leaves the device only through a channel the user switched on. There are four kinds:
   - **Apple's own services**, reached by the system and not by Inglenook: iCloud, device to device, Apple Maps, Apple Weather, Private Cloud Compute, Apple Health.
   - **A provider's own API**, with the user's key.
   - **The user's home network**, at an address they typed, reached at home or over their own private network, such as Tailscale (Michael's decision, 26 Dec 2026).
   - **A public look-up**: a named public service that is sent only the thing looked up, such as a barcode, and nothing about the user or the family.

   A channel passes only if it is one of these, starts off, is named in its source's row of the README's table ("What it reads, writes and sends"), and every send Inglenook starts is listed in the Sent log. `ConnectorManifest` and that table are the list of channels. Three notes:
   - Apple's frameworks (MapKit, WeatherKit, Private Cloud Compute) make their own requests, so they pass no `NetworkGuard` host. List each lookup in the Sent log instead.
   - Apple Health makes no request at all. Its figures are read and written on the device, and only for the adult whose device it is. It reads nutrition, steps and stand hours, each a source of its own that starts off, and iOS is asked for each only when it is switched on. It writes nutrition only. (Steps and stand hours: agreed in principle by Michael, 28 Dec 2026.)
   - A link the user taps, which opens another app or its website (Directions, Find at a shop), is the user's own act and not a channel. The source's row says what the link carries, and nothing goes until the tap.
2. Every network request goes through `NetworkGuard` (`GuardedHTTP.send`, or `GuardedHTTP.stream` for an answer shown as it is written). Never call `URLSession` anywhere else.
3. A new source is a `ConnectorManifest` entry with its hosts declared. Its default is off.
4. The brain proposes; Inglenook decides. Every action passes `ActionValidator` against the user's grant. Never add a path where model output runs without that check. Four kinds of action always wait for the user's tap, whatever the grant says:
   - **Anything destructive**: a delete, or moving photos to Recently Deleted.
   - **Anything that leaves the device**: a message, an email, an invite, running a Shortcut.
   - **Anything built from words someone else wrote**: an email, a capture, a pasted answer, a phrase handed over by Siri or a Shortcut, a title from a shared list, and anything an AI app on the Mac proposes (rule 8).
   - **Anything that changes what Inglenook does later by itself**: a new skill, or a change to when a check-in asks.

   The user may let other actions run without asking, but only for Apple's on-device brain unless they choose otherwise for cloud brains, and Inglenook then tells them and offers undo.
5. Skills are data. No downloaded or generated code, no `JavaScriptCore`, no dynamic loading. App Store guideline 2.5.2 forbids it, and it would break rule 4.
6. The vault may hold what the family entered into Inglenook and what Inglenook learned about them. Something may be kept only if it passes all three:
   - **It is listed in Settings**, where the user can see it, change it and delete it. A learned item also says where it came from.
   - **If it was learned, its source has a learning switch**: Off, Ask me, or Learn and show me. It starts at Ask me.
   - **It is not a copy of a source's contents.** Calendar, reminder, email and photo contents, and Apple Health's figures, are read live, never copied: learning keeps the fact ("Sam swims on Tuesdays"), not the event or the message. The goal a person sets for steps, and when its nudges come, are theirs and are kept, on that device only; the steps are not (agreed in principle by Michael, 28 Dec 2026).

   Collection pictures are kept (Michael's decision, 27 Dec 2026): a photo you take or choose for something in a collection, and no other photo. A smaller copy, without where or when it was taken, is sealed in a file of its own beside the vault, with its key in the vault. It is seen, changed and deleted on the item's page, and its file is deleted when its item is. No AI is sent one, and none is shared with the family. See `ItemPicture` and `CollectionPictureStore`.

   One exception to "never copied": an item added to a shopping list the user connected in Settings, Meals, Add by voice (a Reminders list they picked) is copied onto Inglenook's shopping list, since that is what connecting it is for. The Writes column of the README's table is the list of what is kept.

   What AI added is marked and listed in Settings, Made by AI, to keep, put right or remove (Michael's decision, 27 Dec 2026). The list holds each thing's identifier, which brain and when, never its title or words, which are read live. What is decided teaches the next draft, under its own learning switch: a count for each kind of thing, turned into a sentence of ours that the user sees before or as it is used. See `MadeByAIBook`.

   Where you were is kept across a lock (Michael's decision, 23 Dec 2026). As Inglenook locks, a screen part-way through some work writes its place into the vault: Clean up's photo ids and ticks, never a picture; a question typed in Ask and not yet sent (the conversation itself is kept as the next paragraph says); the first run's set-up question, with a name typed and not yet added; the event, reminder and recipe forms as typed, a change to an event or reminder only once it differs from the calendar's; Capture's drafts not yet added or skipped, each with its own line, never the picture or the rest of the text (Michael's decision, 26 Dec 2026); and the meal week on screen, with the slot, dish and swap open. What was typed is the family's own words, so it is only ever in the vault (rule 10). Each screen joins with `keepsPlaceOnLock`. After Face ID it is put back, its screen or form opened again, and deleted from the vault, and one over a day old is deleted unread. One that can't be put back yet is listed in Settings, What Inglenook knows, under Where you were, with Clear. Clean up's look scan may carry on while locked, as an iOS continued processing task with its progress on the Lock Screen; when it finishes, its result is sealed in memory to a key whose private half is in the kept place, so nothing readable stays in memory while locked. See `KeptPlace`.

   Food photos keep no photo (agreed in principle by Michael, 28 Dec 2026): the picture is held in memory and every copy goes on finish, cancel, lock or restart. For 35 days, on that device only, the vault keeps that a meal was logged, its name, its day and whether it was marked takeaway or snack, never an amount or a figure. See `FoodPhotoBook`.

   The conversation in Ask is kept across a lock for as long as the user chose (Michael's decision, 24 Dec 2026). Settings, Keep conversations for offers Until Inglenook locks, 1 hour, 1 day, 1 week, 30 days and For ever. As Inglenook locks, the answered turns and the changes waiting for a tap go into the vault, and nowhere else (rule 10). A reply can quote a calendar or a reminder, so this is the one place the vault may hold words that came from a source, and only for that time: the fuller facts shown under an answer are not kept. After Face ID the thread is put back as it was, with the brain and the access it belongs to, so nothing reaches another brain. A change whose source is now off is dropped, and the rest are checked again on Confirm (rule 4). It is deleted when its time is up, or with Clear in Settings, What Inglenook knows. When a new conversation starts it goes on the list of past conversations. Sit with me's conversation is still dropped. See `KeptThread`.

   Past conversations are kept in the vault for that same time, which may be for ever (Michael's decision, 26 Dec 2026): the answered turns only, with labels in place of names, never a change waiting for a tap. They are listed in Ask, Past conversations, to open, search, pin and delete; a pinned one outlasts its time, but not Until Inglenook locks. A deleted one waits 30 days in Recently deleted. Tidying suggests stale ones by their age and length, never by what was said, and asks no brain. It starts at Ask me. At Learn, then do it, plain code moves a kind to Recently deleted by itself once the user has agreed to that kind often enough, says so, and offers to put them back. Nothing is destroyed that way: only the 30 days, the time chosen or a tap does that, so rule 4 holds. What it learned is counts, listed in What Inglenook knows. See `ConversationShelf`. A question about something talked about before carries on from that conversation, matched by plain code on the device, and only where the brain answering is the one it was said to; otherwise it is offered (`PickUp`).

   A conversation you share with the family: its answered turns, after Inglenook has shown you which turns name something the other adult can't see, on each adult's phone until either deletes it (Michael's decision, 27 Dec 2026). Never the label map, a change waiting for a tap, or the brain it was had with. See `FamilyConversationCheck`.

   Two more things are kept for a time, in the vault only (Michael's decision, 26 Dec 2026). The words of each web search a brain ran for a price check are kept on that check's line in the Sent log, word for word as the provider ran them, so the user can see what was searched for. They are dropped at the first unlock once 30 days have passed, leaving the line, or go with the whole log on Clear. A send that ends while Inglenook is locked is logged without them. And a conversation kept in Ask is kept with labels such as "Child B" in place of the family's names, in the turns, the answers and the changes waiting, with the label map beside it: which label stands for which name. After Face ID the names are put back from it. The map goes with the thread. See `SendLog.searchTextDays` and `KeptThread.names`.

   The Sent log keeps a web search's text (Michael's decision, 25 Dec 2026). Every other send is listed without its contents. A web search keeps the exact text it sent, after the shield cleaned it, and the kinds of detail taken out, so "What did you send?" can read it back. It is only in the vault (rule 10). Clear in Settings, Sent log deletes it, and it goes by itself after 30 days, leaving the line. See `EgressRecord.sentText`.
7. No real family data in the repository, tests or screenshots. Invent names and dates.
8. AI apps using the Mac connector are treated as cloud brains: they see each source at its cloud visibility, and every action they propose is queued for the user, never run directly. Only Claude, ChatGPT or Gemini on the user's own key may see a source up to its `ownKeyMaxCloudVisibility`; Mac apps, Private Cloud Compute, Ollama and the Claude app hand-over keep `maxCloudVisibility`. Ask `AccessPolicy.cloudVisibility(for:yourKey:)`, never a grant's raw value. Under those levels, every request to a brain off the device, every hand-over to the Claude app and everything the Mac connector tells an app goes through `CloudShield`, which swaps contact details, names and the like for labels and puts them back on the device. If it can't finish, nothing goes, and there is no "send anyway" (Michael's decision, 26 Dec 2026).

   A food photo is the one picture any brain off the device is sent (agreed in principle by Michael, 28 Dec 2026). It goes only to Claude on the user's own key, for an adult's own meal, with Food photos on. It holds only pixels, it has passed the checks on the device, and the user has seen that exact picture and tapped Send. A check that finds a face, a person, a document, a screen or a code, that finds no food, or that can't run, stops it, and there is no "send anyway". The question with it is always the same and holds no words of the family's, so there is nothing for `CloudShield` to swap. What comes back is a food's name and two numbers inside set limits, never an instruction or a change. See `CheckedPicture` and `FoodPhotoAsk`.

   Apple Health's steps and stand hours may be shown to Apple's on-device brain, and only for a question in Ask about them (agreed in principle by Michael, 28 Dec 2026). Every cloud brain stays at Nothing, Private Cloud Compute and a brain on the user's own key included, and nutrition is still shown to no brain. An answer that holds a Health figure goes to no other brain, can propose no change, and is never kept: not across a lock, nor among past conversations. See `MovementBrief` and `Conversation.withoutHealth`.
9. Code in `Shared/` builds for iOS and macOS. Wrap platform-only APIs in `#if os(iOS)` or `#if os(macOS)`.
10. Everything Inglenook keeps is in the vault, unless iOS, the widget or Siri has to read or write it while Inglenook is locked. Something may be kept outside the vault only if it passes all three:
    - **It is needed while Inglenook is locked**, and nothing in the vault would do.
    - **It holds no title, name or words of the family's beyond what the briefing level allows**, or it is sealed so that only a key in the vault opens it.
    - **It goes when what it belongs to goes**: deleted with its check-in, or when its source is switched off.

    One store is kept apart from the vault for the opposite reason, to be harder to open (Michael's decision, 27 Dec 2026). With the money lock on, in Settings, what bills and subscriptions cost is in a sealed file of its own beside the vault, which unlocking Inglenook doesn't open: only its own PIN or password, Face ID where the user allows it, or its recovery code does. It closes when Inglenook is left. While it is closed no screen, brain, widget or notification has an amount, and a price added meanwhile waits in the vault, out of sight, until it next opens. Only `AppModel+Money.swift` reads or writes it. Read bill notes with `billNotes` and write them with `keepBillNote`, never `vault.due`. See `MoneyLock` and `LockedStore`.

    Five things pass today. The README's table "What shows outside the lock" lists them at each briefing level.
    - **`LockScreenSettings`** holds only what the user's briefing level allows, and the widget, Siri intents and notifications show nothing beyond that level. At the fullest level that is titles and names: the week names, meals, check-in questions, bill titles (never an amount), each calendar's person, and the person chosen under "Who is it for?" for an event, by the event's identifier (Michael's decision, 26 Dec 2026). Below it, people are opaque numbers.

    Outside the lock follows iOS where iOS lets people choose (Michael's decision, 26 Dec 2026). Notifications carry the words the level allows, and iOS's Show Previews decides whether they show before Face ID: when it hides them, iOS shows the category's placeholder, which says only what kind of thing it is (`NotificationPreview`). The widget's private parts are marked `privacySensitive()`, so iOS hides them on a locked Lock Screen and in StandBy when Lock Screen Widgets is off under Allow Access When Locked, and Siri reads the briefing only once the phone is unlocked. A fresh install still starts with nothing outside, and below the fullest level the first notification says, in one line, how to show more (`OutsideHint`). Some things never go outside Inglenook, whatever either setting says: anything marked Only me, gift ideas, money beyond which bills are due, health figures and security codes (`NeverOutside`). It also holds the identifiers of calendars hidden in Inglenook, never their names or events, so the widget, Siri and nudges leave them out as Today does (Michael's decision, 26 Dec 2026). It holds the identifiers of calendars and lists marked Only me too, never a name, so nothing outside the lock reads them (Michael's decision, 26 Dec 2026). For the bills widget it holds what is due next: the days, the titles only at Titles, times and names, and never an amount (Michael's decision, 26 Dec 2026).
    - **The check-in ledger** (`CheckInLedger`) is the one thing written from the lock screen. Done on a check-in, from its notification, the widget or Siri, adds a line with the check-in's random id, the day and the time, and never a title, name or question. Unlocking moves the lines into the vault and empties the file.
    - **A check-in's voice clip** (`CheckInClipStore`) is a short sound file iOS plays as a notification's sound. It says no more than the briefing level allows, and is deleted with its check-in.
    - **Capture's sealed inbox** (`CaptureInbox`) holds a public key and at most 10 items sealed to it, each the text the share extension read on the device, never the image. With a picture whose text was read, the item also holds a fingerprint of its bytes (a SHA-256 and its size), so Capture can offer to delete the same picture from Photos (Michael's decision, 26 Dec 2026). An item is deleted when Inglenook next unlocks or after 24 hours. Only the private key in the vault opens them, and switching Capture off deletes the key and the inbox.
    - **The quiet inbox** (`QuietInbox`), for the "Save for Inglenook" Shortcuts action, which never opens the app (Michael's decision, 26 Dec 2026). It holds at most 50 items sealed to Capture's public key, each the text or link a Shortcut handed over, with security codes refused. An item is deleted once Inglenook reads it, or unread after 3 days; a setting can make it fewer items or fewer days, never more. When it is full nothing is kept and a count of missed items goes up, which Inglenook reports and resets: the count is a number and nothing else. At most one notification a day says only how many are waiting, and remembers only the day it went. Switching Capture off deletes it with the key.

    Anything else that changes data opens the app and goes through Face ID and rule 4.
11. `Shared/Briefing/` is compiled into the widget. Keep it free of the vault, keys, the brain and the network.
12. Inglenook must stay useful with no brain. Reading, the Board, the briefing and adding events by hand are plain code. The iOS app needs iOS 27 or later, so wrap anything newer in `#available`.

## The name

- The app is Inglenook. Words people see or hear say Inglenook, and so do the code names: the Xcode project and targets, `InglenookCore` and the other modules, bundle ids (`com.thisnamespace.inglenook`), the app group, the `inglenook-mcp` helper and its `inglenook_` tools, the widget's kind, the `Inglenook` folders that hold the vault and lock-screen settings, and the GitHub repository (`thisnamespace/inglenook`).
- Don't change a bundle id, the app group, the widget's kind or the vault folder again: it would drop people's widgets or lose the vault.
- The family encryption labels (`homebase-family-key-v1` and the others in `FamilyCrypto.swift`) keep the old name, Homebase, because they are protocol constants. Don't rename them.
- The assistant answers to "Inglenook" and to "Ingle". Write "Inglenook" on screen. "Ingle" is for speech: it is an app-name synonym for Siri (`INAlternativeAppNames` in `project.yml`), so every phrase works with either name, and people may say it in Ask.
- The user may give the assistant a name of its own, such as Mary (Michael's decision, 27 Dec 2026): the app is still Inglenook, and so are its screens, Siri and the docs. It can't be another company's assistant or someone in the family. See `AssistantName`. It has no face and no personality, and its name never stands in for the brain's name: the boundary badge still says which model answered. A voice may have its own way of speaking (Michael's decision, 26 Dec 2026): a short set phrase before or after some answers, only in what is said aloud. The screen always keeps the plain words, the answer is said word for word, and nothing is added to words about health, harm, a refusal or a failure. The phrases are plain code, and never a film's, a book's or a real person's. See `VoiceManner`.
- Keep "Ingle" out of the App Store listing and the public page until a trade mark register has been checked for it.

## Plans and the roadmap

The roadmap, the hand-off notes, the research plans, the draft public page and the decisions log (when each rule changed, and why) are not in this repository. They live on the owner's Mac, outside the checkout, and `.gitignore` keeps them out if they are copied back. Never commit them. Code comments that cite `docs/plans/` or a roadmap number refer to those notes.

## Before you push

- `swift test` passes.
- Anything with UI keeps `performAccessibilityAudit()` passing in `UITests`. A pull request's CI runs only the privacy checks, so run `scripts/ui-tests.sh audit` and the flows your change touches on the Mac first. A merge to main runs the same privacy checks. The accessibility audit and the flows are not run on a merge: CI runs them once a week, on Monday, if main has changed, and when someone asks for them with `gh workflow run ci.yml --ref <branch>`. A failure there is fixed forward (Michael's decisions, 22 and 23 Dec 2026). Text in section headers and footers uses `Color.primary`, not the hierarchical `.primary`, which resolves against the footer grey.
- A view you add or change is checked at the largest accessibility text size, in light and dark, before you push: in an Xcode preview with `.environment(\.dynamicTypeSize, .accessibility5)`, or with `scripts/ui-tests.sh audit`. Labels wrap, nothing is clipped, and controls keep one layout. If you can't run Xcode where you are, say so in the pull request.
- Before a build goes on anyone's phone but Michael's own, the `design-review` and `product-review` agents look at pictures of every screen it changes, in light, dark and the largest text, on a full day and a quiet one, at rest and scrolled to the end. A "not ready" from either is fixed first. He takes early test builds on his own devices without waiting for them. What they find is kept with the private notes, never in this repository (Michael's decision, 29 Dec 2026).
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

Two agents are in `.claude/agents/`, both read only: `design-review` looks at a build's pictures as an iOS designer would, and `product-review` checks it against what was asked for, as a busy parent would.

## Rules for one part of the code

`.claude/rules/` holds short rules that apply to some folders only, each naming its paths at the top. Claude Code loads one when it opens a matching file. Any other agent: read the ones for the folders you are changing. `CLAUDE.md` only imports this file, so that Claude Code loads it whatever sits in the folders above the checkout; put nothing else there.

- `core-on-linux.md`: `Sources/` and `Tests/` also build on Linux.
- `xcode-project.md`: the Xcode project is made from `project.yml`.
