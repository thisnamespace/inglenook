import XCTest

/// Guided set-up (1 Jan 2027): a few taps, a page to look over, and it is on. Invented, and no AI is asked anything.
extension FlowTests {
    @MainActor
    func testAFewTapsSetUpWorkouts() throws {
        try launch(arguments: ["-InglenookOwner", "Robin", "-InglenookOpenSettings", "workouts"])
        reach(app.buttons["guide-workouts"].firstMatch)
        reach(app.buttons["guide-choice-new"].firstMatch)
        reach(app.buttons["guide-choice-none"].firstMatch)
        reach(app.buttons["guide-next"].firstMatch)
        XCTAssertTrue(find(text(containing: "Which days suit you?")), "It didn't go on.")
        for _ in 0..<3 { reach(app.buttons["guide-skip"].firstMatch) }
        // Nothing goes past this one until it is answered.
        reach(app.buttons["guide-next"].firstMatch)
        XCTAssertTrue(find(text(containing: "Answer the question above first")), "It went on without an answer.")
        reach(app.buttons["guide-health-no"].firstMatch)
        reach(app.buttons["guide-next"].firstMatch)
        XCTAssertTrue(find(text(containing: "Look it over")), "There was nothing to look over.")
        snap("A workout plan to look over")
        reach(app.buttons["guide-use"].firstMatch)
        XCTAssertTrue(find(text(containing: "That's set up")), "It wasn't set up.")
        reach(app.buttons["guide-done"].firstMatch)
        XCTAssertTrue(find(app.buttons["workout-start"].firstMatch), "There is no first workout.")
    }

    @MainActor
    func testAFewTapsSetUpAHealthPlan() throws {
        try launch(arguments: ["-InglenookOwner", "Robin", "-InglenookOpenSettings", "healthPlan"])
        reach(app.buttons["guide-healthPlan"].firstMatch)
        reach(app.buttons["guide-choice-move"].firstMatch)
        reach(app.buttons["guide-choice-little"].firstMatch)
        reach(app.buttons["guide-health-no"].firstMatch)
        reach(app.buttons["guide-next"].firstMatch)
        XCTAssertTrue(find(app.steppers.matching(NSPredicate(format: "label BEGINSWITH %@", "60 a week")).firstMatch), "The targets weren't filled in.")
        snap("A health plan to look over")
        reach(app.buttons["guide-use"].firstMatch)
        XCTAssertTrue(find(text(containing: "That's set up")), "It wasn't set up.")
    }
}

/// The guides for everyday things (2 Jan 2027).
extension FlowTests {
    @MainActor
    func testAFewTapsSetUpTheHouse() throws {
        try launch(arguments: ["-InglenookOwner", "Robin", "-InglenookOpenSettings", "house"])
        reach(app.buttons["guide-house"].firstMatch)
        reach(app.buttons["guide-choice-flat"].firstMatch)
        reach(app.buttons["guide-choice-own"].firstMatch)
        XCTAssertFalse(app.buttons["guide-choice-gutters"].exists, "A flat was asked about its gutters.")
        for id in ["smoke", "boiler"] { reach(app.buttons["guide-choice-\(id)"].firstMatch) }
        reach(app.buttons["guide-next"].firstMatch)
        reach(app.buttons["guide-choice-none"].firstMatch)
        XCTAssertTrue(find(app.buttons["guide-item-boiler"].firstMatch), "There was nothing to look over.")
        snap("The house to look over")
        // Left out, it isn't added.
        reach(app.buttons["guide-item-boiler"].firstMatch)
        reach(app.buttons["guide-use"].firstMatch)
        XCTAssertTrue(find(text(containing: "That's set up")), "It wasn't set up.")
        reach(app.buttons["guide-done"].firstMatch)
        XCTAssertTrue(find(text(containing: "Test the smoke alarms")), "The smoke alarms aren't on the page.")
        XCTAssertFalse(text(containing: "Boiler service").exists, "What was left out was added.")
    }

    /// One new thing at a time on Home: it opens the guide, goes once it is answered, and is listed.
    @MainActor
    func testHomeOffersOneNewThing() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedNextThing"])
        let open = app.buttons["home-next-thing-open"].firstMatch
        // It comes last of all, and a test opens Home with everything on it.
        XCTAssertTrue(find(open, swipes: 20), "Nothing new was offered.")
        snap("One new thing on Home")
        reach(open)
        XCTAssertTrue(app.buttons["guide-choice-flat"].firstMatch.waitForExistence(timeout: 10), "The guide didn't open.")
        app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close"])).firstMatch.tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 10), "It is still offered.")
    }
}

/// Being shown round (1 Jan 2027).
extension FlowTests {
    @MainActor
    func testTheTourGoesRoundTheTabs() throws {
        try launch(arguments: ["-InglenookOpenSettings", "help"])
        reach(app.buttons["help-tour"].firstMatch)
        let next = app.buttons["tour-next"].firstMatch
        for title in ["Home", "Calendar", "Everyday", "Family", "Settings", "Ask for anything"] {
            XCTAssertTrue(text(containing: title).waitForExistence(timeout: 5), "The tour has no \(title).")
            snap("The tour, \(title)")
            XCTAssertTrue(next.isHittable, "Next is out of reach at \(title).")
            next.tap()
        }
        XCTAssertTrue(next.waitForNonExistence(timeout: 5), "The tour doesn't end.")
    }

    @MainActor
    func testAPartSaysWhatItIsOnce() throws {
        try launch(arguments: ["-InglenookExplain", "-InglenookOpenTab", "Bills and renewals"])
        XCTAssertTrue(text(containing: "How it works").waitForExistence(timeout: 8), "It doesn't say what it is.")
        snap("What a part is, the first time")
        reach(app.buttons["first-look"].firstMatch)
        openFront("Everyday")
        reach(app.buttons["place-bills"].firstMatch)
        XCTAssertTrue(app.navigationBars["Bills and renewals"].waitForExistence(timeout: 5))
        XCTAssertFalse(text(containing: "How it works").waitForExistence(timeout: 2), "It says it again.")
    }
}

/// Connections in bunches (2 Jan 2027). Nothing is switched on, so iOS asks for nothing.
extension FlowTests {
    @MainActor
    func testAGroupIsTickedTogetherAndOneCanBeLeftOut() throws {
        try launch(arguments: ["-InglenookOpenSettings", "connections"])
        reach(app.buttons["connections-outAndAbout"].firstMatch)
        XCTAssertTrue(app.buttons["connection-weather"].firstMatch.waitForExistence(timeout: 5), "A group has no row for each of its own.")
        snap("One group of connections")
        reach(app.buttons["group-together"].firstMatch)
        let on = app.buttons["connect-switch-on"].firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 5), "The group isn't ticked.")
        XCTAssertEqual(on.label, "Switch on 4")
        reach(app.buttons["connect-weather"].firstMatch)
        XCTAssertEqual(on.label, "Switch on 3", "One can't be left out.")
        snap("A group to switch on together")
    }
}
