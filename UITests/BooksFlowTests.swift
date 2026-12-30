import XCTest

/// My books (30 Dec 2026), said in the conversation, tapped and brought in. The brain is scripted with nothing for
/// these, so an answer can only have come from Inglenook's own code. Every book is invented.
extension FlowTests {
    @MainActor
    private func tell(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    private func box(_ identifier: String) -> XCUIElement {
        let line = app.textFields[identifier].firstMatch
        return line.waitForExistence(timeout: 5) ? line : app.textViews[identifier].firstMatch
    }

    @MainActor
    func testABookIsSaidRatedAndTakenBack() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedBooks"])
        open("Ask")
        tell("I've finished The Orchard Keeper's Map")
        XCTAssertTrue(text(containing: "is down as finished. How was it?").waitForExistence(timeout: 10), "It wasn't logged.")
        XCTAssertFalse(app.buttons["Search the web"].exists, "It offered to send it to the web.")
        tell("Four stars, and I cried at the end")
        XCTAssertTrue(text(containing: "in your own words").waitForExistence(timeout: 10), "What was thought of it wasn't kept.")
        tell("What did I think of The Orchard Keeper's Map?")
        XCTAssertTrue(text(containing: "Four stars, and I cried at the end").waitForExistence(timeout: 10), "It wasn't given back word for word.")
        snap("What I thought of a book")
        tell("I'm reading the glass orchard")
        XCTAssertTrue(text(containing: "Shall I add it to yours?").waitForExistence(timeout: 10), "It wasn't asked about.")
        tell("Yes")
        XCTAssertTrue(text(containing: "You're reading The Glass Orchard").waitForExistence(timeout: 10), "A yes didn't add it.")
        reach(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(app.staticTexts["Taken back"].waitForExistence(timeout: 5), "Undo didn't take it out.")
    }

    @MainActor
    func testABookIsAddedByHand() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "books"])
        reach(app.buttons["books-start"].firstMatch)
        reach(app.buttons["book-add"].firstMatch)
        type("Tin Roofs", into: box("book-title"))
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(find(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Tin Roofs")).firstMatch), "A title alone wasn't enough.")
        snap("My books, with one")
    }

    @MainActor
    func testAPastedListIsLookedThroughFirst() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBooks", "-InglenookOpenSettings", "bookimported"])
        XCTAssertTrue(find(text(containing: "2 are new, and 1 is here already")), "It doesn't say what is here already.")
        snap("Books to look through")
        reach(app.buttons["books-add"].firstMatch)
        XCTAssertTrue(find(text(containing: "Added 2 books, and put 1 with the ones here."), swipes: 4), "They weren't added.")
    }
}
