import XCTest

/// "What shall we eat?" in the conversation (30 Dec 2026), with an invented family's favourites
/// ("-InglenookSeedFavourites"). The brain in the test is never asked: it would say it has no answer.
extension FlowTests {
    @MainActor
    private func ask(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    /// Asked, answered with a yes, shopped for with another, and undone in words.
    @MainActor
    func testDinnerIsChosenAndShoppedForInWords() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedFavourites"])
        open("Ask")
        ask("What shall we eat tonight?")
        XCTAssertTrue(text(containing: "Tonight, how about").waitForExistence(timeout: 10), "No dinner was offered.")
        snap("Dinners offered")
        ask("yes")
        XCTAssertTrue(text(containing: "is on the plan for tonight").waitForExistence(timeout: 10), "A yes didn't choose the first.")
        XCTAssertTrue(text(containing: "to the shopping list?").waitForExistence(timeout: 5), "Its shopping wasn't offered in the same step.")
        ask("yes please")
        XCTAssertTrue(text(containing: "to the shopping list.").waitForExistence(timeout: 10), "A yes didn't add the shopping.")
        ask("undo that")
        XCTAssertTrue(text(containing: "Taken off the plan again.").waitForExistence(timeout: 10), "It couldn't be undone in words.")
    }

    @MainActor
    func testJustPickOneTakesTheDecision() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedFavourites"])
        open("Ask")
        ask("What shall we eat?")
        XCTAssertTrue(text(containing: "how about").waitForExistence(timeout: 10))
        ask("something else")
        ask("just pick one")
        XCTAssertTrue(text(containing: "is on the plan for tonight").waitForExistence(timeout: 10), "It didn't pick one.")
        snap("One picked")
    }
}
