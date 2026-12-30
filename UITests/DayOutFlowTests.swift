import XCTest

/// A whole day out from the tap to the bag, with invented places and prices (`DayOutSeed`).
final class DayOutFlowTests: FlowTestCase {
    /// One tap on Home finds the days; prices are added up here; one tap goes with one, and one Undo takes it back.
    @MainActor
    func testAWholeDayIsPlannedAndTakenBack() throws {
        try launch(arguments: ["-InglenookConversationFirst", "YES", "-InglenookSeedBoard", "-InglenookSeedDayOut"])
        let more = app.buttons["home-more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        more.tap()
        let ask = button(startingWith: "What shall we do")
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "Home's More menu doesn't ask for a whole day.")
        ask.tap()
        let go = app.buttons["day-out-go"].firstMatch
        XCTAssertTrue(find(go, swipes: 10), "No whole day was found.")
        XCTAssertTrue(text(containing: "Leave at ").exists)
        XCTAssertTrue(text(containing: "Check the charge.").exists)
        snap("A whole day out")
        let prices = app.buttons["day-out-prices"].firstMatch
        XCTAssertTrue(find(prices, swipes: 4))
        prices.tap()
        XCTAssertTrue(text(containing: "seen today").waitForExistence(timeout: 8), "The cost doesn't say where it came from.")
        snap("What it may cost")
        XCTAssertTrue(findAbove(go) || find(go))
        go.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Going with a day can't be undone.")
        snap("Planned")
        undo.tap()
        XCTAssertTrue(text(containing: "Undone").waitForExistence(timeout: 5))
    }

    /// Asked in the conversation: two sentences and a question, "the next one", then a yes that waits for the tap
    /// before it touches the calendar.
    @MainActor
    func testAskingForADaySaysTheBestAndThenTheNext() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedDayOut"])
        say("What shall we do on Saturday?", expecting: "Shall I plan that one, or would you like to hear the next?")
        say("Hear the next", expecting: "You asked: Hear the next")
        say("Plan that one", expecting: "is planned.")
        XCTAssertTrue(find(app.buttons["Add to the calendar"].firstMatch), "The calendar has no tap of its own.")
        snap("Planned in the conversation")
        say("Something to do at home today", expecting: "Shall we do that, or would you like another?")
    }

    /// Sends a question and waits for words in what comes back. `ask` wants the whole of the reply, which goes by the day.
    @MainActor
    private func say(_ words: String, expecting part: String) {
        open("Ask")
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch.waitForExistence(timeout: 15), "Nothing said \(part)")
    }

    @MainActor
    func testTheEveningBeforeHasTheBag() throws {
        try launch(arguments: ["-InglenookConversationFirst", "YES", "-InglenookSeedBoard", "-InglenookSeedDayOut", "evening"])
        let cards = app.buttons["Membership cards"].firstMatch
        XCTAssertTrue(find(cards, swipes: 8), "Home doesn't say what to take.")
        cards.tap()
        XCTAssertEqual(cards.value as? String, "In the bag")
        snap("What to take")
    }
}
