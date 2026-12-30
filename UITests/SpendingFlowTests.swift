import XCTest

/// Limits by what things cost (30 Dec 2026): a question at today's share waits in the conversation, "Carry on for
/// today" sends it and isn't asked again, and "Not now" gives the words back. Claude is on an invented key and
/// nothing goes: `CostSeed`.
extension FlowTests {
    @MainActor
    private func askClaude(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    func testOverTodaysShareThenCarryOn() throws {
        try launch(brain: .scripted, script: ["goldfish": ["reply": "How about Biscuit?"], "hamster": ["reply": "How about Crumpet?"]],
                   arguments: ["-InglenookSeedSpending", "over"])
        open("Ask")
        askClaude("Think of a name for a goldfish")
        XCTAssertTrue(text(containing: "You've used today's $").waitForExistence(timeout: 10), "It went past today's share without asking.")
        XCTAssertTrue(text(containing: "At this rate, ").exists, "It doesn't say what carrying on means.")
        XCTAssertFalse(app.buttons["Agree and send"].exists, "It got as far as sending.")
        snap("Over today's share")
        try auditElements(labelled: ["You've used today's", "Ask this one", "Carry on for today", "Not now"], on: "a question at today's share")

        reach(app.buttons["cost-forToday"].firstMatch)
        let agree = app.buttons["Agree and send"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 10), "Carry on didn't send the question.")
        agree.tap()
        XCTAssertTrue(answer("How about Biscuit?").waitForExistence(timeout: 10), "The question that waited wasn't answered.")
        XCTAssertFalse(app.buttons["cost-forToday"].exists, "The choices are still there once it is answered.")

        let badge = app.buttons.matching(identifier: "what-was-sent").matching(NSPredicate(format: "label CONTAINS 'api.anthropic.com'")).firstMatch
        XCTAssertTrue(findAbove(badge) || find(badge), "The answer has no badge.")
        badge.tap()
        XCTAssertTrue(app.staticTexts["answer-cost"].firstMatch.waitForExistence(timeout: 5), "What was sent doesn't say what it cost.")
        snap("What an answer cost")
        app.buttons["Close"].firstMatch.tap()

        askClaude("Think of a name for a hamster")
        XCTAssertTrue(answer("How about Crumpet?").waitForExistence(timeout: 10), "It asked again after Carry on for today.")
    }

    @MainActor
    func testNotNowGivesTheQuestionBack() throws {
        try launch(brain: .scripted, script: ["goldfish": ["reply": "How about Biscuit?"]], arguments: ["-InglenookSeedSpending", "over"])
        open("Ask")
        askClaude("Think of a name for a goldfish")
        XCTAssertTrue(text(containing: "You've used today's $").waitForExistence(timeout: 10), "It went past today's share without asking.")
        reach(app.buttons["cost-notNow"].firstMatch)
        let back = NSPredicate(format: "value CONTAINS %@", "Think of a name for a goldfish")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: back, object: growingField)], timeout: 5), .completed,
                       "The question was lost.")
        XCTAssertFalse(app.buttons["Agree and send"].exists, "It was sent.")
    }

    /// A child is never told of money, and can't go over.
    @MainActor
    func testAChildIsNotOfferedMoney() throws {
        try launch(brain: .scripted, script: ["goldfish": ["reply": "How about Biscuit?"]], arguments: ["-InglenookSeedSpending", "child"])
        open("Ask")
        askClaude("Think of a name for a goldfish")
        XCTAssertTrue(text(containing: "That's all the AI questions for now.").waitForExistence(timeout: 10), "A child went past the limit.")
        XCTAssertFalse(app.buttons["cost-once"].exists || app.buttons["cost-forToday"].exists || app.buttons["cost-raise"].exists, "A child was offered to go over.")
        XCTAssertFalse(text(containing: "$").exists, "A child was told of money.")
        XCTAssertTrue(app.buttons["cost-notNow"].firstMatch.exists)
        snap("A child at the limit")
    }
}
