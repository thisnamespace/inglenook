import XCTest

/// "Done while you were away" on Home (30 Dec 2026): a row for each thing, its own review, and nothing used before a tap.
/// What a lock does can't be tried here, since a UI test's Inglenook has no key to lock with: `AwayTests` in the core has
/// that, and a phone the rest.
extension FlowTests {
    private static let away = ["-InglenookConversationFirst", "YES", "-InglenookSeedBoard", "-InglenookSeedQuiet", "-InglenookHomeCalm", "day", "-InglenookSeedAway"]

    @MainActor private func row(_ kind: String) -> XCUIElement { app.buttons["away-open-\(kind)"].firstMatch }
    /// Its heading, which goes with the card.
    @MainActor private var awayHeading: XCUIElement { app.staticTexts["home-away"].firstMatch }

    @MainActor
    func testWhatWasDoneWhileAwayIsLookedAtBeforeItIsUsed() throws {
        try launch(arguments: Self.away + ["done"])
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open on the day.")
        XCTAssertTrue(awayHeading.waitForExistence(timeout: 5) && awayHeading.isHittable, "What was done isn't on the first screen.")
        XCTAssertGreaterThan(awayHeading.frame.minY, app.staticTexts["Tomorrow"].firstMatch.frame.minY, "It is over the day.")
        XCTAssertTrue(row("prices").label.contains("2 of 2 found"), "A row doesn't say what came of it: \(row("prices").label)")
        XCTAssertTrue(row("letter").label.contains("2 things found to add"), "The letter's row is wrong: \(row("letter").label)")
        snap("Done while you were away")

        reach(row("prices"))
        XCTAssertTrue(app.navigationBars["Shop prices"].waitForExistence(timeout: 5), "A row doesn't open what was found.")
        XCTAssertTrue(text(containing: "Asda £1.39, Tesco £1.45").exists, "The prices aren't there to look at.")
        snap("Shop prices to look at")
        // Closed without using them, they are still there.
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(find(row("prices"), swipes: 4), "Looking at them put them away.")
        reach(row("prices"))
        app.buttons["away-use-prices"].firstMatch.tap()
        XCTAssertTrue(row("prices").waitForNonExistence(timeout: 5), "Using the prices leaves their row.")

        // The letter opens Capture with its drafts, and nothing has been added from it.
        reach(row("letter"))
        XCTAssertTrue(text(containing: "Sports day").waitForExistence(timeout: 5), "The letter's drafts aren't in Capture.")
        snap("The letter's drafts")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(find(row("letter"), swipes: 4), "Closing Capture with drafts left lost them.")
        app.buttons["away-put-away-letter"].firstMatch.tap()
        XCTAssertTrue(awayHeading.waitForNonExistence(timeout: 5), "The card stays with nothing in it.")
        snap("Home once all of it is dealt with")
    }

    @MainActor
    func testSomethingThatStoppedSaysWhyAndCarriesOn() throws {
        try launch(arguments: Self.away + ["stopped"])
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open on the day.")
        XCTAssertTrue(find(awayHeading, swipes: 6), "Home doesn't say that something stopped.")
        XCTAssertTrue(text(containing: "Inglenook was closed before it was done.").exists, "It doesn't say why.")
        XCTAssertTrue(app.buttons["away-carry-on-question"].firstMatch.exists, "There is no Carry on.")
        snap("Something stopped")
        app.terminate()

        // Part-way, what was found is kept and can be looked at.
        try launch(arguments: Self.away + ["part"])
        XCTAssertTrue(find(row("collection"), swipes: 6), "What was found part-way isn't on Home.")
        XCTAssertTrue(row("collection").label.contains("2 of 3 found so far"), "The row doesn't say how far it got: \(row("collection").label)")
        XCTAssertTrue(app.buttons["away-carry-on-collection"].firstMatch.exists, "There is no Carry on.")
        snap("Stopped part-way")
        reach(row("collection"))
        XCTAssertTrue(app.navigationBars["Check prices"].waitForExistence(timeout: 5), "It doesn't open what it found.")
        XCTAssertTrue(app.buttons["collection-job-add"].firstMatch.waitForExistence(timeout: 5), "What was found can't be added.")
        snap("What it had found")
    }

    /// Something to make, a sticker, the foods in two photos and a deal each open to be looked at, and closing keeps them.
    @MainActor
    func testTheOtherThingsDoneWhileAwayOpenToo() throws {
        try launch(arguments: Self.away + ["more"])
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open on the day.")
        for (kind, title, shown) in [("craft", "Something new", "Paper hedgehog"), ("sticker", "A new sticker", "a purple dragon"),
                                     ("fridge", "What is in", "foods aren't confirmed yet"),
                                     ("food", "Log a meal", "Check it before you save it"), ("deal", "A better deal", "Full fibre 150")] {
            reach(row(kind))
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "The \(kind) row doesn't open what was found.")
            XCTAssertTrue(find(text(containing: shown)), "\(title) doesn't show it.")
            snap(title)
            app.buttons["way-out"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[title].waitForNonExistence(timeout: 5), "\(title) doesn't close.")
            XCTAssertTrue(find(row(kind), swipes: 6), "Looking at the \(kind) put it away.")
        }
    }

    @MainActor
    func testWhatInglenookKnowsListsItWithClear() throws {
        try launch(arguments: ["-InglenookSeedAway", "done", "-InglenookOpenSettings", "knows"])
        let clear = app.buttons["away-clear"].firstMatch
        XCTAssertTrue(find(clear, swipes: 30), "What Inglenook knows doesn't list what was done while away.")
        snap("Known, done while you were away")
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 5), "Clear leaves it there.")
    }
}
