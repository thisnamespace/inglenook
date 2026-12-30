import XCTest

/// Home as a person finds it (30 Dec 2026): the day and three cards at most, less in the evening, and only what they said
/// they want a hand with. "-InglenookHomeCalm" is the part of the day; without it a UI test's Home is daytime with the
/// rest open, as the flows written before it expect.
extension FlowTests {
    private static let calm = ["-InglenookConversationFirst", "YES", "-InglenookHomeCalm"]
    private static let fullDay = ["-InglenookSeedBoard", "-InglenookSeedBills", "-InglenookSeedExtras", "-InglenookSeedHouse", "-InglenookSeedAims"]

    @MainActor private var moreLine: XCUIElement { app.buttons["home-more-line"].firstMatch }
    /// The cards on show, a clash or anything else that comes first included.
    @MainActor private var toDos: XCUIElement { app.buttons["home-all-to-do"].firstMatch }

    @MainActor
    func testAFullDayIsTheDayAndAFewCards() throws {
        try launch(arguments: Self.calm + ["day"] + Self.fullDay)
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open on the day.")
        XCTAssertTrue(app.buttons["home-clash"].firstMatch.exists, "A clash today isn't first.")
        XCTAssertTrue(app.buttons["home-event"].firstMatch.exists, "The day has no rows.")
        snap("A full day, calmer")
        XCTAssertTrue(find(toDos, swipes: 6), "What is due today isn't on Home.")
        XCTAssertTrue(find(moreLine, swipes: 6), "There is no line for the rest.")
        XCTAssertTrue(moreLine.label.contains("more when you want"), "The line doesn't say how many.")
        let bills = app.buttons["home-card-bills"].firstMatch
        XCTAssertFalse(bills.exists, "A bill that isn't due yet is on show before it is asked for.")
        snap("The end of a full day")
        moreLine.tap()
        XCTAssertTrue(bills.waitForExistence(timeout: 5), "The rest doesn't open in place.")
        XCTAssertEqual(moreLine.label, "Show less")
        snap("The rest, open")
        XCTAssertTrue(findAbove(moreLine), "Show less is out of reach.")
        moreLine.tap()
        XCTAssertTrue(bills.waitForNonExistence(timeout: 5), "Show less leaves the rest open.")
    }

    @MainActor
    func testEveningsShowLessAndThenOneLine() throws {
        try launch(arguments: Self.calm + ["evening"] + Self.fullDay)
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open.")
        snap("An evening")
        app.terminate()

        try launch(arguments: Self.calm + ["quiet"] + Self.fullDay)
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "There is nothing about tomorrow.")
        XCTAssertTrue(homeHeadline.label.contains("starts with park run"), "It doesn't say how tomorrow starts: \(homeHeadline.label)")
        XCTAssertFalse(app.buttons["home-event"].firstMatch.exists, "The day is still on show.")
        XCTAssertEqual(moreLine.label, "The rest of Home")
        snap("Once it is quiet")
        moreLine.tap()
        XCTAssertTrue(app.buttons["home-event"].firstMatch.waitForExistence(timeout: 5), "The rest has no day in it.")
    }

    /// A new person: two things chosen, the list of what Inglenook may use passed with nothing ticked, and the rest out of
    /// sight but not lost.
    @MainActor
    func testANewPersonChoosesWhatTheyWantAHandWith() throws {
        try launch(arguments: Self.calm + ["day", "-InglenookShowSetup", "-InglenookShowWelcome"])
        let days = app.buttons["use-days"].firstMatch
        XCTAssertTrue(days.waitForExistence(timeout: 8), "The first run doesn't ask what you want a hand with.")
        snap("What would you like a hand with")
        days.tap()
        app.buttons["use-meals"].firstMatch.tap()
        XCTAssertTrue(days.isSelected, "A tick doesn't show.")
        reach(app.buttons["use-continue"].firstMatch)
        XCTAssertTrue(text(containing: "What may Inglenook use?").waitForExistence(timeout: 5), "It doesn't ask what it may use.")
        let calendars = app.buttons["connect-calendar"].firstMatch
        XCTAssertTrue(find(calendars) && !calendars.isSelected, "Something is ticked in advance.")
        XCTAssertTrue(app.buttons["Close"].firstMatch.exists, "The list has no Close.")
        snap("One list of what it may use")
        calendars.tap()
        let count = app.buttons["use-switch-on"].firstMatch
        XCTAssertTrue(find(count) && count.label == "Switch on 1", "The button doesn't count.")
        XCTAssertTrue(findAbove(calendars))
        calendars.tap()
        reach(app.buttons["use-not-now"].firstMatch)
        XCTAssertTrue(text(containing: "That's it").waitForExistence(timeout: 5), "It asks for more than the one list.")
        XCTAssertTrue(find(button(startingWith: "Calendars, Not now")), "It doesn't say what was left off.")
        snap("The end of the set-up")
        reach(app.buttons["use-done"].firstMatch)
        XCTAssertTrue(app.buttons["use-done"].firstMatch.waitForNonExistence(timeout: 5))
        snap("Home for a new person")

        openSettings()
        XCTAssertTrue(find(button(startingWith: "Meals"), swipes: 6), "Something chosen isn't in Settings.")
        XCTAssertFalse(button(startingWith: "Extra support").exists, "Something not chosen is on Settings' front page.")
        reach(app.buttons["Find a setting"].firstMatch)
        type("extra", into: app.searchFields.firstMatch)
        XCTAssertTrue(app.buttons["find-extraSupport"].firstMatch.waitForExistence(timeout: 5), "What isn't chosen can't be found.")
        snap("Find a setting")
        app.searchFields.firstMatch.buttons.firstMatch.tap()
        type("trains", into: app.searchFields.firstMatch)
        XCTAssertTrue(app.buttons["find-source-nationalRail"].firstMatch.waitForExistence(timeout: 5), "A source can't be found by an ordinary word.")
    }

    /// Two of the choices switch a button or two on, and say so before they are made.
    @MainActor
    func testChoosingLookingAfterMyselfSwitchesItsButtonsOn() throws {
        try launch(arguments: Self.calm + ["day", "-InglenookShowSetup", "-InglenookShowWelcome", "-InglenookExtraSupportUnasked"])
        let myself = app.buttons["use-myself"].firstMatch
        XCTAssertTrue(find(myself), "Looking after myself isn't one of the choices.")
        XCTAssertTrue(myself.label.contains("switches on Sit with me and Rough day"), "It doesn't say what it switches on.")
        snap("What a choice switches on")
        myself.tap()
        reach(app.buttons["use-continue"].firstMatch)
        reach(app.buttons["use-not-now"].firstMatch)
        XCTAssertTrue(text(containing: "That's it").waitForExistence(timeout: 5), "It asks for more than the one list.")
        reach(app.buttons["use-done"].firstMatch)
        XCTAssertTrue(app.buttons["use-done"].firstMatch.waitForNonExistence(timeout: 5))

        openSettings()
        reach(button(startingWith: "Extra support"))
        let sit = app.switches["Sit with me"].firstMatch
        XCTAssertTrue(find(sit), "Extra support is off.")
        XCTAssertEqual(sit.value as? String, "1", "Sit with me is off.")
        let breakDown = app.switches["Break this down, and sort what's on my mind"].firstMatch
        XCTAssertTrue(find(breakDown))
        XCTAssertEqual(breakDown.value as? String, "0", "Something nobody chose is on.")
        snap("Extra support after choosing")
    }

    /// Someone who had chosen them already is offered their buttons once.
    @MainActor
    func testTheButtonsAreOfferedOnceToSomeoneWhoHadChosen() throws {
        try launch(arguments: ["-InglenookConversationFirst", "YES", "-InglenookSeedBoard", "-InglenookOfferSupports"])
        let yes = app.buttons["home-supports-on"].firstMatch
        XCTAssertTrue(find(yes, swipes: 8), "Home doesn't offer them.")
        snap("Buttons offered once")
        yes.tap()
        XCTAssertTrue(yes.waitForNonExistence(timeout: 5), "It is offered again.")
        XCTAssertTrue(find(app.buttons["Sit with me"].firstMatch, swipes: 8) || findAbove(app.buttons["Sit with me"].firstMatch), "Sit with me isn't on Home.")
    }

    /// Someone who had Inglenook already is offered it once, and a no is the end of it.
    @MainActor
    func testItIsOfferedOnceToSomeoneWhoHadInglenook() throws {
        try launch(arguments: ["-InglenookConversationFirst", "YES", "-InglenookSeedBoard", "-InglenookOfferUse"])
        let offer = app.buttons["home-what-i-use"].firstMatch
        XCTAssertTrue(find(offer, swipes: 8), "Home doesn't offer it.")
        snap("Offered once")
        reach(app.buttons["No thanks"].firstMatch)
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5), "No thanks leaves it there.")
    }

    /// Asked about something out of sight, it answers, and offers to add it once.
    @MainActor
    func testAskingAboutSomethingOutOfSightOffersIt() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedFavourites", "-InglenookSeedUse", "days"])
        open("Ask")
        type("What shall we eat tonight?", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
        XCTAssertTrue(text(containing: "how about").waitForExistence(timeout: 10), "It wasn't answered.")
        let add = app.buttons["help-add"].firstMatch
        XCTAssertTrue(find(add), "It didn't offer to add it.")
        snap("Offered under the answer")
        add.tap()
        XCTAssertTrue(text(containing: "on your Home now").waitForExistence(timeout: 5), "A yes didn't say what it did.")
    }
}
