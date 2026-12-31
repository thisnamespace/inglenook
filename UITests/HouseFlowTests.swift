import XCTest

/// The house (30 Dec 2026), with an invented family: `HouseSeed`.
extension FlowTests {
    /// Home's card, one thing at a time: what is running low goes on the list with one tap, a filter is done with one, and
    /// the line about Gran's room is put away. Then there is no card.
    @MainActor
    func testTheHouseIsDealtWithFromHome() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedHouse"])
        let card = app.buttons["home-house"].firstMatch
        @MainActor func says(_ words: String) -> Bool {
            let told = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", words), object: card)
            return XCTWaiter().wait(for: [told], timeout: 5) == .completed && (find(card, swipes: 8) || findAbove(card))
        }
        XCTAssertTrue(says("Nappies may be running low"), "Home doesn't say what is low.")
        snap("The house on home")
        reach(app.buttons["Add to the list, Nappies"].firstMatch)
        XCTAssertTrue(says("Water filter: due now") && !card.label.contains("Nappies"), "It is said again once it is on the list.")
        reach(app.buttons["Done today, Water filter"].firstMatch)
        XCTAssertTrue(says("Gran arrives"), "The washing doesn't say who needs the room.")
        XCTAssertFalse(card.label.contains("Water filter"), "Done didn't move it on.")
        reach(app.buttons["OK, the washing"].firstMatch)
        // Clothes wait for a day with nothing else to say: what Juno has moved on from is kept for Robin.
        XCTAssertTrue(says("Juno has moved on from age 5 to 6 clothes"), "What was grown out of isn't mentioned.")
        reach(app.buttons["Keep for Robin"].firstMatch)
        // Then the better gap for nappies is offered. A no keeps the one there is.
        XCTAssertTrue(says("Tell you every 7 days, not 10?"), "The better gap isn't offered.")
        hold(card, choosing: "No, keep 10")
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "The card stays with nothing to say.")
    }

    /// The washing, set up from nothing: one day, one place, and it answers.
    @MainActor
    func testTheWashingIsSetUp() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "laundry"])
        let day = app.descendants(matching: .any)["Wednesday"].firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 8), "There are no days to choose.")
        day.tap()
        let field = app.textFields["Somewhere it dries"].firstMatch.exists ? app.textFields["Somewhere it dries"].firstMatch
                                                                             : app.textViews["Somewhere it dries"].firstMatch
        type("Spare room", into: field)
        app.buttons["Add a place to dry"].firstMatch.tap()
        let place = button(startingWith: "Spare room, 1 load")
        XCTAssertTrue(place.waitForExistence(timeout: 5), "The place wasn't added.")
        XCTAssertTrue(place.label.contains("Needed when a guest stays"), "A spare room isn't taken as a guest's.")
        XCTAssertTrue(find(text(containing: "your next wash day")), "It doesn't say when to wash.")
        snap("The washing, set up")
    }

    /// Something that needs replacing, from a ready-made one, then done and deleted.
    @MainActor
    func testSomethingToReplaceIsAddedDoneAndDeleted() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "house"])
        reach(app.buttons["house-add-replacing"].firstMatch)
        let idea = app.buttons["Toothbrush heads"].firstMatch
        XCTAssertTrue(idea.waitForExistence(timeout: 5), "There is nothing ready to pick.")
        idea.tap()
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "The form didn't open.")
        save.tap()
        let row = button(startingWith: "Toothbrush heads, Due")
        reach(row)
        reach(app.buttons["replace-done"].firstMatch)
        let noted = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Toothbrush heads' AND label CONTAINS 'Last done'")).firstMatch
        XCTAssertTrue(noted.waitForExistence(timeout: 5), "Done isn't noted.")
        reach(row)
        reach(app.buttons["Delete"].firstMatch)
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "It is still there.")
    }

    /// A child's page: a size goes up with one tap, and what that leaves behind is offered. Something needed is bought.
    @MainActor
    func testAChildGoesUpASize() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedHouse", "-InglenookOpenSettings", "clothes"])
        reach(button(startingWith: "Shoes, size 11"))
        let up = app.buttons["clothes-size-up"].firstMatch
        XCTAssertTrue(up.waitForExistence(timeout: 5), "The next size isn't offered.")
        up.tap()
        XCTAssertTrue(button(startingWith: "Shoes, size 12").waitForExistence(timeout: 5), "The new size isn't noted.")
        XCTAssertTrue(findAbove(text(containing: "Juno has moved on from size 11 shoes")), "What was grown out of isn't mentioned.")
        snap("A child's clothes")
        let pyjamas = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Pyjamas, age 7 to 8'")).firstMatch
        reach(pyjamas)
        let bought = app.buttons["Bought"].firstMatch
        XCTAssertTrue(bought.waitForExistence(timeout: 5), "It can't be said to be bought.")
        bought.tap()
        XCTAssertTrue(pyjamas.waitForNonExistence(timeout: 5), "It is still needed.")
    }

    /// A chore shared out: whose week it is shows on its form, and To do has it under that name.
    @MainActor
    func testAChoreTakesTurns() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedHouse", "-InglenookOpenSettings", "taketurns"])
        let turns = app.switches["take-turns"].firstMatch
        XCTAssertTrue(find(turns), "A chore's form has no way to take turns.")
        XCTAssertTrue(find(text(containing: "Sam this week, Ella next")), "It doesn't say whose week it is.")
        snap("A chore that takes turns")
        // Every other chore starts without.
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "taketurns"])
        XCTAssertTrue(find(app.switches["take-turns"].firstMatch))
        XCTAssertFalse(text(containing: "this week, ").exists, "Turns are on without being chosen.")
    }
}
