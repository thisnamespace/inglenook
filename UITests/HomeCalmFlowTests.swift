import XCTest

/// Home as a person finds it (30 Dec 2026): the day and three cards at most, less in the evening, and only what they said
/// they want a hand with. "-InglenookHomeCalm" is the part of the day; without it a UI test's Home is daytime with the
/// rest open, as the flows written before it expect.
extension FlowTests {
    private static let calm = ["-InglenookHomeCalm"]
    private static let fullDay = ["-InglenookSeedBoard", "-InglenookSeedBills", "-InglenookSeedExtras", "-InglenookSeedHouse", "-InglenookSeedAims"]

    @MainActor private var moreLine: XCUIElement { app.buttons["home-more-line"].firstMatch }
    /// The cards on show, a clash or anything else that comes first included.
    @MainActor private var toDos: XCUIElement { app.buttons["home-all-to-do"].firstMatch }

    @MainActor
    func testAFullDayIsTheDayAndAFewCards() throws {
        try launch(arguments: Self.calm + ["day"] + Self.fullDay)
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open on the day.")
        XCTAssertTrue(app.buttons["home-clash"].firstMatch.exists, "A clash today isn't first.")
        let day = app.buttons["home-event"].firstMatch
        XCTAssertTrue(day.exists, "The day has no rows.")
        XCTAssertGreaterThan(app.buttons["home-visit"].firstMatch.frame.minY, day.frame.minY, "A visitor who comes tomorrow is over the day.")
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
        // Home got much shorter while it was scrolled down, and its end has to come back with it.
        let foot = app.buttons["home-conversation"].firstMatch.frame.minY
        XCTAssertTrue(moreLine.waitForExistence(timeout: 5) && moreLine.isHittable, "Show less leaves nothing on screen.")
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertTrue((foot - 160...foot + 1).contains(moreLine.frame.maxY), "Home scrolls on past its end.")
        snap("Shorter again, at its end")
        // Opened again, the rest comes in below, and what was on screen stays where it was.
        Thread.sleep(forTimeInterval: 1)
        let place = toDos.frame.minY
        moreLine.tap()
        XCTAssertTrue(bills.waitForExistence(timeout: 5), "The rest doesn't open a second time.")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(toDos.frame.minY, place, accuracy: 2, "Opening the rest moves the page.")
    }

    /// Home is as you left it after a page opened from it, and after the conversation. Only its own tab starts it again. To
    /// do is the same page as in Family.
    @MainActor
    func testHomeIsAsYouLeftIt() throws {
        try launch(arguments: Self.calm + ["day"] + Self.fullDay)
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open on the day.")
        reach(toDos)
        XCTAssertTrue(app.navigationBars["To do"].waitForExistence(timeout: 5), "To do doesn't open.")
        // The Board's seed only reads Reminders, so there is no Add here. Family's page has its View menu either way.
        XCTAssertTrue(app.buttons["View"].firstMatch.waitForExistence(timeout: 5), "To do from Home isn't Family's page.")
        snap("To do, from Home")
        app.buttons["way-out"].firstMatch.tap()

        XCTAssertTrue(find(moreLine, swipes: 6), "There is no line for the rest.")
        moreLine.tap()
        let bills = app.buttons["home-card-bills"].firstMatch
        reach(bills)
        XCTAssertTrue(app.staticTexts["Bills and renewals"].firstMatch.waitForExistence(timeout: 5), "Bills from Home doesn't say its name.")
        snap("Bills, from Home")
        app.buttons["way-out"].firstMatch.tap()
        XCTAssertTrue(bills.waitForExistence(timeout: 5) && bills.isHittable, "Back from Bills, Home isn't where it was left.")

        // An iPad has the conversation beside the day.
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.buttons["home-conversation"].firstMatch.tap()
            XCTAssertTrue(bills.waitForNonExistence(timeout: 5), "The conversation didn't open.")
            app.buttons["way-out"].firstMatch.tap()
            XCTAssertTrue(bills.waitForExistence(timeout: 5) && bills.isHittable, "Back from the conversation, Home isn't where it was left.")
        }
        app.tab("Home").tap()
        XCTAssertTrue(bills.waitForNonExistence(timeout: 5), "Home's tab leaves the rest open.")
        XCTAssertTrue(homeHeadline.isHittable, "Home's tab doesn't go back to the top.")
    }

    /// Someone coming tomorrow: who and when, what they can't have, and one button. The rest is in the menu a touch and
    /// hold opens, and on the page.
    @MainActor
    func testAVisitorIsOneSmallCard() throws {
        try launch(arguments: Self.calm + ["day", "-InglenookSeedBoard", "-InglenookSeedExtras"])
        let card = app.buttons["home-visit"].firstMatch
        XCTAssertTrue(find(card), "Nobody is coming.")
        // As this device writes it: 14:00, or 2:00 PM.
        let two = try XCTUnwrap(Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date())).formatted(.dateTime.hour().minute())
        for words in ["Auntie Ottilie", "Tomorrow at \(two)", "Allergic to nuts"] { XCTAssertTrue(card.label.contains(words), "The card doesn't say \(words): \(card.label)") }
        let add = app.buttons["home-visit-add"].firstMatch
        XCTAssertEqual(add.label, "Add oat milk and ginger beer to the shopping list")
        XCTAssertFalse(app.buttons["Look and change first"].exists, "Looking first is on the card, not in its menu.")
        // Saying no is the cross, and no button with words.
        for no in app.buttons.matching(NSPredicate(format: "label == 'Not now'")).allElementsBoundByIndex {
            XCTAssertEqual(no.identifier, "home-note-no", "Not now is a button of its own on the card.")
        }
        snap("Someone coming tomorrow")
        hold(card, choosing: "Look and change first")
        XCTAssertTrue(app.navigationBars["Auntie Ottilie, tomorrow"].waitForExistence(timeout: 5), "The menu doesn't open the page.")
        snap("Looking first")
        goBack()
        reach(add)
        XCTAssertTrue(text(containing: "Added 2 things to the shopping list.").waitForExistence(timeout: 5), "It doesn't say what it did.")
        snap("Both on the list")
    }

    /// With a source nobody has been asked about, one short line opens the list of ticks: on Home, Calendar and To do.
    @MainActor
    func testWhatIsOffIsOneLineToTheTicks() throws {
        try launch(arguments: Self.calm + ["day"])
        let line = app.buttons["tick-what-it-may-use"].firstMatch
        for place in ["Home", "Today", "To do"] {
            open(place)
            XCTAssertTrue(find(line), "\(place) has no way to the ticks.")
            XCTAssertFalse(app.buttons["Read and write"].exists, "\(place) has the long choices.")
            snap("Off, on \(place)")
            line.tap()
            XCTAssertTrue(app.buttons["connect-switch-on"].firstMatch.waitForExistence(timeout: 5) || text(containing: "Let it add things too").exists,
                          "\(place) doesn't open the list.")
            goBack()
        }
    }

    @MainActor
    func testEveningsShowLessAndThenOneLine() throws {
        try launch(arguments: Self.calm + ["evening"] + Self.fullDay)
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open.")
        snap("An evening")
        app.terminate()

        // The day is done: tomorrow in the sentence, and two things under it.
        try launch(arguments: Self.calm + ["evening", "-InglenookSeedBoard", "-InglenookSeedHomeDay"])
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open.")
        XCTAssertTrue(homeHeadline.label.contains("Tomorrow starts with the dentist") && homeHeadline.label.contains("Percy at"),
                      "It doesn't say how tomorrow starts: \(homeHeadline.label)")
        XCTAssertTrue(text(containing: "Bins out tonight").exists, "The bins aren't there.")
        XCTAssertTrue(app.buttons["home-saved-emails"].firstMatch.label.contains("2 things from your emails"), "The emails aren't there.")
        snap("An evening with the day done")
        app.terminate()

        try launch(arguments: Self.calm + ["quiet"] + Self.fullDay)
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "There is nothing about tomorrow.")
        XCTAssertTrue(homeHeadline.label.contains("starts with park run"), "It doesn't say how tomorrow starts: \(homeHeadline.label)")
        // Tomorrow's plan is under it, and today's waits with the rest.
        let rows = app.buttons.matching(identifier: "home-event")
        XCTAssertTrue(text(containing: "Tomorrow").exists, "Tomorrow's plan isn't named.")
        XCTAssertTrue(rows.matching(NSPredicate(format: "label CONTAINS[c] 'park run'")).firstMatch.exists, "Tomorrow's plan isn't there.")
        let tomorrows = rows.count
        XCTAssertEqual(moreLine.label, "The rest of Home")
        // An allergy for tomorrow is said, and asks for nothing at night.
        XCTAssertTrue(app.buttons["home-visit"].firstMatch.exists, "An allergy for tomorrow isn't said at night.")
        XCTAssertFalse(app.buttons["home-visit-add"].firstMatch.exists, "The night has a job in it.")
        XCTAssertFalse(toDos.exists, "The night has the to-dos in it.")
        snap("Once it is quiet")
        moreLine.tap()
        XCTAssertTrue(rows.element(boundBy: tomorrows).waitForExistence(timeout: 5), "The rest has no day in it.")
    }

    /// A new person: two things chosen, the list of what Inglenook may use passed with nothing ticked, and the rest out of
    /// sight but not lost.
    @MainActor
    func testANewPersonChoosesWhatTheyWantAHandWith() throws {
        try launch(arguments: Self.calm + ["day", "-InglenookShowSetup", "-InglenookShowWelcome"])
        XCTAssertTrue(app.buttons["use-start"].firstMatch.waitForExistence(timeout: 8), "The first run doesn't say what Inglenook is.")
        snap("What Inglenook is")
        reach(app.buttons["use-start"].firstMatch)
        let days = app.buttons["use-days"].firstMatch
        XCTAssertTrue(days.waitForExistence(timeout: 8), "The first run doesn't ask what you want a hand with.")
        snap("What would you like a hand with")
        days.tap()
        app.buttons["use-meals"].firstMatch.tap()
        XCTAssertTrue(days.isSelected, "A tick doesn't show.")
        reach(app.buttons["use-continue"].firstMatch)
        XCTAssertTrue(text(containing: "What matters most to you?").waitForExistence(timeout: 5), "It doesn't ask what matters most.")
        reach(app.buttons["matters-meals"].firstMatch)
        snap("What matters most, on a first run")
        XCTAssertTrue(findAbove(app.buttons["use-matters-next"].firstMatch))
        app.buttons["use-matters-next"].firstMatch.tap()
        XCTAssertTrue(text(containing: "What may Inglenook use?").waitForExistence(timeout: 5), "It doesn't ask what it may use.")
        let calendars = app.buttons["connect-calendar"].firstMatch
        XCTAssertTrue(find(calendars) && !calendars.isSelected, "Something is ticked in advance.")
        XCTAssertTrue(app.buttons["Close"].firstMatch.exists, "The list has no Close.")
        snap("One list of what it may use")
        calendars.tap()
        let count = app.buttons["use-switch-on"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 3) && count.isHittable, "The button that counts isn't in view as soon as something is ticked.")
        XCTAssertEqual(count.label, "Switch on 1", "The button doesn't count.")
        XCTAssertTrue(findAbove(calendars))
        calendars.tap()
        reach(app.buttons["use-not-now"].firstMatch)
        XCTAssertTrue(text(containing: "That's it").waitForExistence(timeout: 5), "It asks for more than the one list.")
        XCTAssertTrue(find(button(startingWith: "Calendars, Not now")), "It doesn't say what was left off.")
        snap("The end of the set-up")
        reach(app.buttons["use-done"].firstMatch)
        XCTAssertTrue(app.buttons["use-done"].firstMatch.waitForNonExistence(timeout: 5))
        snap("Home for a new person")

        openFront("Everyday")
        for id in ["meals", "money"] { XCTAssertTrue(find(app.buttons["place-\(id)"].firstMatch), "Everyday has no \(id): its places are always there.") }
        openPage("extraSupport", typing: "extra")
        snap("Something not chosen, found in Family")
        // A source, by an ordinary word.
        openFamily()
        type("trains", into: app.searchFields.firstMatch)
        XCTAssertTrue(app.buttons["find-source-nationalRail"].firstMatch.waitForExistence(timeout: 5), "A source can't be found by an ordinary word.")
    }

    /// Two of the choices switch a button or two on, and say so before they are made.
    @MainActor
    func testChoosingLookingAfterMyselfSwitchesItsButtonsOn() throws {
        try launch(arguments: Self.calm + ["day", "-InglenookShowSetup", "-InglenookShowWelcome", "-InglenookExtraSupportUnasked"])
        reach(app.buttons["use-start"].firstMatch)
        let myself = app.buttons["use-myself"].firstMatch
        XCTAssertTrue(find(myself), "Looking after myself isn't one of the choices.")
        XCTAssertTrue(myself.label.contains("switches on Sit with me and Rough day"), "It doesn't say what it switches on.")
        snap("What a choice switches on")
        myself.tap()
        reach(app.buttons["use-continue"].firstMatch)
        reach(app.buttons["use-matters-next"].firstMatch)
        reach(app.buttons["use-not-now"].firstMatch)
        XCTAssertTrue(text(containing: "That's it").waitForExistence(timeout: 5), "It asks for more than the one list.")
        reach(app.buttons["use-done"].firstMatch)
        XCTAssertTrue(app.buttons["use-done"].firstMatch.waitForNonExistence(timeout: 5))

        openPage("extraSupport", typing: "extra support")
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
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOfferSupports"])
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
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOfferUse"])
        let offer = app.buttons["home-what-i-use"].firstMatch
        XCTAssertTrue(find(offer, swipes: 8), "Home doesn't offer it.")
        snap("Offered once")
        hold(text(containing: "A calmer Home"), choosing: "No thanks")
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
