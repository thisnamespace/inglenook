import XCTest

/// Stories (30 Dec 2026), said in the conversation, gathered, played and left behind. The brain is scripted with nothing
/// for these, so an answer can only have come from Inglenook's own code.
extension FlowTests {
    @MainActor
    private func tell(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    private func rowSaying(_ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    @MainActor
    func testAMomentIsSaidFoundAndTakenBack() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedStories"])
        open("Ask")
        tell("Add to Ottilie's story: she waved at the bus today")
        XCTAssertTrue(text(containing: "Added to Ottilie's story").waitForExistence(timeout: 10), "It wasn't added.")
        XCTAssertFalse(app.buttons["Search the web"].exists, "It offered to send it to the web.")
        snap("A moment, said")
        reach(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(app.staticTexts["Taken out"].waitForExistence(timeout: 5), "Undo didn't take it out.")

        tell("What did Gran say about the sea?")
        XCTAssertTrue(text(containing: "The sea was much colder in my day").waitForExistence(timeout: 10), "It wasn't found.")
        tell("Don't bring that up again")
        XCTAssertTrue(text(containing: "I won't bring that up again").waitForExistence(timeout: 10), "It wasn't put away.")
        tell("Add to Ella's story: she ran a marathon")
        XCTAssertTrue(text(containing: "needs their own yes").waitForExistence(timeout: 10), "It began one about another grown-up.")
    }

    @MainActor
    func testAChapterIsKeptAndTakenBack() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedStories", "-InglenookOpenSettings", "story"])
        reach(app.buttons["story-keep"].firstMatch)
        XCTAssertTrue(findAbove(app.buttons["Undo"].firstMatch), "Keeping a chapter offers no way back.")
        snap("A chapter kept")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(find(app.buttons["story-keep"].firstMatch), "It isn't offered again after Undo.")
    }

    @MainActor
    func testAStoryIsPlayedAndStopped() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedStories", "-InglenookOpenSettings", "story"])
        reach(app.buttons["story-play"].firstMatch)
        let button = app.buttons["story-stop"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "There is no way to stop it.")
        snap("A story, played")
        if button.label == "Stop" { button.tap() }
        XCTAssertTrue(app.buttons["Play"].firstMatch.waitForExistence(timeout: 5), "Stop didn't stop it.")
        XCTAssertFalse(text(containing: "Cried at the seagulls").exists, "It played one that was not to be brought up.")
    }

    /// Nothing is made or saved until the warning has been answered.
    @MainActor
    func testSavingAStoryWarnsFirst() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedStories", "-InglenookOpenSettings", "savestory"])
        reach(app.buttons["story-save-page"].firstMatch)
        XCTAssertTrue(app.staticTexts["This leaves Inglenook's lock"].waitForExistence(timeout: 5), "It didn't warn.")
        snap("Before a story leaves")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertFalse(app.staticTexts["Making it"].exists, "Cancel made it anyway.")
    }

    @MainActor
    func testAStoryLeftBehindIsAskedAbout() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedStories", "-InglenookSeedLeftBehind", "-InglenookOpenSettings", "stories"])
        XCTAssertTrue(find(text(containing: "isn't in People now")), "It doesn't ask.")
        snap("A story left behind")
        reach(app.buttons["Keep it as it is"].firstMatch)
        XCTAssertTrue(text(containing: "isn't in People now").waitForNonExistence(timeout: 5), "It asked again.")
        XCTAssertTrue(find(rowSaying("Ottilie's story")), "The story has gone.")
    }
}
