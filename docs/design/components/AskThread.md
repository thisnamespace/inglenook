# AskThread

The conversation: your questions, the brain's answers, and a field to type or speak into.

The thread is bubbles, as in Messages. Your question sits on the trailing side on `tile-wash` with `radius-lg`, in the words you typed: an instruction Inglenook wrote around them for the brain never shows. The answer sits on the leading side on `plaster-raised`, the card colour, with the same radius. Both fills are opaque and the words are `ink`. Under every answer one `footnote` line names the brain that gave it ("Answered by Claude (Anthropic)"), with a boundary badge saying whether the question left the device. The badge is a button: it opens What was sent, with what went, what was swapped for labels first, the words of a web search, what the company keeps and the Sent log. None of that is small print under the answer. VoiceOver reads a turn as "You asked: …" and "Inglenook answered, by Claude (Anthropic): …". The box you ask in is the system's glass, pinned over the thread: your words on top, and under them a row of solid round buttons.

There are two ways in and one thread. The conversation on Home is the main one: it holds the thread at full size, it is where Siri, a Shortcut, the Go menu and a question handed over from another screen go, and with no brain it is Quick add. The conversation button at the foot of To do and the Board, beside Talk, opens the same screen in a sheet, with the same toolbar and Done.

You provide the turns and the name of the brain. The thread lives in memory while unlocked, and a lock keeps it in the vault for as long as Settings, Keep conversations for says. There is no history list. "New conversation" in the toolbar clears it sooner.

- When the brain or what it may read changes, the next question starts a new conversation. Mark the break with a `hairline` and say why in `footnote`. Nothing one brain saw reaches another.
- A proposal inside an answer is a ProposalCard in the thread, not a sentence with a link. It sits under the answer that proposed it, as a row of its own and never inside the bubble: nothing the brain wrote is styled like something to tap.
- The events, reminders and facts an answer is about sit under it as EventRow (with the day, since an answer can span the week) and ToDoRow, with a clash said in words. The brain names them by id only: the rows come from what Inglenook read, so the brain can't make one up or change how it reads.
- The answer is a few plain sentences that read well aloud. Raw JSON never shows: an answer that can't be read says so.
- The row is Add, who answers, Dictate, Talk and Send, in that order. Add offers an event, a reminder or Capture, only for what is switched on, and opens the same forms as elsewhere. Who answers is a word or two ("On device", "Claude Opus 5.5") with a symbol for where it runs. At the accessibility text sizes it moves to the toolbar.
- Dictate types what you say, after what is already there, and sends nothing. Talk starts a hands-free conversation, where a pause sends. There is one microphone, so starting either ends the other.
- While listening, the button in use fills with `tile` and the box shows the words as they are heard. It never listens while locked, and typing over dictated words ends the dictation.
- No typing dots that pretend to be a person, and no human avatar or human name for the assistant. It answers to "Inglenook" and to "Ingle", so "Ingle, what's left today?" is a question like any other. It is a tool the family uses, not a member of it. While an answer is read aloud, Stop reading shows over the box, and the `SpeakingMark` never shows here.

SwiftUI: a `List`, so the rows under an answer keep their swipes and menus; a bubble is a row with no background and no separator. The box is `AskBox`, in `.safeAreaBar(edge: .bottom)`. A thread that is put back opens at its end.
