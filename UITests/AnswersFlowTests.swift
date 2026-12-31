import XCTest

/// Answers that help (30 Dec 2026): a web search says what it found, the badge opens what was sent, a request
/// about a collection goes to the collection, and the weather is looked up for the town that was named. Claude
/// is on an invented key and nothing goes: `AppModel.seededWithWebSearch`.
extension FlowTests {
    @MainActor
    private func say(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    func testAWebSearchSaysWhatItFoundAndTheBadgeSaysWhatWasSent() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedWebSearch"])
        open("Ask")
        say("Search the web for wellies size 12")
        // No on-device model in a test, so the check can't finish and it asks first.
        let anyway = app.buttons["Search anyway"].firstMatch
        XCTAssertTrue(anyway.waitForExistence(timeout: 10), "It searched without its check, or not at all.")
        hideKeyboard()
        reach(anyway)
        XCTAssertTrue(answer("I saw a price of £12.00 at Argos.").waitForExistence(timeout: 10), "The answer doesn't say what was found.")
        XCTAssertFalse(text(containing: "links are on").exists, "It tells someone reading that the links are on screen.")
        XCTAssertFalse(text(containing: "Searched for").exists, "What was searched for is still under the answer.")
        snap("What a search found")

        let badge = app.buttons.matching(identifier: "what-was-sent").matching(NSPredicate(format: "label CONTAINS 'api.anthropic.com'")).firstMatch
        XCTAssertTrue(findAbove(badge) || find(badge), "The answer has no badge.")
        badge.tap()
        XCTAssertTrue(app.staticTexts["\u{201C}wellies size 12\u{201D}"].waitForExistence(timeout: 5), "It doesn't show the words that went.")
        // The sheet opens over half the screen, with this under what went.
        openFully("What was sent")
        XCTAssertTrue(find(app.buttons["Sent log"].firstMatch), "There is no way to the Sent log.")
        snap("What was sent, for a search")
        try auditElements(labelled: ["Claude searched the web", "Sent log"], on: "What was sent")
        XCTAssertTrue(app.navigationBars["What was sent"].exists, "What was sent closed by itself.")
        app.buttons["Close"].firstMatch.tap()

        say("Just do it")
        XCTAssertTrue(answer("Shall I search again for \u{201C}wellies size 12\u{201D}?").waitForExistence(timeout: 10),
                      "A follow-up lost what it was about.")
    }

    /// The shield takes a town for somebody's name ("-InglenookSeedPlaceAsName"). Said to be a place, once, the
    /// search is checked again and goes, and the next one doesn't ask.
    @MainActor
    func testAPlaceTakenForANameCanBeMarkedOnce() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedWebSearch", "-InglenookSeedPlaceAsName"])
        open("Ask")
        say("Search the web for things to do in Sampleton")
        let place = app.buttons["Sampleton is a place"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 10), "A place that was held back can't be marked.")
        XCTAssertFalse(app.buttons["Search anyway"].exists, "It offered to send what it held back.")
        hideKeyboard()
        snap("A place taken for a name")
        try auditElements(labelled: ["Sampleton is a place", "Change the words"], on: "a search held back")
        reach(place)
        XCTAssertTrue(answer("I saw a price of £12.00 at Argos.").waitForExistence(timeout: 10), "It wasn't checked again and sent.")
        XCTAssertFalse(place.exists, "The button is still there once it is answered.")

        say("Search the web for places to eat in Sampleton")
        XCTAssertFalse(app.buttons["Sampleton is a place"].firstMatch.waitForExistence(timeout: 4), "It asked about the same word twice.")
    }

    @MainActor
    func testAskingForACollectionsPicturesIsNotAWebSearch() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedExtras", "-InglenookSeedWebSearch"])
        open("Ask")
        say("Can you get the product images for Percy's train set??")
        let way = app.buttons["conversation-open-collection"].firstMatch
        XCTAssertTrue(way.waitForExistence(timeout: 10), "There is no way to the collection.")
        XCTAssertFalse(app.buttons["Search anyway"].exists, "It went to web search.")
        snap("Pictures for a collection")
        say("I don't mind where you get them from just get the images")
        XCTAssertFalse(app.buttons["Search anyway"].waitForExistence(timeout: 3), "The follow-up went to web search.")
        say("Now build out the rest of the catalogue")
        let fix = app.buttons["conversation-fix-collection"].firstMatch
        XCTAssertTrue(fix.waitForExistence(timeout: 10), "Fix isn't offered.")
        XCTAssertTrue(fix.label.contains("Train set"))
        XCTAssertFalse(text(containing: "collections.build").exists, "An instruction for the brain shows.")
        snap("Fix, from the conversation")
        try auditElements(labelled: ["Train set"], on: "a collection in the conversation")
        reach(way)
        XCTAssertTrue(app.descendants(matching: .any)["collection-progress"].firstMatch.waitForExistence(timeout: 10), "The collection didn't open.")
    }

    @MainActor
    func testTheWeatherIsForTheTownNamedAndANameOffersHome() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedWebSearch"])
        open("Ask")
        // Home's own town, by name.
        say("What's the weather in Sampleton today?")
        XCTAssertTrue(text(containing: "in Sampleton now").waitForExistence(timeout: 10), "Home's town wasn't looked up by name.")
        say("What's the weather for Sam's party?")
        let home = app.buttons["The weather at home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Home isn't offered when the place is held back.")
        XCTAssertFalse(app.buttons["Search anyway"].exists, "It went to web search without its place.")
        snap("A name isn't looked up as a place")
        reach(home)
        XCTAssertTrue(app.staticTexts["You asked: The weather at home"].waitForExistence(timeout: 10), "The button didn't ask about home.")
    }
}
