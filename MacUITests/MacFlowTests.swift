import XCTest

/// What a person does in Inglenook on the Mac, start to finish, with a screenshot of each step in
/// the test report. The app starts unlocked with a throwaway key and no disk writes, as on iPhone.
///
/// macOS can't be told beforehand to let the app read Calendars or Reminders, as a simulator can,
/// so these flows stay with what needs no permission: the Go menu, Find, Settings, the connector
/// for AI apps, and Ask. Names are invented (AGENTS.md rule 7).
final class MacFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        app?.terminate()
    }

    // MARK: Flows

    /// Each place opens from the Go menu's shortcuts, Command-1 to Command-4.
    @MainActor
    func testEveryPlaceOpensFromTheGoMenu() throws {
        launch()
        for (index, place) in ["Home", "Calendar", "Family", "Settings"].enumerated() {
            app.typeKey(String(index + 1), modifierFlags: .command)
            // Home's window is named after the day, and has the conversation beside it.
            let opened = place == "Home" ? app.staticTexts["Quick add"].firstMatch : window(titled: place)
            XCTAssertTrue(opened.waitForExistence(timeout: 10), "Command-\(index + 1) didn't open \(place).")
            snap(place)
        }
    }

    /// The connector for AI apps on this Mac starts off (rule 3), and says so. Turning it on is
    /// one switch, and the steps for Claude Desktop are a click away. In a test the connector never
    /// opens its socket, so nothing outside the app can reach the test's data.
    @MainActor
    func testTheConnectorForAIAppsIsOffUntilTurnedOn() throws {
        launch()
        app.typeKey("4", modifierFlags: .command)
        openAI()
        let connector = toggle("Let AI apps on this Mac use Inglenook")
        XCTAssertTrue(connector.waitForExistence(timeout: 10), "Settings, AI has no switch for AI apps on this Mac.")
        XCTAssertEqual(connector.value as? Int, 0, "AI apps on this Mac may use Inglenook before it was turned on.")
        XCTAssertTrue(app.staticTexts["Off"].exists, "Settings, AI doesn't say the connector is off.")
        snap("Connector off")

        connector.click()
        XCTAssertTrue(app.staticTexts["Off"].waitForNonExistence(timeout: 5), "The connector still says Off after turning it on.")
        snap("Connector on")

        app.buttons["Connect Claude Desktop"].firstMatch.click()
        XCTAssertTrue(text(containing: "swift build -c release --product inglenook-mcp").waitForExistence(timeout: 5),
                      "The steps for Claude Desktop don't show how to build the helper.")
        snap("Steps for Claude Desktop")
    }

    /// With no brain, Ask is Quick add: a typed line becomes an event form, read by plain code (rule 12).
    @MainActor
    func testAskWithNoBrainIsQuickAdd() throws {
        launch()
        app.typeKey("1", modifierFlags: .command)
        // A Mac form puts the example beside the field as its label, not inside it.
        XCTAssertTrue(app.staticTexts["Quick add"].waitForExistence(timeout: 10), "Ask without a brain isn't Quick add.")
        XCTAssertTrue(text(containing: "For example: Swimming").exists, "Quick add doesn't show an example.")
        XCTAssertTrue(app.textFields.firstMatch.exists, "Quick add has nowhere to type.")
        snap("Quick add")
    }

    /// The brain answers, and a change it proposes to a source that is off is refused, never
    /// offered for Confirm (rule 4).
    @MainActor
    func testABrainsAnswerAndARefusedChange() throws {
        try launch(script: [
            "swimming": ["reply": "Swimming is at half past five."],
            "remember": ["reply": "I'll keep that.", "actions": [["tool": "memory.save", "arguments": ["text": "Sam swims on Tuesdays"]]]]
        ])
        app.typeKey("1", modifierFlags: .command)
        ask("When is swimming?", expecting: "Swimming is at half past five.")
        snap("Answer in Ask")

        // The brain said "I'll keep that.", which isn't shown: nothing was kept.
        ask("Please remember Sam swims on Tuesdays", expecting: "That change wasn't made. The reason is below.")
        XCTAssertTrue(text(containing: "Not done.").waitForExistence(timeout: 5), "A change to Memory, which is off, wasn't refused.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "A change to Memory was offered while Memory is off.")
        snap("Change refused")
    }

    /// Every line of an answer can be read, as VoiceOver reads it, again and again. A label on the
    /// answer's selectable text once made SwiftUI and AppKit ask each other for it until the app
    /// crashed (13 Dec 2026).
    @MainActor
    func testAnAnswerCanBeReadAloudByVoiceOver() throws {
        try launch(script: ["swimming": ["reply": "Swimming is at half past five on Tuesday."]])
        app.typeKey("1", modifierFlags: .command)
        ask("When is swimming?", expecting: "Swimming is at half past five on Tuesday.")
        // On the Mac the answer's words can come back as its value rather than its label, as in ask().
        let answer = ": Swimming is at half past five on Tuesday."
        for _ in 0..<5 {
            let read = app.staticTexts.allElementsBoundByIndex.contains { element in
                [element.label, element.value as? String ?? ""].contains { $0.hasPrefix("Inglenook answered") && $0.hasSuffix(answer) }
            }
            XCTAssertTrue(read, "VoiceOver can't read the answer.")
        }
        XCTAssertEqual(app.state, .runningForeground, "Inglenook stopped while its answer was read.")
        snap("Answer read by VoiceOver")
    }

    /// Command-F, from any place, opens To do in Family with the cursor in its search field.
    @MainActor
    func testCommandFFindsInToDo() throws {
        launch()
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(window(titled: "Calendar").waitForExistence(timeout: 10))
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(window(titled: "To do").waitForExistence(timeout: 10), "Command-F didn't open To do.")
        // Search shows only once Reminders is on. Turning it on asks macOS for access,
        // which no one can grant on a CI runner, so there To do says Reminders is off and the test stops.
        let off = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "Reminders are off", "Reminders are off")).firstMatch
        if off.waitForExistence(timeout: 3) {
            snap("Find in To do, Reminders off")
            throw XCTSkip("Reminders is off on this Mac, so To do has no search field to put the cursor in.")
        }
        // To do's search is the system's field, in the window's toolbar.
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "To do has no search field.")
        XCTAssertEqual(search.value(forKey: "hasKeyboardFocus") as? Bool, true, "Command-F didn't put the cursor in Search.")
        snap("Find in To do")
    }

    /// Inglenook, Settings (Command-comma) opens the same Settings in its own window.
    @MainActor
    func testSettingsOpensInItsOwnWindow() throws {
        launch()
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.descendants(matching: .any)["settings-ai"].firstMatch.waitForExistence(timeout: 10),
                      "Command-comma didn't open Settings.")
        snap("Settings window")
    }

    /// Home with a seeded conversation: the
    /// overview beside the conversation, saved from Inglenook's own window for the design review.
    @MainActor
    func testTheHomeScreenShowsTheOverviewBesideTheConversation() throws {
        try launch(script: [:], extra: ["-InglenookSeedToday", "-InglenookSeedToDo",
                                        "-InglenookSeedAskThread"])
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForExistence(timeout: 15),
                      "The seeded change's Confirm isn't in the conversation.")
        snap("Home, conversation first")
    }

    // MARK: Helpers

    /// Settings, AI, with its foot in view: the switch for AI apps is below the brains.
    @MainActor
    private func openAI() {
        let row = app.descendants(matching: .any)["settings-ai"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Settings has no AI.")
        row.click()
        let connector = toggle("Let AI apps on this Mac use Inglenook")
        for _ in 0..<10 where !(connector.waitForExistence(timeout: 1) && connector.isHittable) {
            app.windows.firstMatch.scroll(byDeltaX: 0, deltaY: -400)
        }
    }

    @MainActor
    private func launch() {
        try? launch(script: [:])
    }

    /// - Parameter script: as in the iPhone flows: words to look for in a question, each with the
    ///   JSON reply the stand-in brain gives. With no script, there is no brain.
    @MainActor
    private func launch(script: [String: [String: Any]], extra: [String] = []) throws {
        app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode"] + extra
        app.launchEnvironment["InglenookUITestBrain"] = script.isEmpty ? "none" : "scripted"
        if !script.isEmpty {
            let replies = try script.mapValues { reply in
                String(decoding: try JSONSerialization.data(withJSONObject: reply), as: UTF8.self)
            }
            app.launchEnvironment["InglenookUITestBrainScript"] =
                String(decoding: try JSONSerialization.data(withJSONObject: replies), as: UTF8.self)
        }
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20), "Inglenook opened no window.")
    }

    @MainActor
    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func window(titled title: String) -> XCUIElement {
        // A window may carry a subtitle, such as the week's name, which macOS may read out as part of the
        // title, so a title that starts with the place's name counts too.
        app.windows.matching(NSPredicate(format: "title == %@ OR title BEGINSWITH %@", title, title + " ")).firstMatch
    }

    @MainActor
    private func text(containing words: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", words, words)).firstMatch
    }

    /// A Form's toggle is a switch or a checkbox, depending on the macOS version.
    @MainActor
    private func toggle(_ label: String) -> XCUIElement {
        let checkbox = app.checkBoxes[label].firstMatch
        return checkbox.exists ? checkbox : app.switches[label].firstMatch
    }

    @MainActor
    private func ask(_ question: String, expecting reply: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue IN %@", ["What's on this week?", "Reply"])).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Ask has no question box.", file: file, line: line)
        field.click()
        field.typeText(question)
        app.buttons["Send"].firstMatch.click()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(
            format: "(label BEGINSWITH %@ AND label ENDSWITH %@) OR (value BEGINSWITH %@ AND value ENDSWITH %@)",
            "Inglenook answered", ": \(reply)", "Inglenook answered", ": \(reply)"))
            .firstMatch.waitForExistence(timeout: 15), "Ask did not answer \u{201C}\(reply)\u{201D}.", file: file, line: line)
    }
}
