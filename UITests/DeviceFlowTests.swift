import XCTest

/// Flows that reach other parts of the device: Tidy on the calendar, Photos, Shortcuts, and voice.
/// Each one checks that nothing is deleted, moved or opened without the person's own tap.
final class DeviceFlowTests: FlowTestCase {
    /// CI adds the photos `scripts/make-test-photos.swift` makes to the simulator before the tests,
    /// and says so here (`TEST_RUNNER_INGLENOOK_SEEDED_PHOTOS`): an old screenshot, and two photos
    /// taken today. On a simulator without them, the Photos flows still run, and check what the
    /// library they find allows. The simulator can't run Vision's feature prints, so near-duplicates
    /// and blurry shots are left to a phone.
    private var seededPhotos: Bool {
        ProcessInfo.processInfo.environment["INGLENOOK_SEEDED_PHOTOS"] == "1"
    }

    // MARK: Tidy

    /// Tidy finds a duplicate event. At Read only it can't delete it. At Read and write, the
    /// delete asks first, and leaves one copy.
    @MainActor
    func testTidyFindsADuplicateAndDeletesTheExtraAfterAsking() throws {
        let title = unique("Piano lesson")
        try launch()
        turnOn("Calendars")
        // Both start at the next full hour, so they are the same event twice, unless added either side of it.
        waitClearOfTheHour()
        addEvent(title)
        addEvent(title)
        // A row Inglenook may change is a button, as in eventRow(); count both kinds, once the first shows.
        let copies = app.descendants(matching: .any).matching(NSPredicate(
            format: "(elementType == %lu OR elementType == %lu) AND label CONTAINS %@ AND NOT label CONTAINS ' overlaps '",
            XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.staticText.rawValue, ", \(title)"))
        XCTAssertTrue(find(copies.firstMatch), "Calendar doesn't show the event.")
        // The same event twice is shown once (SameEvent), and its own screen says where the extra is.
        XCTAssertEqual(copies.count, 1, "Calendar shows the same event twice.")
        copies.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "A tap on the row didn't open the event.")
        XCTAssertTrue(find(text(containing: " twice, so Inglenook shows it once")),
                      "The event doesn't say it is in its calendar twice.")
        XCTAssertTrue(text(containing: "use Tidy").exists, "The event doesn't say how to remove the extra.")
        app.buttons["Close"].firstMatch.tap()

        openConnection("Calendars")
        choose("Read only", for: "Inglenook may")
        reach(app.buttons["Tidy calendars and lists"].firstMatch)
        let duplicate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(find(duplicate, swipes: 8), "Tidy doesn't list the duplicate.")
        tick(duplicate)
        let delete = app.buttons["Delete 1 event"].firstMatch
        XCTAssertTrue(find(delete), "Choosing the duplicate didn't change the Delete button.")
        XCTAssertFalse(delete.isEnabled, "Tidy may delete while Calendars are read only.")
        XCTAssertTrue(find(text(containing: "To delete, set Calendars or Reminders to Read and write")),
                      "Tidy doesn't say why it can't delete.")
        snap("Tidy at Read only")

        goBack()
        // Back from Tidy the page is still scrolled to Tidy, at its foot, below the choice.
        XCTAssertTrue(findAbove(button(startingWith: "Inglenook may")), "Calendars has no choice of what Inglenook may do.")
        choose("Read and write", for: "Inglenook may")
        reach(app.buttons["Tidy calendars and lists"].firstMatch)
        XCTAssertTrue(find(duplicate, swipes: 8), "Tidy doesn't list the duplicate.")
        tick(duplicate)
        let formButton = delete.frame
        reach(delete)
        XCTAssertTrue(text(containing: "Inglenook can't bring them back").waitForExistence(timeout: 5),
                      "The delete didn't ask first.")
        snap("Tidy asks before deleting")
        // The question's button has the same words as the Form's, so it is the one somewhere else.
        // A tap outside the question would only put it away.
        let deletes = app.buttons.matching(NSPredicate(format: "label == %@", "Delete 1 event"))
        let inQuestion = deletes.allElementsBoundByIndex.first { $0.frame != formButton && $0.isHittable }
        XCTAssertNotNil(inQuestion, "The question has no Delete button.")
        inQuestion?.tap()
        XCTAssertTrue(duplicate.waitForNonExistence(timeout: 10), "The duplicate is still listed after Delete.")
        snap("Tidy after deleting")

        open("Today")
        XCTAssertTrue(find(eventRow(title)), "Tidy deleted both copies.")
        XCTAssertEqual(copies.count, 1, "Calendar shows the event more than once.")
        // One left: its own screen no longer speaks of copies.
        eventRow(title).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "A tap on the row didn't open the event.")
        XCTAssertFalse(text(containing: " twice, so Inglenook shows it once").exists, "Tidy left both copies.")
        app.buttons["Close"].firstMatch.tap()
        deleteEvent(title)
    }

    // MARK: Photos

    /// Clean up looks through the photos on this device and moves nothing until a photo is chosen,
    /// and then only once Photos has asked. Here the answer is Don't Allow, so nothing moves.
    @MainActor
    func testCleanUpMovesNothingWithoutAChoiceAndPhotosAsks() throws {
        try launch()
        turnOn("Photos")
        reach(app.buttons["Clean up photos"].firstMatch)
        XCTAssertTrue(text(containing: "Looking through your photos").waitForNonExistence(timeout: 60), "Clean up didn't finish looking.")
        XCTAssertTrue(text(containing: "Looking for near-duplicates").waitForNonExistence(timeout: 180),
                      "Clean up didn't finish looking for near-duplicates.")
        snap("Clean up, looked through")

        // The screenshots' header is the list's first section. Checked before scrolling down to Move:
        // since the rows show photos (#122) they are tall, and by the Move button the header has
        // scrolled out of the list and no longer exists (run on main after #132).
        if seededPhotos {
            XCTAssertTrue(find(text(containing: "Screenshots older than 30 days: ")), "Clean up didn't find the old screenshot.")
        }

        let move = button(startingWith: "Move ")
        XCTAssertTrue(find(move), "Clean up has no Move button.")
        XCTAssertFalse(move.isEnabled, "Clean up offers to move photos nobody chose.")
        // Back up to the first section, which Move's scroll has left behind.
        let chooseAll = app.buttons["Select all"].firstMatch
        guard findAbove(chooseAll) else {
            XCTAssertTrue(findAbove(text(containing: "Nothing to clean up")), "Clean up shows neither findings nor Nothing to clean up.")
            return
        }
        chooseAll.tap()
        XCTAssertTrue(find(move), "Clean up has no Move button after choosing.")
        XCTAssertTrue(move.isEnabled, "Choosing photos didn't let them be moved.")
        let label = move.label
        snap("Photos chosen")
        reach(move)
        // Photos asks, not Inglenook. Don't Allow leaves every photo where it was.
        XCTAssertTrue(answerSystemAlert("Don't Allow"), "Photos didn't ask before moving.")
        XCTAssertTrue(app.buttons[label].firstMatch.waitForExistence(timeout: 10), "A photo moved although Photos was told no.")
        snap("Nothing moved after Don't Allow")
    }

    /// At Read only, Clean up still looks, but says why it can't move anything.
    @MainActor
    func testCleanUpAtReadOnlyCannotMove() throws {
        try launch()
        turnOn("Photos", to: "Read only")
        reach(app.buttons["Clean up photos"].firstMatch)
        XCTAssertTrue(text(containing: "Looking through your photos").waitForNonExistence(timeout: 60), "Clean up didn't finish looking.")
        XCTAssertTrue(find(text(containing: "Set Photos to Read and write to move photos.")),
                      "Clean up doesn't say why it can't move photos.")
        let chooseAll = app.buttons["Select all"].firstMatch
        if chooseAll.exists {
            reach(chooseAll)
            XCTAssertFalse(button(startingWith: "Move ").isEnabled, "Clean up may move photos at Read only.")
        }
        snap("Clean up at Read only")
    }

    /// Find reads a typed line and shows what it understood with what it found.
    @MainActor
    func testFindPhotosTakenToday() throws {
        try launch()
        turnOn("Photos", to: "Read only")
        reach(app.buttons["Find photos"].firstMatch)
        // The field shows only its example, so it is found by that.
        type("today", into: app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "Screenshots")).firstMatch)
        app.buttons["Find"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Stop"].firstMatch.waitForNonExistence(timeout: 60), "Find didn't finish.")
        let header = text(containing: "Today: ")
        XCTAssertTrue(header.waitForExistence(timeout: 5), "Find doesn't say what it looked for.")
        if seededPhotos {
            XCTAssertFalse(app.staticTexts["No photos found."].exists, "Find didn't find the photos added today.")
        }
        snap("Photos taken today")
    }

    // MARK: Shortcuts

    /// Inglenook opens only a Shortcut on the person's list, only after Confirm, and a run can't
    /// be set to happen without asking (rule 4: running a Shortcut leaves the house).
    @MainActor
    func testAShortcutRunsOnlyFromTheListAfterConfirm() throws {
        let name = "Kettle on"
        try launch(brain: .scripted, script: [
            "kettle": ["reply": "I can run that.", "actions": [["tool": "shortcuts.run", "arguments": ["name": name]]]],
            "lights": ["reply": "Turning them off.", "actions": [["tool": "shortcuts.run", "arguments": ["name": "Lights off"]]]]
        ])
        turnOn("Shortcuts", to: "On")
        reach(button(startingWith: "Run one of your Shortcuts"))
        XCTAssertTrue(app.buttons["Never"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Allow and tell me"].exists, "Running a Shortcut may be set to happen without asking.")
        app.buttons["Ask each time"].firstMatch.tap()

        let field = app.textFields["Name, as in the Shortcuts app"].firstMatch
        XCTAssertTrue(find(field), "Shortcuts has no field for a name.")
        type(name, into: field)
        XCTAssertTrue(app.buttons["Add Shortcut"].firstMatch.isEnabled, "Add Shortcut is off with a name typed.")
        // Return adds it, as Add Shortcut does, and puts the keyboard away.
        let isTyped = NSPredicate(format: "value == %@", name)
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: isTyped, object: field)], timeout: 10)
        // Read once more: on a busy Mac one look can take 4 seconds, so the wait can end with the name there.
        let typed = field.value as? String
        XCTAssertEqual(typed, name, "The name isn't in the field as typed.")
        field.typeText("\n")
        let listed = app.staticTexts[name].firstMatch
        // A busy Mac can lose a key pressed on its own. Pressed again only while the name is still waiting in the field.
        if !listed.waitForExistence(timeout: 5), field.value as? String == name { field.typeText("\n") }
        // The list is lazy, so a row scrolled out of view isn't there to find: look up and down for it. The field and
        // the keyboard are read first, since looking moves both.
        let left = field.value ?? "nothing"
        let keyboardWent = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
        XCTAssertTrue(listed.waitForExistence(timeout: 5) || findAbove(listed, swipes: 2) || find(listed),
                      "The Shortcut isn't on the list. In the field: \(left). Keyboard gone: \(keyboardWent)")
        XCTAssertTrue(keyboardWent, "The keyboard stayed up after Return.")
        snap("Shortcut on the list")

        // The brain said "Turning them off.", which isn't shown: nothing was run.
        ask("Turn the lights off", expecting: "That change wasn't made. The reason is below.")
        XCTAssertTrue(text(containing: "Not done:").waitForExistence(timeout: 5), "A Shortcut not on the list wasn't refused.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "A Shortcut not on the list was offered.")
        snap("Shortcut not on the list refused")

        ask("Put the kettle on", expecting: "I can run that.")
        XCTAssertTrue(find(text(containing: "Run the Shortcut \u{201C}\(name)\u{201D}")), "The run doesn't name the Shortcut.")
        snap("Shortcut waiting for Confirm")
        let shortcutsApp = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        XCTAssertNotEqual(shortcutsApp.state, .runningForeground, "Shortcuts opened before Confirm.")
        reach(app.buttons["Confirm"].firstMatch)
        XCTAssertTrue(shortcutsApp.wait(for: .runningForeground, timeout: 15), "Confirm didn't open Shortcuts.")
        snap("Shortcuts opened after Confirm")
        app.activate()
    }

    // MARK: Voice

    /// Look and voice, Reading voice: answers can be read aloud, in the voice chosen, and a sample plays.
    @MainActor
    func testVoiceSettingsReadAnswersAloud() throws {
        try launch(brain: .scripted, script: ["swimming": ["reply": "Swimming is at half past five."]])
        openPage("voice", typing: "voice")
        switchOn("Read answers aloud")
        reach(button(startingWith: "Voice"))
        let best = button(startingWith: "Best on this device")
        XCTAssertTrue(best.waitForExistence(timeout: 5), "The voice picker doesn't offer the best voice.")
        snap("Voices on this device")
        best.tap()
        reach(app.buttons["Play sample"].firstMatch)
        snap("Voice settings")

        ask("When is swimming?", expecting: "Swimming is at half past five.")
        // A simulator with no voice installed finishes at once, so the Stop button may come and go.
        _ = app.buttons["Stop reading aloud"].waitForExistence(timeout: 5)
        snap("Answer read aloud")
    }

    /// With microphone access refused, the mic in Ask says how to turn it on, and nothing is heard.
    @MainActor
    func testTheMicSaysHowToAllowItWhenRefused() throws {
        try launch(brain: .scripted, resetting: [.microphone])
        open("Ask")
        let mic = app.buttons["Dictate"].firstMatch
        XCTAssertTrue(mic.waitForExistence(timeout: 5), "Ask has no mic button.")
        mic.tap()
        XCTAssertTrue(answerSystemAlert("Don't Allow"), "iOS didn't ask for the microphone.")
        let alert = app.alerts["Can't listen"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "Ask didn't say it can't listen.")
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Microphone access is off")).firstMatch.exists,
                      "Ask doesn't say how to turn the microphone on.")
        snap("Mic refused")
        alert.buttons["OK"].tap()
        XCTAssertTrue(mic.waitForExistence(timeout: 5), "The mic button didn't come back after OK.")
    }

    // MARK: Helpers

    /// Selects a row that is selected by a tap, as Tidy's are.
    @MainActor
    private func tick(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        row.tap()
        XCTAssertTrue(row.isSelected, "\(row) wasn't selected.", file: file, line: line)
    }

    /// Taps a button on an alert iOS shows for the app, such as a permission or Photos' own
    /// question. They can come up in the app or in SpringBoard.
    @MainActor
    private func answerSystemAlert(_ choice: String) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // iOS writes "Don’t Allow" with a curly apostrophe.
        let labels = [choice, choice.replacingOccurrences(of: "'", with: "\u{2019}")]
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            for place in [springboard, app!] {
                let button = place.alerts.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
                if button.exists {
                    button.tap()
                    return true
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }
}
