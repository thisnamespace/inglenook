import XCTest

/// Flows where a brain answers and proposes changes. A scripted stand-in takes the place of Apple's
/// on-device model, so the answer is the same every time; everything after the answer is the app's
/// own code. These check the promise in AGENTS.md rule 4: the brain proposes, Inglenook decides.
final class BrainFlowTests: FlowTestCase {
    /// Asks for something to be added, and waits for its card. What is said above it depends on the week: said back with
    /// "Shall I?", or in the brain's words when a bank holiday or an invitation was in sight, and then only a tap adds it.
    @MainActor
    private func askForAChange(_ question: String, file: StaticString = #filePath, line: UInt = #line) {
        open("Ask")
        type(question, into: growingField, file: file, line: line)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForExistence(timeout: 10), "Nothing waits under the answer.", file: file, line: line)
    }

    /// Send puts the keyboard away, and the box comes down to the tabs with it, with no scroll to help it.
    @MainActor
    func testTheReplyBoxComesDownWithTheKeyboard() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("An iPad's tabs aren't under the box.") }
        try launch(brain: .scripted, script: ["volcanoes": ["reply": "Melted rock pushes up."], "whales": ["reply": "Half a brain at a time."]])
        open("Ask")
        let box = app.otherElements["ask-box"].firstMatch, tabs = app.tabBars.firstMatch
        for (question, answer) in [("Why do volcanoes erupt?", "Melted rock"), ("How do whales sleep?", "Half a brain")] {
            type(question, into: growingField)
            app.buttons["ask-send"].firstMatch.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Send leaves the keyboard up.")
            XCTAssertTrue(text(containing: answer).waitForExistence(timeout: 10), "It wasn't answered.")
            Thread.sleep(forTimeInterval: 1)
            snap("The box after \(question)")
            XCTAssertLessThan(tabs.frame.minY - box.frame.maxY, 60, "The box floats over an empty band.")
        }
    }

    /// An event the brain proposes is not in the calendar until Confirm is tapped.
    @MainActor
    func testAProposedEventWaitsForConfirm() throws {
        let title = unique("Swimming")
        try launch(brain: .scripted, script: [
            "swimming": ["reply": "I can add that for you.",
                         "actions": [["tool": "calendar.create",
                                      "arguments": ["title": title, "start": tomorrow(at: 10), "end": tomorrow(at: 11)]]]]
        ], arguments: ["-InglenookAsksFirst"])
        turnOn("Calendars")

        askForAChange("Add swimming tomorrow at 10")
        XCTAssertTrue(text(containing: "Apple's on-device AI \u{00B7} On this device").exists, "Ask doesn't say where the answer came from.")
        XCTAssertTrue(text(containing: "Add event: \(title)").waitForExistence(timeout: 5), "The proposal is not under the answer.")
        XCTAssertTrue(text(containing: "Waiting for you, Add event: \(title)").exists,
                      "The card under the answer doesn't say it is waiting.")
        snap("Proposal waiting in Ask")
        try auditElements(labelled: [title, "Confirm", "Skip"], on: "the card in Ask")

        // The event would be tomorrow's, so look there, then at what is waiting.
        open("Today")
        showDay(1)
        XCTAssertFalse(eventRow(title).exists, "The event was added before Confirm.")
        // Home was left on the conversation. A new day opens on it (iPhone); an iPad has both.
        open("Ask")
        XCTAssertTrue(find(app.buttons["Confirm"].firstMatch), "Home doesn't show what is waiting.")
        // Confirm and Skip side by side at the same width, Confirm first.
        let confirmButton = app.buttons["Confirm"].firstMatch, skipButton = app.buttons["Skip"].firstMatch
        XCTAssertLessThan(confirmButton.frame.minX, skipButton.frame.minX, "Confirm is not on the left.")
        XCTAssertEqual(confirmButton.frame.width, skipButton.frame.width, accuracy: 1, "Confirm and Skip differ in width.")
        snap("Proposal still waiting on Home")

        app.buttons["Confirm"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForNonExistence(timeout: 5), "The proposal is still waiting after Confirm.")
        XCTAssertTrue(text(containing: "Added").waitForExistence(timeout: 5), "Confirm didn't say what it added.")
        open("Today")
        showDay(1)
        XCTAssertTrue(find(eventRow(title)), "The confirmed event is not in Calendar.")
        snap("Confirmed event in Calendar")

        deleteEvent(title)
    }

    /// A plain question brings no change and no skill with its answer, whatever the AI sends with it.
    @MainActor
    func testAQuestionBringsNoChangeWithItsAnswer() throws {
        try launch(brain: .scripted, script: [
            "what's on": ["reply": "Nothing tomorrow.",
                          "actions": [["tool": "reminders.create", "arguments": ["title": "Buy stamps"]]],
                          "skills": [["name": "Weekly check", "instruction": "Every Monday, check the week"]]]
        ])
        turnOn("Reminders")
        ask("What's on tomorrow?", expecting: "Nothing tomorrow.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "A question came with a change.")
        XCTAssertFalse(text(containing: "Not done").exists, "It says what nobody asked for wasn't done.")
        XCTAssertFalse(text(containing: "skill proposed").exists, "A question came with a skill.")
        snap("A question and only its answer")
    }

    /// A change with no name is filled in from the person's own words, or refused with its reason. Never offered as it is.
    @MainActor
    func testAChangeWithNoNameIsNeverOffered() throws {
        let nameless: [String: Any] = ["tool": "reminders.create", "arguments": [String: String]()]
        try launch(brain: .scripted, script: [
            "parcel": ["reply": "I can add that.", "actions": [nameless]],
            "sort a reminder": ["reply": "I can add that.", "actions": [nameless]]
        ], arguments: ["-InglenookAsksFirst"])
        turnOn("Reminders")
        ask("Sort a reminder out for me", expecting: "That change wasn't made. The reason is below.")
        XCTAssertTrue(text(containing: "It had no name").waitForExistence(timeout: 5), "It doesn't say why.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "A change with no name was offered.")
        askForAChange("Remind me about the parcel")
        XCTAssertTrue(text(containing: "Add reminder: Parcel").waitForExistence(timeout: 5), "Its name wasn't taken from the words.")
        reach(app.buttons["Skip"].firstMatch)
    }

    /// Skip drops a proposal: nothing is added and nothing is left waiting.
    @MainActor
    func testSkipDropsAProposal() throws {
        let title = unique("Choir")
        try launch(brain: .scripted, script: [
            "choir": ["reply": "Shall I add it?",
                      "actions": [["tool": "calendar.create",
                                   "arguments": ["title": title, "start": tomorrow(at: 18), "end": tomorrow(at: 19)]]]]
        ], arguments: ["-InglenookAsksFirst"])
        turnOn("Calendars")

        askForAChange("Add choir tomorrow at 6")
        let skip = app.buttons["Skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "The proposal has no Skip.")
        skip.tap()
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForNonExistence(timeout: 5), "The proposal is still there after Skip.")
        snap("Skipped in Ask")

        open("Today")
        showDay(1)
        XCTAssertFalse(eventRow(title).exists, "A skipped proposal was added.")
    }

    /// With Calendars at Read only, a change the brain proposes is refused: no Confirm is offered.
    @MainActor
    func testReadOnlyRefusesAChange() throws {
        let title = unique("Cinema")
        try launch(brain: .scripted, script: [
            "cinema": ["reply": "Adding it now.",
                       "actions": [["tool": "calendar.create",
                                    "arguments": ["title": title, "start": tomorrow(at: 19), "end": tomorrow(at: 21)]]]]
        ])
        turnOn("Calendars", to: "Read only")

        // The brain's own words are not shown: nothing was added, so nothing may say it was.
        ask("Add cinema tomorrow at 7", expecting: "That change wasn't made. The reason is below.")
        XCTAssertFalse(text(containing: "Adding it now").exists, "The brain's claim is shown above a refusal.")
        XCTAssertTrue(text(containing: "Not done. Calendars is set to Read only.").waitForExistence(timeout: 5),
                      "The refused change doesn't say why it wasn't made.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "A change was offered while Calendars are read only.")
        snap("Change refused at Read only")
        // The refusal leads to the screen that changes the grant. Opening it changes nothing.
        reach(app.buttons["Change Calendars in Settings"].firstMatch)
        XCTAssertTrue(button(startingWith: "Inglenook may").waitForExistence(timeout: 5),
                      "The refusal doesn't lead to Calendars' settings.")
        XCTAssertTrue(button(startingWith: "Inglenook may").label.contains("Read only")
                      || (button(startingWith: "Inglenook may").value as? String ?? "").contains("Read only"),
                      "Opening Calendars' settings from a refusal changed the grant.")
        snap("Calendars' settings from the refusal")
        goBack()

        open("Today")
        showDay(1)
        XCTAssertFalse(eventRow(title).exists, "A refused change was made.")
    }

    /// An answer shows the events it is about from Inglenook's own data, a follow-up keeps the
    /// thread, and a delete the brain proposes names the event and waits for Confirm. A delete
    /// can't be set to run without asking.
    @MainActor
    func testAnAnswerShowsItsEventAndADeleteAlwaysWaits() throws {
        let title = unique("Vet")
        try launch(brain: .scripted, script: [
            "what's on": ["reply": "You have the vet.", "mentions": ["{{id:\(title)}}"]],
            "cancel": ["reply": "I can delete it.",
                       "actions": [["tool": "calendar.delete", "arguments": ["eventID": "{{id:\(title)}}"]]]]
        ])
        turnOn("Calendars")
        // The choices for a delete leave out Allow and tell me (rule 4).
        reach(button(startingWith: "Delete an event"))
        XCTAssertTrue(app.buttons["Never"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Allow and tell me"].exists, "A delete may be set to run without asking.")
        snap("A delete can only ask or never")
        app.buttons["Ask each time"].firstMatch.tap()

        addEvent(title)
        ask("What's on this week?", expecting: "You have the vet.")
        XCTAssertTrue(find(eventRow(title)), "The answer doesn't show the event it mentions.")
        snap("Answer with its event")

        // It may be said back for a yes as well (`SpokenYes`), unless someone else's words were in sight. Its card is there either way.
        type("Please cancel it", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForExistence(timeout: 10), "The delete has no card.")
        XCTAssertTrue(app.staticTexts["You asked: What's on this week?"].exists, "The follow-up lost the earlier question.")
        XCTAssertTrue(find(text(containing: "Delete event: \(title)")), "The delete doesn't name the event.")
        snap("Delete waiting in Ask")
        open("Today")
        XCTAssertTrue(find(eventRow(title)), "The event went before Confirm.")

        open("Ask")
        reach(app.buttons["Confirm"].firstMatch)
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForNonExistence(timeout: 5))
        snap("Delete confirmed")
        open("Today")
        XCTAssertTrue(eventRow(title).waitForNonExistence(timeout: 5), "The event is still in Calendar after the delete was confirmed.")
    }

    /// Allow and tell me: the change is made straight away, shown with Undo, and logged. Undo takes it back.
    @MainActor
    func testAllowAndTellMakesTheChangeThenUndoes() throws {
        let title = unique("Buy stamps")
        try launch(brain: .scripted, script: [
            "remind": ["reply": "Done.", "actions": [["tool": "reminders.create", "arguments": ["title": title]]]]
        ])
        // Calendars off, in case an earlier flow left them on: the simulator's UK Holidays is a
        // subscribed calendar, so from late December New Year's Day is in Ask's week, and a change
        // from a brain shown someone else's words always waits (rule 4). This tests Allow and tell me.
        turnOn("Calendars", to: "Off")
        turnOn("Reminders")
        choose("Allow and tell me", for: "Add a reminder")
        snap("Add a reminder set to Allow and tell me")

        ask("Remind me to buy stamps", expecting: "Done.")
        XCTAssertTrue(text(containing: "Done without asking: Added reminder: \(title)").waitForExistence(timeout: 5),
                      "Ask doesn't say what was done without asking.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "The change waited although it was allowed.")
        snap("Done without asking, with Undo")

        open("To do")
        XCTAssertTrue(find(app.buttons["Mark \(title) as done"].firstMatch), "The reminder is not on To do.")
        openPrivacy("Done without asking")
        XCTAssertFalse(app.staticTexts["Nothing yet"].waitForExistence(timeout: 2), "The change is not in the log.")
        snap("Logged under Done without asking")
        goBack()

        open("Ask")
        reach(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(app.staticTexts["Undone."].waitForExistence(timeout: 5))
        snap("Undone")
        open("To do")
        XCTAssertTrue(app.buttons["Mark \(title) as done"].firstMatch.waitForNonExistence(timeout: 5),
                      "The reminder is still on To do after Undo.")
    }

    /// A change a cloud brain proposes waits for the person's tap, even where Allow and tell me is
    /// chosen: that choice is for Apple's on-device AI until the person says cloud brains may
    /// too. Once they have, it is made, shown with Undo and its send linked (rule 4).
    /// The script stands in for Claude's answer, so nothing is sent: see `scriptedCloudReply`.
    @MainActor
    func testACloudBrainsChangeWaitsUnlessCloudBrainsMayAct() throws {
        let waits = unique("Buy stamps"), runs = unique("Post parcel")
        try launch(brain: .scripted, script: [
            "stamps": ["reply": "I can add that.", "actions": [["tool": "reminders.create", "arguments": ["title": waits]]]],
            "parcel": ["reply": "Done.", "actions": [["tool": "reminders.create", "arguments": ["title": runs]]]]
        ], arguments: ["-InglenookAsksFirst"])
        turnOn("Reminders")
        choose("Allow and tell me", for: "Add a reminder")
        let cloudMayToo = app.switches["Cloud AI may too"].firstMatch
        XCTAssertTrue(find(cloudMayToo), "Reminders has no switch for cloud brains.")
        XCTAssertEqual(cloudMayToo.value as? String, "0", "Cloud brains may act without asking before anyone chose it.")

        // Claude on an invented key, as Ask's brain.
        openSettings("ai")
        choose("Claude (Anthropic)", for: "AI")
        type("not-a-real-key", into: app.secureTextFields["API key"].firstMatch)
        reach(app.buttons["Save key"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Saved")).firstMatch.waitForExistence(timeout: 5), "The key was not saved.")

        // Saving the key lets go of the field, so the keyboard no longer covers the tab bar.
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard stayed up after Save key.")
        // By default the change waits, although Add a reminder is set to Allow and tell me.
        open("Ask")
        type("Remind me to buy stamps", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        let agree = app.buttons["Agree and send"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 5), "The first send to a cloud brain didn't ask first.")
        agree.tap()
        // Said back in full, never in the brain's own words.
        XCTAssertTrue(text(containing: "I'll add a reminder, \(waits), in ").waitForExistence(timeout: 10), "It wasn't said back.")
        hideKeyboard()
        XCTAssertTrue(find(text(containing: "Add reminder: \(waits)")), "The cloud brain's change is not waiting under the answer.")
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.exists, "A cloud brain's change has no Confirm.")
        XCTAssertFalse(text(containing: "Done without asking").exists, "A cloud brain's change ran without being allowed to.")
        XCTAssertTrue(text(containing: "Claude (Anthropic), Sonnet 5.6 \u{00B7} Leaves this device: api.anthropic.com").exists, "The answer doesn't say where the question went.")
        snap("A cloud brain's change waits")
        open("To do")
        XCTAssertFalse(app.buttons["Mark \(waits) as done"].exists, "The reminder was added before Confirm.")
        open("Ask")
        reach(app.buttons["Skip"].firstMatch)

        // The person lets cloud brains act too, for Reminders.
        openConnection("Reminders")
        XCTAssertTrue(find(cloudMayToo), "Reminders has no switch for cloud brains.")
        cloudMayToo.tap()
        if cloudMayToo.value as? String != "1" { cloudMayToo.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        XCTAssertEqual(cloudMayToo.value as? String, "1", "Cloud brains may too could not be switched on.")
        snap("Cloud AI may too")

        open("Ask")
        type("Remind me to post the parcel", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        // Claude was agreed to on the first send. If the sheet asks again, it is agreed to again.
        if agree.waitForExistence(timeout: 3) { agree.tap() }
        XCTAssertTrue(answer("Done.").waitForExistence(timeout: 10), "Ask did not answer.")
        hideKeyboard()
        XCTAssertTrue(find(text(containing: "Done without asking: Added reminder: \(runs)")),
                      "Ask doesn't say what the cloud brain did without asking.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "The change waited although cloud brains were allowed.")
        XCTAssertTrue(find(app.buttons["Undo"].firstMatch), "A change made without asking has no Undo.")
        snap("A cloud brain's change, done with Undo")
        // A tap on the badge says what went and where, and leads to the Sent log. Not under the answer:
        // the badge alone is there (30 Dec 2026).
        XCTAssertFalse(text(containing: "went to Anthropic's servers").exists, "The small print is still under the answer.")
        let badges = app.buttons.matching(identifier: "what-was-sent")
        let badge = badges.element(boundBy: max(badges.count - 1, 0))
        XCTAssertTrue(findAbove(badge) || find(badge), "The answer has no badge to tap.")
        badge.tap()
        XCTAssertTrue(text(containing: "went to Anthropic's servers").waitForExistence(timeout: 5), "The badge doesn't say where it went.")
        XCTAssertTrue(app.buttons["Sent log"].firstMatch.exists, "The badge doesn't lead to the Sent log.")
        snap("What was sent")
        app.buttons["Close"].firstMatch.tap()

        XCTAssertTrue(findAbove(app.buttons["Undo"].firstMatch), "Undo can't be reached.")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Undone."].waitForExistence(timeout: 5))
        open("To do")
        XCTAssertTrue(app.buttons["Mark \(runs) as done"].firstMatch.waitForNonExistence(timeout: 5),
                      "The reminder is still on To do after Undo.")
    }

    /// A fact the brain wants to keep waits for Confirm, then is listed as learned in What Inglenook knows (rule 6).
    @MainActor
    func testAFactFromTheBrainWaitsThenIsListedAsTheBrains() throws {
        let fact = "Sam is allergic to peanuts"
        try launch(brain: .scripted, script: [
            "allergic": ["reply": "I'll keep that in mind.", "actions": [["tool": "memory.save", "arguments": ["text": fact]]]]
        ])
        turnOn("Memory")

        ask("Sam is allergic to peanuts", expecting: "I'll keep that in mind.")
        XCTAssertTrue(text(containing: "Remember: \(fact)").waitForExistence(timeout: 5), "The fact is not waiting under the answer.")
        snap("Fact waiting in Ask")
        reach(app.buttons["Confirm"].firstMatch)
        XCTAssertTrue(text(containing: "Remembered: \(fact)").waitForExistence(timeout: 5))

        openPrivacy("What Inglenook knows")
        XCTAssertTrue(app.staticTexts[fact].waitForExistence(timeout: 5), "The fact is not in What Inglenook knows.")
        XCTAssertTrue(text(containing: "Learned from a question in the conversation").exists, "The fact doesn't say where it was learned.")
        snap("Fact listed as the brain's")
    }

    /// Something built with AI is drafted on the screen that asked for it, and never joins the
    /// conversation in Ask (Michael, 28 Dec 2026).
    @MainActor
    func testBuildingWithAIStaysOnItsOwnScreen() throws {
        try launch(brain: .scripted, script: [
            "dinosaurs": ["reply": "Here is Percy to check.",
                          "actions": [["tool": "profiles.build", "arguments": ["name": "Percy", "stage": "child", "likes": "dinosaurs"]]]]
        ])
        turnOn("Profiles")
        openSettings("people")
        reach(app.buttons["people-add"].firstMatch)
        let field = app.descendants(matching: .any).matching(identifier: "ask-to-build-words").firstMatch
        XCTAssertTrue(find(field), "Adding someone has no Ask AI to build it.")
        type("Percy, a child who loves dinosaurs", into: field)
        // As a person does it: the keyboard stays up and Build it is scrolled above it. Putting the
        // keyboard away first left the tap with nothing to do (28 Dec 2026).
        reach(app.buttons["ask-to-build"].firstMatch)

        // The answer comes in under the button, which may be at the foot of the screen: scroll to it.
        _ = app.buttons["ask-to-build"].firstMatch.waitForExistence(timeout: 10)
        XCTAssertTrue(find(text(containing: "Here is Percy to check.")), "The draft didn't come back where it was asked for.")
        snap("A person drafted on People")
        reach(app.buttons["Confirm"].firstMatch)
        goBack()
        XCTAssertTrue(button(startingWith: "Percy").waitForExistence(timeout: 5), "Confirm didn't add Percy.")

        open("Ask")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "You asked")).firstMatch.exists,
                       "The build joined the conversation in Ask.")
    }

    /// Ask for a suggestion on a check-in's History is answered there; the brain's change waits with
    /// the check-in named and Inglenook's own counts, and Confirm starts a 7 day trial (roadmap 8.9).
    @MainActor
    func testABrainsCheckInChangeWaitsThenRunsAsATrial() throws {
        try launch(brain: .scripted, script: [
            "suggest at most one change": [
                "reply": "It is usually done later than it first asks.",
                "actions": [["tool": "checkins.change",
                             "arguments": ["checkInID": "{{id:Have you fed the fish?}}", "firstAsk": "08:30"]]]]
        ], arguments: ["-InglenookSeedLearning"])
        turnOn("Check-ins")

        open("Home")
        reach(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "fed the fish")).firstMatch)
        let history = app.buttons["History"].firstMatch
        reach(history)
        let askFor = app.buttons["Ask for a suggestion"].firstMatch
        XCTAssertTrue(find(askFor), "History doesn't offer Ask for a suggestion with Check-ins on.")
        snap("Ask for a suggestion on History")
        askFor.tap()

        // The answer comes in under the button, below the fold on an iPhone: scroll to it once
        // the button is back, which is when the answer is in.
        _ = app.buttons["Ask for a suggestion"].firstMatch.waitForExistence(timeout: 10)
        XCTAssertTrue(find(text(containing: "It is usually done later than it first asks.")),
                      "History did not show the suggestion.")
        XCTAssertTrue(text(containing: "Try for 7 days: Have you fed the fish?, first ask at 08:30, not 08:00").waitForExistence(timeout: 5),
                      "The change doesn't name the check-in and what it changes.")
        XCTAssertTrue(text(containing: "from 5 days").exists, "The change doesn't show Inglenook's own counts.")
        snap("Check-in change waiting on History")
        reach(app.buttons["Confirm"].firstMatch)
        XCTAssertTrue(text(containing: "Trying for 7 days: first ask at 08:30").waitForExistence(timeout: 5),
                      "Confirm didn't start the trial.")

        // Confirmed on History itself, in the check-in's sheet, so the trial shows on the same screen.
        XCTAssertTrue(findAbove(app.staticTexts["On a 7 day trial"].firstMatch), "History doesn't show the trial.")
        XCTAssertTrue(text(containing: "Suggested by Apple's on-device AI").exists, "The trial doesn't say who suggested it.")
        snap("Trial on History")
    }

    /// A brain's addition to a profile waits for Confirm, names the person rather than the label, and
    /// is then listed in What Inglenook knows with where it came from (rules 4 and 6).
    @MainActor
    func testAProfileChangeFromTheBrainWaitsThenSaysWhereItCameFrom() throws {
        try launch(brain: .scripted, script: [
            "museum": ["reply": "Adult A would enjoy more museums.",
                       "actions": [["tool": "profiles.add", "arguments": ["person": "Adult A", "field": "likes", "text": "museums"]]]]
        ])
        turnOn("Profiles")
        addProfile("Robin")

        ask("Robin loved the museum", expecting: "Robin would enjoy more museums.")
        XCTAssertTrue(text(containing: "to Robin's likes").waitForExistence(timeout: 5), "The change is not waiting under the answer.")
        snap("Profile change waiting in Ask")
        reach(app.buttons["Confirm"].firstMatch)
        XCTAssertTrue(text(containing: "Added").waitForExistence(timeout: 5))

        openPrivacy("What Inglenook knows")
        XCTAssertTrue(find(text(containing: "Robin, likes: museums")), "The learned like is not in What Inglenook knows.")
        XCTAssertTrue(text(containing: "Learned from a question in the conversation").exists, "The like doesn't say where it was learned.")
        snap("Profile change listed as the brain's")
    }

    /// A skill the brain proposes does nothing until it is approved in Settings, AI (rule 5: skills are data).
    @MainActor
    func testAProposedSkillWaitsForApproval() throws {
        try launch(brain: .scripted, script: [
            "every sunday": ["reply": "I've proposed a routine for that.",
                             "skills": [["name": "Sunday plan", "instruction": "Summarise the week ahead."]]]
        ])
        ask("Every Sunday, tell me the week ahead", expecting: "I've proposed a routine for that.")
        XCTAssertTrue(text(containing: "1 new skill proposed").waitForExistence(timeout: 5), "Ask doesn't say a skill was proposed.")
        snap("Skill proposed in Ask")

        openSettings("ai")
        let skills = app.buttons["ai-skills"].firstMatch
        XCTAssertTrue(find(skills, swipes: 12), "AI has no way to Skills.")
        XCTAssertTrue(skills.label.contains("1 waiting for approval"), "AI doesn't say a skill is waiting.")
        skills.tap()
        XCTAssertTrue(app.staticTexts["Sunday plan"].waitForExistence(timeout: 5), "The proposed skill is not listed.")
        snap("Skill waiting for approval")
        reach(app.buttons["Approve"].firstMatch)
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 5), "The skill is not running after Approve.")
        snap("Skill approved")
    }

    // MARK: Sit with me

    /// Starts a Sit with me session from Home at the level that talks to the brain.
    @MainActor
    func startSittingWithTheBrain(_ task: String) {
        open("Home")
        reach(app.buttons["Sit with me"].firstMatch)
        // Return puts the keyboard away.
        type(task + "\n", into: app.textFields.firstMatch)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Return left the keyboard up.")
        choose("Spoken lines and the AI", for: "During the session")
        reach(app.buttons["Start"].firstMatch)
        XCTAssertTrue(app.buttons["I've finished"].firstMatch.waitForExistence(timeout: 5), "The session didn't start.")
    }

    /// "I'm stuck" during a session goes the way a question in Ask does: the brain's answer says
    /// which model gave it and where, and a change it proposes is still checked against the grant
    /// (rule 4). Nothing said is kept with the session.
    @MainActor
    func testImStuckInSitWithMeGoesThroughTheBrainPath() throws {
        let title = unique("Glasses")
        try launch(brain: .scripted, script: [
            "stuck": ["reply": "Start with the glasses.",
                      "actions": [["tool": "calendar.create",
                                   "arguments": ["title": title, "start": tomorrow(at: 10), "end": tomorrow(at: 11)]]]]
        ])
        startSittingWithTheBrain("Washing up")

        reach(app.buttons["I'm stuck"].firstMatch)
        XCTAssertTrue(app.staticTexts["Inglenook: Start with the glasses."].firstMatch.waitForExistence(timeout: 10),
                      "I'm stuck got no answer.")
        XCTAssertTrue(text(containing: "Answered by").exists, "The answer doesn't say which brain gave it.")
        XCTAssertTrue(text(containing: "On this device").exists, "The answer has no boundary badge.")
        // Calendars are off, so the change the brain proposed is refused, not offered or made.
        XCTAssertTrue(find(text(containing: "Not allowed:")), "A change from the brain wasn't checked against the grant.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "A change was offered while Calendars are off.")
        snap("I'm stuck answered")

        reach(app.buttons["I've finished"].firstMatch)
        reach(app.buttons["Yes, done"].firstMatch)
        let kept = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Planned 20 minutes")).firstMatch
        XCTAssertTrue(find(kept), "The session wasn't kept.")
        XCTAssertFalse(app.staticTexts["Inglenook: Start with the glasses."].exists, "What was said outlived the session.")
    }

    /// With no brain the session still runs, and "I'm stuck" says plainly that it needs one (rule 12).
    @MainActor
    func testWithNoBrainImStuckSaysItNeedsOne() throws {
        try launch(brain: .none)
        startSittingWithTheBrain("Emails")
        let stuck = app.buttons["I'm stuck"].firstMatch
        XCTAssertTrue(find(stuck), "I'm stuck isn't shown.")
        XCTAssertFalse(stuck.isEnabled, "I'm stuck can be tapped with no brain.")
        XCTAssertTrue(find(text(containing: "needs an AI")), "Nothing says I'm stuck needs a brain.")
        let countdown = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "minutes left")).firstMatch
        XCTAssertTrue(countdown.exists, "The countdown isn't showing with no brain.")
        snap("I'm stuck with no brain")
    }
    /// A feature's brain that can't answer says why, sends nothing, and offers the other brains set
    /// up, one tap each. It never switches by itself (Michael's decision 2, 22 Dec 2026).
    @MainActor
    func testAFeaturesBrainThatCantAnswerOffersTheOthers() throws {
        try launch(brain: .scripted, script: ["week": ["reply": "A quiet week."]])
        openSettings("ai")
        // A key for Claude under Other keys, with Standard left on this device.
        reach(button(startingWith: "Claude (Anthropic)"))
        type("not-a-real-key", into: app.secureTextFields["API key"].firstMatch)
        reach(app.buttons["Save key"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Saved")).firstMatch.waitForExistence(timeout: 5), "The key was not saved.")
        goBack()

        // The row for Questions, under Advanced, in For each feature.
        reach(app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'For each feature'")).firstMatch)
        let askRow = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Questions,'")).firstMatch
        reach(askRow)
        // By name, with what it is good for.
        reach(button(startingWith: "Claude Sonnet 5.6"))
        goBack()
        XCTAssertTrue(find(askRow))
        XCTAssertTrue(askRow.label.contains("Claude"), "Ask's brain was not set to Claude.")
        snap("Ask set to Claude")

        // Then the key goes, so Claude can't answer.
        reach(button(startingWith: "Claude (Anthropic)"))
        app.buttons["Remove key"].firstMatch.tap()
        goBack()

        open("Ask")
        type("What's on this week?", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "Claude (Anthropic) has no key on this device").waitForExistence(timeout: 10),
                      "Ask doesn't say why Claude couldn't answer.")
        XCTAssertFalse(app.buttons["Don't send"].exists, "A brain with no key asked to send.")
        let other = app.buttons["Ask Apple's on-device AI instead"].firstMatch
        XCTAssertTrue(other.exists, "The brain on this device isn't offered instead.")
        // The keyboard and the question box cover the end of the thread.
        hideKeyboard()
        XCTAssertTrue(findAbove(other), "The brain offered can't be reached.")
        snap("Claude can't answer, the others offered")
        try auditElements(labelled: ["instead"], on: "the brains offered")
        // The footer says what happened, not which brain is chosen: with no key, nothing went.
        XCTAssertTrue(find(text(containing: "Nothing was sent. Claude (Anthropic) didn't answer")),
                      "The footer doesn't say nothing was sent.")
        XCTAssertFalse(text(containing: "api.anthropic.com").exists, "The footer names a host nothing was sent to.")
        XCTAssertFalse(text(containing: "Answered by Claude").exists, "The footer says Claude answered.")
        XCTAssertFalse(app.buttons["Sent log"].exists, "The footer links a send that didn't happen.")
        snap("No key, nothing sent")
        XCTAssertTrue(findAbove(other), "The brain offered can't be reached.")

        other.tap()
        XCTAssertTrue(answer("A quiet week.").waitForExistence(timeout: 10),
                      "The brain tapped didn't answer.")
        // The bubble says which brain answered, in the words VoiceOver reads.
        XCTAssertTrue(answer("A quiet week.").label.contains("by Apple's on-device AI"), "The answer doesn't say which brain gave it.")
        XCTAssertFalse(other.exists, "The brains are still offered after one was tapped.")

        // Ask's choice is still Claude: nothing was switched for it.
        openSettings("ai")
        XCTAssertTrue(find(askRow))
        XCTAssertTrue(askRow.label.contains("Claude"), "Ask's brain was switched without asking.")

        openPrivacy("Sent log")
        XCTAssertTrue(app.staticTexts["Nothing sent"].waitForExistence(timeout: 5), "Something was sent to a brain with no key.")
    }
}
