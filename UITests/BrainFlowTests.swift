import XCTest

/// Flows where a brain answers and proposes changes. A scripted stand-in takes the place of Apple's
/// on-device model, so the answer is the same every time; everything after the answer is the app's
/// own code. These check the promise in AGENTS.md rule 4: the brain proposes, Inglenook decides.
final class BrainFlowTests: FlowTestCase {
    /// An event the brain proposes is not in the calendar until Confirm is tapped.
    @MainActor
    func testAProposedEventWaitsForConfirm() throws {
        let title = unique("Swimming")
        try launch(brain: .scripted, script: [
            "swimming": ["reply": "I can add that for you.",
                         "actions": [["tool": "calendar.create",
                                      "arguments": ["title": title, "start": tomorrow(at: 10), "end": tomorrow(at: 11)]]]]
        ])
        turnOn("Calendars")

        ask("Add swimming tomorrow at 10", expecting: "I can add that for you.")
        XCTAssertTrue(text(containing: "Answered on this device").exists, "Ask doesn't say where the answer came from.")
        XCTAssertTrue(text(containing: "Add event: \(title)").waitForExistence(timeout: 5), "The proposal is not under the answer.")
        XCTAssertTrue(text(containing: "Waiting for you, Add event: \(title)").exists,
                      "The card under the answer doesn't say it is waiting.")
        snap("Proposal waiting in Ask")
        try auditElements(labelled: [title, "Confirm", "Skip"], on: "the card in Ask")

        open("Today")
        XCTAssertTrue(app.staticTexts["Waiting for you"].waitForExistence(timeout: 5), "Today doesn't show what is waiting.")
        XCTAssertFalse(eventRow(title).exists, "The event was added before Confirm.")
        // Confirm and Skip side by side at the same width, Confirm first.
        let confirmButton = app.buttons["Confirm"].firstMatch, skipButton = app.buttons["Skip"].firstMatch
        XCTAssertLessThan(confirmButton.frame.minX, skipButton.frame.minX, "Confirm is not on the left.")
        XCTAssertEqual(confirmButton.frame.width, skipButton.frame.width, accuracy: 1, "Confirm and Skip differ in width.")
        snap("Proposal waiting on Today")
        try auditElements(labelled: [title, "Confirm", "Skip"], on: "Today's Waiting for you")

        app.buttons["Confirm"].firstMatch.tap()
        XCTAssertTrue(dismissAlert("Done").contains(title), "Confirm didn't say what it added.")
        XCTAssertTrue(find(eventRow(title)), "The confirmed event is not on Today.")
        XCTAssertFalse(app.staticTexts["Waiting for you"].exists, "The proposal is still waiting after Confirm.")
        snap("Confirmed event on Today")

        deleteEvent(title)
    }

    /// Skip drops a proposal: nothing is added and nothing is left waiting.
    @MainActor
    func testSkipDropsAProposal() throws {
        let title = unique("Choir")
        try launch(brain: .scripted, script: [
            "choir": ["reply": "Shall I add it?",
                      "actions": [["tool": "calendar.create",
                                   "arguments": ["title": title, "start": tomorrow(at: 18), "end": tomorrow(at: 19)]]]]
        ])
        turnOn("Calendars")

        ask("Add choir tomorrow at 6", expecting: "Shall I add it?")
        let skip = app.buttons["Skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "The proposal has no Skip.")
        skip.tap()
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForNonExistence(timeout: 5), "The proposal is still there after Skip.")
        snap("Skipped in Ask")

        open("Today")
        XCTAssertFalse(app.staticTexts["Waiting for you"].exists, "A skipped proposal is still waiting on Today.")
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

        ask("Add cinema tomorrow at 7", expecting: "Adding it now.")
        XCTAssertTrue(text(containing: "Not allowed:").waitForExistence(timeout: 5), "The refused change isn't shown as not allowed.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "A change was offered while Calendars are read only.")
        snap("Change refused at Read only")

        open("Today")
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

        ask("Please cancel it", expecting: "I can delete it.")
        XCTAssertTrue(app.staticTexts["You: What's on this week?"].exists, "The follow-up lost the earlier question.")
        XCTAssertTrue(find(text(containing: "Delete event: \(title)")), "The delete doesn't name the event.")
        snap("Delete waiting in Ask")
        open("Today")
        XCTAssertTrue(find(eventRow(title)), "The event went before Confirm.")

        open("Ask")
        reach(app.buttons["Confirm"].firstMatch)
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForNonExistence(timeout: 5))
        snap("Delete confirmed")
        open("Today")
        XCTAssertTrue(eventRow(title).waitForNonExistence(timeout: 5), "The event is still on Today after the delete was confirmed.")
    }

    /// Allow and tell me: the change is made straight away, shown with Undo, and logged. Undo takes it back.
    @MainActor
    func testAllowAndTellMakesTheChangeThenUndoes() throws {
        let title = unique("Buy stamps")
        try launch(brain: .scripted, script: [
            "remind": ["reply": "Done.", "actions": [["tool": "reminders.create", "arguments": ["title": title]]]]
        ])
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
        openSettings()
        reach(app.buttons["Done without asking"].firstMatch)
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

        openSettings()
        reach(app.buttons["What Inglenook knows"].firstMatch)
        XCTAssertTrue(app.staticTexts[fact].waitForExistence(timeout: 5), "The fact is not in What Inglenook knows.")
        XCTAssertTrue(text(containing: "Learned from a question in Ask").exists, "The fact doesn't say where it was learned.")
        snap("Fact listed as the brain's")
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

        openSettings()
        reach(app.buttons["What Inglenook knows"].firstMatch)
        XCTAssertTrue(find(text(containing: "Robin, likes: museums")), "The learned like is not in What Inglenook knows.")
        XCTAssertTrue(text(containing: "Learned from a question in Ask").exists, "The like doesn't say where it was learned.")
        snap("Profile change listed as the brain's")
    }

    /// A skill the brain proposes does nothing until it is approved in Settings (rule 5: skills are data).
    @MainActor
    func testAProposedSkillWaitsForApproval() throws {
        try launch(brain: .scripted, script: [
            "every sunday": ["reply": "I've proposed a routine for that.",
                             "skills": [["name": "Sunday plan", "instruction": "Summarise the week ahead."]]]
        ])
        ask("Every Sunday, tell me the week ahead", expecting: "I've proposed a routine for that.")
        XCTAssertTrue(text(containing: "1 new skill proposed").waitForExistence(timeout: 5), "Ask doesn't say a skill was proposed.")
        snap("Skill proposed in Ask")

        openSettings()
        XCTAssertTrue(button(startingWith: "Skills").label.contains("1 waiting for approval"),
                      "Settings doesn't say a skill is waiting.")
        reach(button(startingWith: "Skills"))
        XCTAssertTrue(app.staticTexts["Sunday plan"].waitForExistence(timeout: 5), "The proposed skill is not listed.")
        snap("Skill waiting for approval")
        reach(app.buttons["Approve"].firstMatch)
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 5), "The skill is not running after Approve.")
        snap("Skill approved")
    }
}
