import XCTest

/// Firsts, and questions to ask (30 Dec 2026), said in the conversation and added by hand. The brain is scripted
/// with nothing for these, so an answer can only have come from Inglenook's own code.
extension FlowTests {
    @MainActor
    private func say(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    private func field(_ identifier: String) -> XCUIElement {
        let line = app.textFields[identifier].firstMatch
        return line.waitForExistence(timeout: 5) ? line : app.textViews[identifier].firstMatch
    }

    @MainActor
    private func row(containing words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    @MainActor
    func testAFirstIsSaidAndTakenBack() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedFirsts"])
        open("Ask")
        say("Ottilie clapped for the first time today")
        XCTAssertTrue(answer("Kept in Ottilie's firsts, for today: Clapped for the first time. No AI is shown it.").waitForExistence(timeout: 10), "It wasn't kept.")
        XCTAssertFalse(app.buttons["Search the web"].exists, "It offered to send it to the web.")
        snap("A first, said")
        reach(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(app.staticTexts["Taken out"].waitForExistence(timeout: 5), "Undo didn't take it out.")

        say("Read me my questions for the health visitor")
        XCTAssertTrue(text(containing: "2 questions for the health visitor").waitForExistence(timeout: 10), "The questions weren't read.")
        say("Is it normal that Ottilie isn't running yet?")
        XCTAssertTrue(text(containing: "I can't judge that").waitForExistence(timeout: 10), "It was judged, or sent on.")
        snap("Is this normal?")
        say("Yes please")
        XCTAssertTrue(answer("Added to your questions.").waitForExistence(timeout: 10), "A yes didn't add it.")
    }

    @MainActor
    func testAQuestionIsAddedTickedAndAnswered() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "questions"])
        XCTAssertTrue(find(text(containing: "Nothing waiting")), "The empty screen doesn't say so.")
        reach(app.buttons["question-add"].firstMatch)
        type("When is the next weigh-in?", into: field("question-text"))
        app.buttons["Save"].firstMatch.tap()
        let tick = app.buttons["Asked, When is the next weigh-in?"].firstMatch
        XCTAssertTrue(findAbove(tick), "The question isn't on the list.")
        tick.tap()
        let answerIt = row(containing: "Add what they said")
        XCTAssertTrue(find(answerIt), "There is no room for the answer.")
        snap("A question that has been asked")
        answerIt.tap()
        type("In six weeks", into: field("question-answer"))
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(find(text(containing: "In six weeks")) || row(containing: "In six weeks").exists, "The answer wasn't kept.")
    }

    @MainActor
    func testHomeHasTheQuestionsBeforeTheAppointment() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedFirsts"])
        let card = app.buttons["home-questions"].firstMatch
        XCTAssertTrue(find(card, swipes: 10), "Home doesn't say there are questions for the visit.")
        snap("Questions before an appointment")
        XCTAssertTrue(card.label.contains("Health visitor on"), "It doesn't say which appointment: \(card.label)")
        hold(card, choosing: "Not now")
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "Not now didn't put it away.")
    }
}
