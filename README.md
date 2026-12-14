<img src="docs/design/logos/app-icon.svg" width="96" alt="">

# Inglenook

A family assistant for iPhone, iPad and Mac that orchestrates your calendars, reminders and the AI you choose. It lives on the device. There is no Inglenook server.

**The promise.** We never see your data. Inglenook keeps and learns what makes it better for your family, encrypted on your devices, and you can see, correct and delete all of it. You decide, source by source and brain by brain, what sees your data, and action by action, what it can do.

Renamed from Homebase on 10 Dec 2026, because Homebase is also a UK DIY chain. The app's name, Siri phrases and words on screen say Inglenook. Since 12 Dec 2026 the Xcode project, targets, Swift modules, bundle ids and the `inglenook-mcp` helper say Inglenook too, and so does the GitHub repository. Only the family encryption labels keep the old name, because they are protocol constants. Status: builds in CI for all three with Xcode 27, and its tests run on an iPhone 17 Pro simulator. It first ran on a real phone, an iPhone 17 Pro, on 8 Dec 2026; [First run on an iPhone](docs/first-run-iphone.md) lists what has been checked there. It is not on TestFlight.

| Build | Scheme | For |
| --- | --- | --- |
| iPhone | `Inglenook` | Your phone: Today, To do, Board, Ask and Settings, with a tab bar |
| iPad | `Inglenook` (same app) | A sidebar layout and the Board, made for a kitchen wall |
| Mac | `InglenookMac` | The same app on the Mac, plus a connector so Claude Desktop can use Inglenook on your normal plan |

## What it does today

- Locks behind Face ID, Touch ID or your passcode, and locks again whenever it goes to the background. Settings, "Lock when you leave" can give it 1 or 5 minutes of grace instead: come back inside that and Inglenook is as you left it, with no Face ID. During a grace the vault's key stays in the device's memory. Inglenook still locks if the phone locks while it is running. iOS doesn't tell a suspended app that the phone locked, so then the grace's own time is the limit. The app switcher never shows its contents. A new install locks at once.
- Returns to the tab you were on after you unlock. Which tab was open is held in memory, never stored.
- Opens Today on a first-run list until you put it away: the promise in three lines, then Calendars, Reminders, Briefing and Brain, each opening its own screen. Everything still starts off.
- Lists Clean up photos, Find photos and Tidy under Tools at the top of Settings once their source is on, and links to them from Ask when a question asks for one ("clean up my photos"). Plain code picks the link from your words; the brain is told nothing about it.
- Offers questions to start from in an empty Ask, from what is switched on. They are fixed text.
- Says so on the lock screen when what it stored can't be opened with this device's key, which happens if the key was removed, for example by turning the phone's passcode off. "Start again" there erases what can't be opened and starts empty. It reveals nothing, so it needs no Face ID.
- Tells you on Today when a change couldn't be saved, with Try saving again.
- Offers Undo straight after you delete an event from Today. The event's details are held in memory for 5 minutes and dropped on lock. Guests can't be added back: iOS lets no app set them.
- Reads your calendars and reminders on the device, iCloud and Google accounts included, and shows the next 7 days with clashes per family member.
- Answers questions with a brain you pick: Apple's on-device model (the default), Apple's larger model on Private Cloud Compute (iOS 27, no key needed), Claude, ChatGPT, Gemini with your own key, or Ollama on your home network.
- Holds a conversation in Ask, so you can follow up ("And Saturday?"). The conversation stays in memory and is cleared when Inglenook locks; it is never saved, because the replies are made of calendar and reminder contents. If you change the brain or what it may read, the next question starts a fresh conversation, so nothing one brain saw reaches another.
- Answers in a few plain sentences, with the events, reminders and facts they are about shown beneath as the same rows as Today and To do, with clashes said in words. The brain only names items by id; Inglenook draws them from what it has read, so a made-up id shows nothing. Changes an answer proposes wait under it for Confirm or Skip. Apple's models answer through guided generation, so their replies always arrive in the right shape. A cloud brain's reply that can't be read never shows as raw JSON, and a proposal to add an event or reminder you already have is dropped.
- Lets the brain propose changes (add an event, add or tick off a reminder, remember a fact). For each kind of change you choose: Ask each time (the default), Allow and tell me, or Never. Allow and tell me makes the change, shows it in Ask with Undo for 5 minutes, and lists it in Settings, Done without asking. It applies to Apple's on-device model unless you let cloud brains too. Deletes, anything from an email, skills and AI apps on a Mac always wait for your tap.
- Acts for you with a tap: the brain can write a message or an email, share an event as an invite, or run one of your Shortcuts. Each source is off until you switch it on in Settings, Connections, and each action waits under Waiting for you, marked "Leaves this device". Confirm fills in iOS's own Messages or Mail sheet, or the share sheet, and nothing goes until you tap Send there. On the Mac an email opens in your mail app instead. Shortcuts opens only a Shortcut on the list you make in Settings.
- Learns skills: routines the brain proposes, such as "every Sunday at 6pm, check next week for clashes". They are data, not code, and nothing runs until you approve it.
- Keeps a memory of facts you or the brain add, which you can read and delete.
- Adds events by hand with a plain form (the plus button on Today), on any phone, with no AI.
- Captures from a school letter, a screenshot or some text (off by default; switch it on in Settings, Connections, Capture). On Today, tap Capture, then paste, choose a photo or drop something on it. From another app, share to a shortcut that runs "Read this in Inglenook" (Settings, Connections, Capture shows how): Inglenook opens and reads the text, picture or PDF only once you unlock it. Text in a photo is read on the device with Vision, plain code finds the dates, and Inglenook proposes events and reminders. With Apple's model as your brain, it reads the capture too, on the device. With a cloud brain, you can tap Ask on the Capture sheet: it shows exactly what would go before you tap Send. That needs Capture's cloud visibility raised from Nothing. At "Only lines with a date" only those lines go; at "All of it", which only Claude, ChatGPT or Gemini on your own key can get, the whole text goes. Each draft waits for your Add tap, whichever brain found it. Links are never opened: a link goes in the event's notes. Nothing captured is kept.
- Keeps reminders and chores on a To do tab: overdue, today, the next 7 days, later and no date, with a filter per family member. You add, change, tick off and delete them by hand, with no AI. A chore is a reminder that repeats.
- Tidies calendars and reminders (Settings, Connections, Calendars or Reminders, Tidy): duplicate events, calendars with nothing in them for a year either way, reminders ticked off over a year ago, and empty lists. It shows the counts before and after, and you pick what goes.
- Shows a Board: today and tomorrow in large type, one card per family member, clashes and reminders. On iPad it can keep the screen on.
- On the Mac, lets AI apps such as Claude Desktop use Inglenook as a connector (off by default, see below).
- Gives a morning briefing as a notification and a home screen widget, worked out by plain code on the device. No AI and no push server.
- Sends nudges you switch on in Settings, Briefing, each off by default: a clash that wasn't there before, chores overdue (at most once each morning), and a birthday in the next 3 days with nothing else planned that day. They are worked out on the device while Inglenook is unlocked, arrive at the morning notification time, and follow the briefing level. None is sent twice. On iPhone and iPad, a clash added while Inglenook hasn't been opened is caught too: iOS wakes Inglenook in the background now and then, and it reads only the calendar and the small file outside the vault, as the widget does.
- Has an opt-in accessibility add-on, Extra support, in Settings: extra help with remembering and starting things, designed with ADHD in mind, and free. It is off until you switch it on, and each feature has its own switch: a check-in that keeps asking until answered, stronger asks that say the check-in aloud, routines shown one step at a time, the Now view, the rough day switch, and Sit with me, a timed session for one task that counts down beside you, can speak at the points you choose, dims the screen after a short time, and with an AI model chosen offers "I'm stuck" for the next small step, and learning what works, which counts on the device how long a task usually takes and when a check-in is usually done, shows it from five entries up, and may offer one change for you to accept, try for 7 days or send away. A trial ends with the counts before and after, and Keep it or Go back. Each check-in's day can hold a note and a planned length, and every day, note and pattern is listed in What Inglenook knows, where you can change or delete it. With an AI model and Check-ins on in Connections, Ask for a suggestion puts the question to it, and its change waits for your tap. With an AI model chosen, a to-do can be broken down into small steps and Ask can sort everything on your mind into tasks; each drafted reminder waits for your tap. A feature that is off is absent. Inglenook never asks about a diagnosis and keeps none.
- Works with Siri: "Talk to Inglenook", "What's on today in Inglenook", "What's left to do in Inglenook", "Add a family event in Inglenook", "Add a chore in Inglenook" and "I've done a check-in in Inglenook". The app's name has to be in the phrase, and Siri takes "Ingle" as the name too: "Talk to Ingle", "Wake up Ingle".
- Listens in Ask: tap the mic and speak. Speech is turned into text on the device, and Inglenook refuses rather than send your voice to Apple's servers. It can read answers aloud with the best voice installed on the device, or one you pick in Settings, Brain, including your Personal Voice if you allow it. While it speaks, a small Inglenook mark floats over the app with its ember moving to the voice; drag it to any corner, hide it with the chevron, or tap it to open Ask.
- Hands-free on iPhone: when you speak in Ask, a pause sends what you said, the answer is read aloud, and Inglenook listens again. Like a call, the conversation carries on while you move between tabs, with a bar below the tabs to end it. While it lasts the phone doesn't auto-lock; after 20 seconds without a touch the screen dims behind a dark call screen, and it goes dark when you hold the phone to your ear. Tap the mic or End to stop. It stops by itself after 8 seconds of silence, after a minute with nothing happening, when Inglenook locks and when you leave the app, and the brightness goes back to where it was. "Talk to Inglenook", "Talk to Ingle" or "Wake up Ingle" opens Inglenook, unlocks it with Face ID and starts listening.
- Shows the photos themselves in Clean up, and on a card where the brain asks to move photos, so you can see what would go before you choose. Each burst and set of near-duplicates shows the photos it keeps beside the extras. Tap a photo in Clean up to see it larger and keep it, which takes it off the list for that visit. Inglenook doesn't remember what you kept, so a later visit may offer it again; a favourite is never offered.
- Shares photos from Clean up as copies, with where each was taken removed unless you turn that off, and puts them in an album you pick or name.
- Continues a conversation in the Claude app on iPhone and iPad, on your own Claude subscription. Anthropic doesn't let other apps sign in with a subscription, so Ask hands it over instead: "Continue in Claude" shows you exactly what it would share (your question, the conversation, and only what you share with cloud brains), then opens the share sheet. "Paste Claude's answer" brings Claude's reply back into the thread. Inglenook reads it with plain code, and every change it suggests waits for your tap.

## Which phones

Inglenook runs on iOS 27 and later, on iPhone and iPad.

| Phone | What works |
| --- | --- |
| Any iPhone on iOS 27 or later | Today, To do, the Board, clash checks, the briefing, the widget, "What's on today" through Siri, and adding events by hand or from a typed or spoken line |
| iPhone 15 Pro or newer, with Apple Intelligence on | All of that, plus Ask and skills answered by Apple's on-device model |
| iPhone 17 Pro, 17 Pro Max or iPhone Air | The same, with Apple's larger on-device model. Inglenook asks the model how much it can read and sends up to 80 events, reminders and facts per question, where other phones get 40 |
| A phone that supports Apple Intelligence | Apple's larger model on Private Cloud Compute as the brain, within Apple's daily allowance |
| Any of them with a cloud brain or the Mac connector | Ask and skills through the brain you chose |

Without an AI model, a line such as "Swimming Tuesday 5pm for Ella" is read by the system's date detector and plain code, then shown in the add-event form for you to check. Nothing is added until you tap Add.

## What it reads, writes and sends

Every source starts switched off. For each one you choose what Inglenook may do (off, read only, read and write) and, separately, what a cloud brain may see (nothing, titles and times, everything).

| Source | Reads | Writes | Sends |
| --- | --- | --- | --- |
| Calendars | Events from every account on the device. Tidy (Settings, Connections, Calendars) reads events from a year ago to a year ahead and which calendars are read only, subscribed or birthdays, to find duplicate events and unused calendars, and keeps none of it after the screen closes | Events you confirm, or that the brain adds under Allow and tell me. Tidy deletes the duplicates and unused calendars you pick, each batch in one save. Never an event in a read-only, subscribed or birthday calendar, never a repeating event, never your default calendar. From an event's row in Today you can change it or delete it, only in a calendar that can be changed, and only that one occurrence of a repeating event. A delete always waits for your tap | Nothing. iOS syncs your calendars as it does today |
| Reminders | Open reminders, those ticked off today, and lists. Tidy reads every reminder, ticked off or not, to find those ticked off over a year ago and lists with nothing in them, and keeps none of it after the screen closes | Reminders you add, change, tick off or delete on the To do tab, and those the brain proposes and you confirm or allow. Tidy deletes the old reminders and empty lists you pick, each batch in one save. Never a repeating reminder, a read-only list or your default list. A delete always waits for your tap | Nothing. A list you share in Apple's Reminders app reaches the family through iCloud, as it does today, and a tidy changes it for everyone in it |
| Nudges | Events, the device's birthday calendar and chores, live, while Inglenook is unlocked. With new-clash nudges on, iOS also wakes Inglenook in the background now and then to read the next 7 days' events, live, without opening the vault | In the vault: which nudges are on, and hashed keys of the clashes seen and the nudges sent, with their times. With new-clash nudges on, outside the vault: hashed keys of the clashes seen, and of any clash nudge sent from the background, with its time. No titles or names | Nothing. They are local notifications that iOS holds until the morning time |
| Memory | Facts saved in Inglenook | Facts you or the brain add | Nothing |
| Check-ins (as a source for a brain) | Off until you turn it on in Connections. Your check-ins from the vault: each one's question or its reminder's title, read live, its times, and with Learning what works on, what Inglenook has counted from its history and the notes you added to its days | In the vault: a change to when a check-in asks, only after you tap Confirm, run as a 7 day trial with what it was before, so you can keep it or go back. Never anything about a dose. With learning from check-ins Off in What Inglenook knows, a brain sees no counts or notes and can't change anything | Nothing itself. A cloud brain sees a check-in's words, times and counts at Titles and times; the notes only at Everything, which goes only to Claude, ChatGPT or Gemini on your own key |
| Profiles | The family profiles you keep in Settings, People: adult or child, birth month and year (never the full date), likes, dislikes, food, allergies, access needs, memberships and notes, plus a home area (a town or postcode district; a full postcode is cut to its first half), how far you'll travel and a budget | In the vault: the profiles you make and edit, and tags the brain proposes under the learning switches (Ask me to start with). Each learned tag says where it came from and is listed in Settings, What Inglenook knows, to change or delete | Nothing by default. Apple's on-device brain sees everything Inglenook can read. A cloud brain sees profiles only if you raise Profiles from Nothing. At "Ages and interests, no names": each person as a label such as "Child B, 9", with their tags and every allergy, and the home area, travel and budget; answers show names again on the device. At Everything, which goes only to Claude, ChatGPT or Gemini on your own key: names and notes too. Private Cloud Compute, Ollama, the Claude app hand-over and AI apps on the Mac get ages and interests at most |
| Find a time (Today) | Events for the people and weeks you pick, live from Calendars, while the screen is open | Nothing. Tapping a free time opens the event form for you to fill in and add | Nothing. Worked out on the device, and nothing is kept |
| Directions (an event's row) | The event's place, and its position when the calendar has one (a place picked from Maps), live from Calendars. Nothing about which apps are installed: on iPhone and iPad the chosen app's link is tried first, and iOS falls back to its website or Apple Maps | In the vault: which app opens each way of travelling (Settings, Travel) | Nothing from Inglenook. Only when you tap a choice, the place's name and position go in a link to the app it names: Apple Maps, Google Maps or Citymapper, or that app's website if it isn't installed. That app's own privacy then applies |
| Travel times (off by default) | For timed events with a place in the next day: the place, live from Calendars. Home, if you save it, or where the device is while Inglenook is open, which iOS asks about first | In the vault: how you usually travel, the margin (5 minutes to start with), where to start from, and home if you save it, with Delete in Settings, Travel. Leave-by times stay in memory only, and clear on lock. With the briefing on, outside the vault: each leave-by time under a hashed key, no title or place | To Apple Maps, through MapKit, which makes the request itself, so there is no `NetworkGuard` host: the start and end of each journey, and the address you type when saving home. At most 8 lookups each time Inglenook refreshes. Each lookup is listed in the Sent log as "Apple Maps", with the time and no places. No brain sees any of it |
| Capture (paste, photo picker, drag and drop, Shortcuts) | Only the item you hand over on the Capture sheet, to the "Read this in Inglenook" Shortcuts action, or through the share extension (next row): no photo library permission is asked for. The action holds its text, picture or PDF (up to 20 MB) in memory and Inglenook reads it only after you unlock; if Capture is off, it is dropped unread. Text in a picture or a scanned PDF is read on the device with Vision. The text and the proposals are held in memory until you add or skip each one, or close the sheet | Events and reminders you add, through Calendars and Reminders and their grants. Every one waits for your tap, whatever you choose under "When the brain proposes a change" | Nothing by default. Links are never fetched. Apple's model reads a capture on the device. A cloud brain sees one only if you raise Capture's cloud visibility from Nothing, and only after you tap Ask on that capture and then Send. At "Only lines with a date": the lines with a date. At "All of it", which goes only to Claude, ChatGPT or Gemini on your own key (Private Cloud Compute and Ollama still get the dated lines): the whole text. Either way it also sends today's date and time zone, and family names if Memory is shared with cloud brains, to that brain's provider. Never the picture. Each send is listed in the Sent log, without the text |
| Share extension (iPhone and iPad, Capture on) | Only what you share to Inglenook from another app's share sheet: text, a link, or up to 3 pictures. Text in a picture is read on the device with Vision, from a copy at most 2,000 pixels across, and the picture is dropped. A link is never opened. It runs without the vault, a brain or any network code | One sealed file per share in the app group, holding the text, any link, its kind and when it was shared, sealed with HPKE to a public key only Inglenook's vault can open. Complete file protection, excluded from backups. At most 10 wait; each is deleted when you next unlock Inglenook, which hands the text to Capture in memory, or unread after 24 hours. Turning Capture off deletes the inbox, its public key and the private key in the vault | Nothing |
| Photos | Dates, types, burst picks, favourite, hidden and edited marks of photos on this device, to find screenshots older than 30 days and the extra shots in bursts (Settings, Photos, Clean up). For near-duplicates and blurry shots, a preview about 512 pixels across of each photo taken within 10 minutes of another, from this device only, measured on the device with Vision and a sharpness score while Clean up is open. To show you what it found, a small preview of each photo a Clean up row or a card asking to move photos is about, the ones a burst or set keeps included, read from this device as it comes on screen, and a larger one, up to 1,024 pixels across, of a photo you tap in Clean up; a hidden photo is never shown. Whether a photo is on the device, by asking PhotoKit for its first bytes with downloads off; photos only in iCloud are counted and skipped, never downloaded. To look photos up (Settings, Photos, Find): dates, types and favourites across the library, and for things in photos or words in them, a preview from this device read with Vision over the dates you type or a range you pick, plus captions and keywords from Photos on iOS 27. Places only to find photos within a kilometre of another photo, never shown or turned into a name. No faces. When you share, the photos you chose, as they look in Photos, from this device only. Full access is asked for; limited access works on the photos you chose | Moves photos you confirm to Recently Deleted, and Photos asks too. Never a favourite, a hidden photo or a whole burst. A delete always waits for your tap, whatever you choose under "When the brain proposes a change". Adds the photos you chose to an album you pick or name, when you tap. When you share, a copy of each photo in a temporary folder, deleted when the share sheet closes. The vault keeps only whether Remove location is on | Only the copies you share, to the app you pick in the share sheet, with where each photo was taken removed unless you turn Remove location off. A cloud brain or AI app gets photo ids, dates and labels at most ("screenshot", "dog"), never the photos, places or text in them, and its searches can't look for words in photos. Nothing about your photos is kept: a scan or search, its previews and measures live only while Clean up or Find is open. iCloud Photos syncs deletes as it does today |
| Microphone (iPhone and iPad) | Your voice, only after you tap the mic in Ask and until you tap it again | Nothing: the text goes into the question box for you to check | Nothing. iOS may first need Apple's speech model for your language. Inglenook asks before iOS downloads it; no audio or text is sent |
| Reading aloud | The answer being read, and the list of voices installed on the device. Your Personal Voice only if you allow it when Inglenook asks | In the vault: the voice you chose and the corner the speaking mark rests in | Nothing. The voice is made on the device; no text or audio leaves it |
| Messages | Nothing | Nothing. It fills in Messages' own sheet with the people and words the brain proposed, after you tap Confirm. iPhone and iPad only | Only when you tap Send in Messages. Inglenook doesn't keep the message |
| Mail | Nothing | Nothing. It fills in Mail's own sheet after you tap Confirm. Where the device can't send mail, and on the Mac, it opens a `mailto:` link in your mail app instead | Only when you send it from Mail or your mail app. Inglenook doesn't keep the email |
| Event invites | One event, live from Calendars by its id, when you confirm (Calendars must be on) | An invite file (.ics) with the title, times and place, never the notes, in a temporary folder. It is deleted when the share sheet closes | Only to the people and app you pick in the share sheet |
| Shortcuts | Nothing | In the vault: the names of the Shortcuts you list in Settings, Connections, Shortcuts. The brain is told only those names | Nothing itself. After Confirm it opens the listed Shortcut by name, and the Shortcut does what you built it to do |
| On-device brain | Your question (from Sit with me, the task, the time left and what you say), the conversation so far, and what Inglenook can read | Nothing | Nothing |
| Cloud brain (Claude, ChatGPT, Gemini) | Your question (from Sit with me, the task, the time left and what you say), the conversation so far, and only the sources you share with it | Nothing | To that provider's API, with your key. Each send is listed in Settings, Sent log, without its contents. Check key in Settings, Brain sends the key and nothing else to the same API, to ask which models it can use, and is listed too. The Sent log opens with a sentence for the last 7 days (how many sends, where to, which sources) and groups its rows by day; clearing it takes a second tap |
| Ollama | As above | Nothing | To the address you type, on your home network |
| Apple Private Cloud Compute | Your question (from Sit with me, the task, the time left and what you say), the conversation so far, and only the sources you share with cloud brains, at the same level | Nothing | To Apple's Private Cloud Compute servers, through iOS. Apple says requests aren't stored, and publishes the server software for researchers to check. Inglenook opens no connection of its own. Each send is listed in the Sent log, without its contents |
| Claude app hand-over (iPhone and iPad) | Your latest question, the conversation so far, and only the sources you share with cloud brains, at the same level. Never mail. Inglenook's own answers are left out when Apple's on-device model wrote them | A line in the Sent log saying where it went and which sources, without the text. A pasted answer stays in memory and goes nowhere; its changes wait for your tap | Only when you tap Share on the preview and choose the Claude app (or another destination) in the share sheet. No host of Inglenook's own: iOS passes the text to the app you pick |
| AI apps on your Mac (connector) | Only the sources you share with cloud brains, at the same level | Nothing directly: every proposal waits for you | To the AI app on your Mac, which may send it to its provider. Each read is listed in the Sent log |
| Google sign-in for Gmail (not in the app yet) | Nothing from mail | The refresh token, into the vault | Only while Gmail is on: the sign-in page at `accounts.google.com`, in Apple's sign-in sheet; the sign-in code, PKCE verifier and tokens to `oauth2.googleapis.com`. Signing out asks `oauth2.googleapis.com` to revoke the token |
| Gmail reading (not in the app yet) | Messages from the last 30 days that match a search: headers, the snippet and the plain text, held in memory only. The HTML only for a sender's schema.org event data, and only when Gmail checked the sender. Apple's model, when it is your brain, reads one message at a time on the device, with no tools | The ids of messages you have dealt with, into the vault. Never a subject, snippet or body. Events and reminders only when you tap Add on a suggestion | Requests to `gmail.googleapis.com`, only while Gmail is on. No cloud brain sees any mail, your own key included |

Gmail, Home Assistant and Family sharing are listed in the app as planned and can't be switched on yet.

## Email

Email reading is built but not switched on yet: Gmail needs a Google Cloud project with an iOS sign-in client, which hasn't been made. Until then Gmail is listed in Settings, Connections as planned and can't be switched on. The design and its sources are in `docs/plans/email.md`.

What it will do, once Gmail is on:
- **Find dates.** Inglenook reads the last 30 days of mail on your phone and suggests an event or reminder for a message with a date in it, such as "Sports day on Friday, 14:00". It looks only at senders on a short list, such as the school or a club, and at messages with words like "match" or "appointment". Each suggestion shows the real sender address, whether Gmail checked the sender, a warning for a lookalike or forged sender, and the snippet.
- **Three ways to read a date.** The event data some senders put in their email, trusted only when Gmail checked the sender. Plain rules, on every phone, with no brain. And, when Apple's on-device model is your brain and Apple Intelligence is on, the model reads one message at a time on the phone. It is given the message as fenced data and no tools, so all it can do is fill in a draft, which plain code checks. If it finds nothing, the rules still answer.
- **Always ask.** Anything from an email waits for your tap, whatever you choose under "When the brain proposes a change". Add opens the event form already filled in, and no links or attachments go into the event.
- **Keep nothing.** Mail is read live and held in memory. The vault keeps only the sign-in token and the ids of messages you have dealt with. Suggestions are not kept between launches.
- **Tidy the inbox** (later, with Read and write). Newsletters grouped by sender, archived with an "Inglenook/Noise" label in batches you approve, never deleted, and one-click unsubscribe after a sheet naming the sender's host.

What is sent where: requests to `gmail.googleapis.com`, and sign-in to `accounts.google.com` and `oauth2.googleapis.com`, all through Inglenook's network guard and listed in the table above. No mail goes to any cloud brain, your own key included. Inglenook never sends email: it has no send path, and a test checks that none is built.

Google setup, still to do by the owner: a Google Cloud project with the Gmail API on, the audience set to Personal (only the account that made it can sign in), the `gmail.readonly` and `gmail.modify` scopes, and an iOS client whose id goes in `Config/Local.xcconfig`. Gmail won't be in a public release until Google's restricted-scope verification is done, which isn't planned yet.

## What shows outside the lock

Inglenook's own data sits behind Face ID. A notification, a widget and Siri all work while the app is locked, so you choose how much they may show in Settings, Briefing. It starts at Off.

| Level | Notification, widget and Siri show | Kept outside the encrypted vault |
| --- | --- | --- |
| Off | Nothing | Nothing |
| Counts only | "4 events, the first at 09:05", "1 clash". The widget words the time as "Next at 09:05". Nudges say "2 chores overdue" or "A birthday on Sunday 13 December". With Travel times on, the briefing and Siri add "Leave by 08:35" for the soonest, and the time-to-leave nudge says "Leave by 08:35 for your next event" | The level and time. Calendars are numbered, not named. With new-clash nudges on, hashed keys of the clashes already seen, so the background check doesn't repeat one. With Travel times on, leave-by times under hashed keys |
| Titles, times and names | Each event, who it's for, and clashes, with "leave by 08:35" beside an event with a place. Never the place | The level, the time, and which calendar belongs to whom. iOS holds the next 7 mornings' notification text, and the next morning's nudges, until each is due. With new-clash nudges on, hashed keys of the clashes already seen. With Travel times on, leave-by times under hashed keys |
| Any level, with Capture on (iPhone and iPad) | Nothing about what was shared | Capture's sealed inbox: a public key, and up to 10 items you shared to Inglenook, each sealed so only the vault's private key opens it and unreadable while the phone is locked. Each is deleted when you next unlock Inglenook, or unread after 24 hours |

The notifications are local. Inglenook works them out for the next 7 mornings each time you open it, so a briefing can be out of date if the calendar changed since. The widget reads the calendar live and hides its events and counts when the phone is locked. It shows today's date and all-day events, then the rest of today, or tomorrow once today's events are over. At Titles, times and names it also reads each calendar's colour to draw the bar beside an event, and marks clashing events. At Counts only it shows the number of events, the next start time and the number of clashes.

Leave-by times are worked out by the app while it is unlocked, so they can be out of date until Inglenook is next opened. The widget doesn't show them yet.

Siri's "What's left to do" follows the same level: at Counts only it says how many reminders are due today and overdue, with no titles or names. It says nothing about reminders unless Reminders are switched on in Inglenook.

Check-ins follow the same level. With the briefing on, the file outside the vault lists the check-ins due over the next 7 days: a random id, the day and the first ask's time at Counts only, and the question too at Titles, times and names. Never the person's name. The medium and large widgets show a waiting check-in with a tick, and "I've done a check-in in Inglenook" does the same through Siri. At Counts only both say just "Check-in", and Siri offers one only when a single check-in is waiting. A tick from the widget, Siri or a notification's Done is the one thing written while Inglenook is locked: a line with the random id, the day and the time, moved into the vault at the next unlock. With the briefing off, only the notification's Done works.

With stronger asks on, a check-in's later asks can be spoken. The clip is made on the device with the voice you chose and kept outside the vault, so iOS can play it while Inglenook is locked. At Counts only it says a first name and "check-in". At Titles, times and names it says the question. With the briefing off there is no clip. A clip is under 30 seconds and is deleted with its check-in.

"Add a family event" and "Add a chore" never add anything from the lock screen. "Add a chore" opens To do with the chore filled in, for you to check and add.

For "Add a family event", Siri passes what you said to Inglenook, which unlocks with Face ID, works out the event with the brain you chose, and shows it for you to confirm.

## How the privacy claims are checked

- `NetworkGuard` is the only way the app reaches the network. A host is allowed only while a switched-on source or the chosen brain declares it. `swift test` checks that a fresh install allows no host at all, and that each source and brain adds only its own.
- The vault (grants, skills, memory, sent log, your API keys) is sealed with AES-256-GCM. Its key is in the Keychain, readable only after Face ID, Touch ID or the passcode, only on this device, never synced. The file also has iOS complete file protection and is excluded from backups. Tests check the sealed bytes don't contain the plain text and that another key can't open them.
- Calendar and reminder data are never copied into the vault. They are read live from iOS each time. What Inglenook learns from them is kept as short facts you can see and delete, never as copies.
- `swift test` checks the no-AI entry path too: how a typed line is split into title, time and person, and that only known family members are picked out.
- `swift test` checks Capture with invented school letters: it starts off with no host, British dates such as "Friday 9 January" and 9/1/2027 resolve to 9 January, and no capture action ever runs without your tap. For brains it checks that the prompt fences the captured text as data and the text can't close the fence, that a cloud send is refused while Capture's cloud visibility is Nothing, that at "Only lines with a date" the request holds only the dated lines, that "All of it" reaches only a brain on your own key, and that drafts from any brain still wait for your tap. It also checks what the Shortcuts action accepts: text cut to 20,000 characters, pictures and PDFs told apart by their first bytes, and nothing over 20 MB. For the share extension's sealed inbox it checks that an item opens with the vault's key and with no other, that a changed byte fails, that the extension can't open what it sealed, that the sealed bytes don't hold the text, that at most 10 wait and each holds at most 20,000 characters, that an item is deleted unread after 24 hours with no key needed, that unlocking empties the inbox, that turning Capture off deletes the key and the inbox, and that the extension's source files reach no vault, brain or network code.
- `swift test` checks that a fresh install keeps nothing outside the vault, that Counts only keeps and shows no titles or names, and that the briefing is off whenever Calendars are off. It checks that every nudge starts off, that none is sent with the briefing off or twice, that at Counts only a nudge has no titles or names, and that what is kept about sent nudges is only hashed keys. For the background check it tests that nothing is kept outside the vault unless the briefing and new-clash nudges are both on, that the file holds only hashed clash keys, that the background and the unlocked app make the same keys, and that neither repeats a nudge the other sent.
- Done on a check-in's notification is recorded without unlocking. It adds one line to a small file outside the vault, and `swift test` checks that the line holds only the check-in's random id, the day and the time, with no title, name or question, that unlocking moves it into the vault, and that a line for a deleted check-in is dropped. It checks that the list of due check-ins kept for the widget and Siri is empty with the briefing off, holds no question at Counts only and never a name, and leaves out a check-in once answered. For spoken clips it checks that at Counts only a clip holds no question or surname, that there is none with the briefing off, that the file's name says nothing, and that a deleted check-in wants no clip. Ask me later and Skip today still open Inglenook and ask for Face ID.
- Requests to OpenAI and Gemini ask the provider not to store them (`store: false`).

## Use Inglenook from Claude Desktop (Mac)

Claude subscriptions can't be used inside other apps, so this works the other way round: Inglenook becomes a connector that Claude Desktop uses.

1. In the Mac app, open Settings and switch on "Let AI apps on this Mac use Inglenook".
2. Build and install the helper from this repository:

   ```sh
   swift build -c release --product inglenook-mcp
   sudo cp .build/release/inglenook-mcp /usr/local/bin/
   ```

3. In Claude Desktop, open Settings, Developer, Edit Config, and add:

   ```json
   {
     "mcpServers": {
       "inglenook": { "command": "/usr/local/bin/inglenook-mcp" }
     }
   }
   ```

4. Restart Claude Desktop, and keep Inglenook open and unlocked.

The helper holds no data and opens no network connections. It passes messages to a socket file inside the Mac app's sandbox folder, readable only by you. When Inglenook is closed or locked, the helper answers that Inglenook isn't available. The first time, macOS may ask whether Claude can use data from Inglenook.

Claude gets five tools: upcoming events, clashes, reminders, memory, and proposing an action. Proposals always wait under Today for you to confirm.

## Build it

You need a Mac with Xcode 27, which needs macOS Tahoe 26.6 or later, and [Homebrew](https://brew.sh).

```sh
scripts/setup-mac.sh
```

The script checks Xcode, installs [XcodeGen](https://github.com/yonaskolb/XcodeGen) if it is missing, creates `Inglenook.xcodeproj` and opens it. CI runs the same script, so this path is tested on every pull request.

In Xcode, pick your team under Signing & Capabilities for the `Inglenook` and `InglenookWidget` targets, then run the script once more. It copies the team into `Config/Local.xcconfig`, which git ignores, so you don't have to pick it again when the project is recreated.

Run `Inglenook` on an iPhone or iPad with iOS 27 or later, or `InglenookMac` on macOS 26. A free Apple Account is enough for your own phone. [First run on an iPhone](docs/first-run-iphone.md) has the steps and a list of what to check, and which of them have passed on a real phone so far.

CI stopped building with Xcode 26 on 8 Dec 2026, so that version is no longer checked.

### Share it through TestFlight

TestFlight needs a paid Apple Developer Program membership. Builds installed from TestFlight last 90 days, rather than 7 from Xcode with a free account.

1. In Xcode, Settings, Accounts, sign in with the Apple Account that holds the membership. Then pick that team (not "Personal Team") for `Inglenook` and `InglenookWidget`, and run `scripts/setup-mac.sh` again.
2. In [App Store Connect](https://appstoreconnect.apple.com), Apps, add a new iOS app with the bundle id `com.thisnamespace.inglenook`. The name must be unique on the App Store; the name on the home screen stays Inglenook.
3. Run `scripts/testflight.sh`. It archives the app with a new build number and uploads it. `scripts/testflight.sh --no-upload` stops after signing, to check it.
4. In App Store Connect, TestFlight, answer the export compliance question for the build, then add testers:
   - Internal testers are people in your App Store Connect team. They get builds straight away.
   - External testers, such as family, get an email or a public link. Apple reviews the first build before they can install it.
5. Each tester installs Apple's TestFlight app and taps the invitation.

Each phone keeps its own encrypted data. Installing from TestFlight over a build from Xcode starts Inglenook afresh on that phone, because the signing team is different.

Core tests run anywhere Swift 6 runs:

```sh
swift test
```

## Layout

- `Sources/InglenookCore`: every rule about access, the network, the brain, skills, memory, the vault, and the connector's MCP handler. No UI and no Apple-only frameworks, so it is tested on Linux and macOS.
- `Sources/InglenookSocket`: the local socket the Mac connector uses.
- `Sources/inglenook-mcp`: the helper Claude Desktop launches.
- `Shared`: the SwiftUI app for iPhone, iPad and Mac. Face ID lock, the vault on disk, EventKit, the screens, the Siri shortcuts and the notification scheduler.
- `Shared/Briefing`: the only app code the widget also gets. It reads the calendar, reminders and the outside-the-lock settings file; it can't reach the vault.
- `Shared/Voice`: speech to text on the device for Ask, and reading answers aloud.
- `Widget`: the home screen briefing widget (iPhone and iPad).
- `UITests`: Apple's accessibility audit on every tab, and flows that use the app as a person would. `FlowTests` does things by hand: events, reminders and chores, a timer, clashes, the briefing, check-ins, a rough day, Capture, Memory and quick add. `BrainFlowTests` asks questions of a scripted stand-in for Apple's model (`Shared/Brain/UITestBrain.swift`, debug builds only) and checks that what it proposes waits for Confirm, is refused at Read only, or runs with Undo under Allow and tell me. `PrivacyFlowTests` checks that a cloud brain asks before the first send and that Erase forgets everything. `DeviceFlowTests` covers Tidy, Photos (Clean up and Find, on photos `scripts/make-test-photos.swift` makes), Shortcuts and voice: nothing is deleted, moved or opened without your tap. A pull request's CI runs only `PrivacyFlowTests` and the check that a fresh install allows no servers, about 5 minutes. Everything else, the audit included, runs on each push to main, and a failure there is fixed forward. Before pushing a change to what people see, run the set it touches on your Mac: `scripts/ui-tests.sh audit`, `flows`, `brain`, `privacy`, `device` or `all`, with a test name after the set to run just that test, such as `scripts/ui-tests.sh audit testTravelPassesTheAudit`. The simulator can't run Vision's feature prints, so near-duplicates and blurry shots are checked on a phone. Each flow keeps screenshots in the test report, and CI keeps the report for 14 days, with a screen recording of any test that failed.
- `MacUITests`: the Mac's flows: the Go menu, Command-F for To do's search, Settings in its own window, the connector for AI apps (off until you turn it on), Ask with and without a brain, and an answer read as VoiceOver reads it. macOS can't be given Calendars or Reminders beforehand, so these stay with what needs no permission. A Mac UI test drives the pointer and keyboard while it runs.
- `Assets/AppIcon.icon`: the app icon for iPhone and Mac, an Icon Composer document with the arch and the ember as layers. `scripts/make-icon.py` writes it from `docs/design/logos/app-icon.svg`. The iOS and macOS catalogues also hold a classic `AppIcon` set of the same artwork, written by `scripts/make-icon-sets.swift`, because Xcode's own panels (a target's General tab, the Xcode Cloud product list) draw only that. The apps use the Icon Composer icon. `Assets/iOS`, `Assets/macOS`, `Assets/Widget`: the brand's colours, which `scripts/make-colours.py` writes from `docs/design/tokens.json`.
- `docs/design`: the design system. The app keeps the system's own surfaces, controls and text, and adds the tint, four colours with a meaning, the serif in a few places and the arch.
- `Config`: signing settings. Your team ID goes in `Config/Local.xcconfig`, which is not committed.
- `scripts/setup-mac.sh`: gets a Mac ready to build.

## Later

- Android: Gemini Nano now runs on recent Android flagships through ML Kit's Prompt API, so an Android app could keep the same on-device-first design.
- Family, Gmail and Home Assistant connectors, and the rest of Photos: look-up.

## Licence

MIT
