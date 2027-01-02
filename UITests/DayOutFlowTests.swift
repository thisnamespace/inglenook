import XCTest

/// A whole day out from the tap to the bag, with invented places and prices (`DayOutSeed`).
final class DayOutFlowTests: FlowTestCase {
    /// One tap in Days out finds the days; prices are added up here; one tap goes with one, and one Undo takes it back.
    @MainActor
    func testAWholeDayIsPlannedAndTakenBack() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedDayOut", "-InglenookOpenSettings", "daysout"])
        let ask = button(startingWith: "Find ideas")
        XCTAssertTrue(find(ask, swipes: 6), "Days out has nothing to find a day with.")
        ask.tap()
        let go = app.buttons["day-out-go"].firstMatch
        XCTAssertTrue(find(go, swipes: 10), "No whole day was found.")
        XCTAssertTrue(text(containing: "Leave at ").exists)
        XCTAssertTrue(text(containing: "Check the charge.").exists)
        snap("A whole day out")
        let prices = app.buttons["day-out-prices"].firstMatch
        XCTAssertTrue(find(prices, swipes: 4))
        prices.tap()
        // The button goes as the prices come. They are on the day's own card, over it, which a short screen has scrolled past.
        XCTAssertTrue(prices.waitForNonExistence(timeout: 8), "Checking the prices found nothing.")
        XCTAssertTrue(findAbove(text(containing: "seen today"), swipes: 3), "The cost doesn't say where it came from.")
        snap("What it may cost")
        XCTAssertTrue(findAbove(go) || find(go))
        go.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Going with a day can't be undone.")
        snap("Planned")
        undo.tap()
        XCTAssertTrue(text(containing: "Undone").waitForExistence(timeout: 5))
    }

    /// One left half-way waits at the top of Days out, and Carry on opens its places without asking anything.
    @MainActor
    func testPicksUpADayOut() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedDayOut", "draft", "-InglenookOpenSettings", "daysout"])
        let carryOn = app.buttons["day-out-carry-on"].firstMatch
        XCTAssertTrue(find(carryOn, swipes: 3), "Days out doesn't offer the day left half-way.")
        XCTAssertTrue(text(containing: "2 places to choose from").exists)
        XCTAssertTrue(app.buttons["day-out-draft-delete"].firstMatch.exists)
        snap("A day out to pick up")
        carryOn.tap()
        XCTAssertTrue(carryOn.waitForNonExistence(timeout: 5), "It is still offered once it is open.")
        XCTAssertTrue(find(app.buttons["day-out-go"].firstMatch, swipes: 10), "The places didn't come back.")
        snap("Picked up")
    }

    /// Asked in the conversation: two sentences and a question, "the next one", then a yes that waits for the tap
    /// before it touches the calendar.
    @MainActor
    func testAskingForADaySaysTheBestAndThenTheNext() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedDayOut"])
        // On a Saturday it means today, which may have no room left in it, so then Sunday.
        let day = Calendar.current.component(.weekday, from: Date()) == 7 ? "Sunday" : "Saturday"
        say("What shall we do on \(day)?", expecting: "Shall I plan that one, or would you like to hear the next?")
        say("Hear the next", expecting: "You asked: Hear the next")
        say("Plan that one", expecting: "is planned.")
        XCTAssertTrue(find(app.buttons["Add to the calendar"].firstMatch), "The calendar has no tap of its own.")
        snap("Planned in the conversation")
        // Not "today": nothing is left of today after a quarter past five, and CI runs at any hour.
        say("Something to do at home on \(day)", expecting: "Shall we do that, or would you like another?")
    }

    /// Sends a question and waits for words in what comes back. `ask` wants the whole of the reply, which goes by the day.
    @MainActor
    private func say(_ words: String, expecting part: String) {
        open("Ask")
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch.waitForExistence(timeout: 15), "Nothing said \(part)")
    }

    /// Something to make, one step at a time, asked for in words; then what has run out goes on the shopping list.
    @MainActor
    func testSomethingIsMadeOneStepAtATime() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedDayOut"])
        say("Something to make", expecting: "Shall we make that, or would you like another?")
        say("Yes", expecting: "First: ")
        say("Next", expecting: "You asked: Next")
        snap("A step at a time")
        say("We've run out of glue", expecting: "Shall I put it on the shopping list?")
        say("Yes please", expecting: "Added glue to the shopping list.")
        app.terminate()
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedDayOut", "-InglenookOpenSettings", "crafts"])
        if !app.tab("Family").isSelected { openTab("Family") }
        let make = app.buttons["craft-make"].firstMatch
        XCTAssertTrue(find(make, swipes: 6), "There is nothing to make.")
        make.tap()
        let next = app.buttons["craft-next"].firstMatch
        XCTAssertTrue(find(next))
        for _ in 0..<6 where next.exists && find(next) { next.tap() }
        XCTAssertTrue(find(app.buttons["craft-made"].firstMatch), "The last step doesn't say it is made.")
        snap("The last step")
    }

    @MainActor
    func testTheEveningBeforeHasTheBag() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedDayOut", "evening"])
        let bag = app.buttons["home-packing"].firstMatch
        XCTAssertTrue(find(bag, swipes: 8) && bag.label.contains("still to go in"), "Home doesn't say there is a bag to pack.")
        snap("The bag, on Home")
        bag.tap()
        let cards = app.buttons["Membership cards"].firstMatch
        XCTAssertTrue(find(cards, swipes: 8), "It doesn't open what to take.")
        cards.tap()
        XCTAssertEqual(cards.value as? String, "In the bag")
        snap("What to take")
    }
}
