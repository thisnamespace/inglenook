import XCTest

/// How we get there (30 Dec 2026), said in the conversation and typed in Settings. The brain is scripted with nothing for
/// it, so an answer can only have come from Inglenook's own code. TfL and National Rail are never asked: `WaysSeed` answers.
extension FlowTests {
    @MainActor
    private func say(way words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    func testAWayIsSaidOnceAndThenAskedAbout() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedWays"])
        open("Ask")
        say(way: "I take the Northern line to Moorgate, then walk")
        XCTAssertTrue(answer("Which place or event is that for?").waitForExistence(timeout: 10), "It didn't ask where that is for.")
        say(way: "Orchestra")
        XCTAssertTrue(answer("Kept for Orchestra: Northern line to Moorgate, then walk.").waitForExistence(timeout: 10), "The way wasn't kept.")
        snap("A way, kept")
        say(way: "Any problems getting to orchestra?")
        XCTAssertTrue(answer("The Northern line has severe delays.").waitForExistence(timeout: 10), "The line wasn't looked at.")
        XCTAssertTrue(text(containing: "Powered by TfL Open Data").waitForExistence(timeout: 5), "TfL isn't credited.")
        snap("A problem, when asked")
        say(way: "How's the Victoria line?")
        XCTAssertTrue(answer("The Victoria line has a good service.").waitForExistence(timeout: 10), "A good service wasn't said when asked.")
    }

    @MainActor
    func testAWayIsTypedAndDeletedInSettings() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "ways"])
        reach(app.buttons["ways-add"].firstMatch)
        func field(_ id: String) -> XCUIElement { app.textFields[id].firstMatch.exists ? app.textFields[id].firstMatch : app.textViews[id].firstMatch }
        XCTAssertTrue(app.buttons["way-save"].firstMatch.waitForExistence(timeout: 5), "The form didn't open.")
        type("Swimming", into: field("way-name"))
        type("the 43 bus, then walk", into: field("way-words"))
        XCTAssertTrue(text(containing: "43 bus").waitForExistence(timeout: 5), "The steps weren't read.")
        snap("A new way, typed")
        app.buttons["way-save"].firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "43 bus, then walk")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The way isn't on the list.")
        row.tap()
        reach(app.buttons["Delete this way"].firstMatch)
        XCTAssertTrue(app.buttons["ways-add"].firstMatch.waitForExistence(timeout: 5), "Delete didn't go back to the list.")
        XCTAssertFalse(row.exists, "The way is still there.")
    }
}
