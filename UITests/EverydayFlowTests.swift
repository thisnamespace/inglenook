import XCTest

/// Everyday questions (31 Dec 2026): a long answer with steps, a table and its sources, and a follow-up that stays with
/// it. Claude is on an invented key and nothing goes: `EverydaySeed` writes the reply.
extension FlowTests {
    @MainActor
    private func put(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    func testAnEverydayQuestionIsAnsweredAtLengthWithItsSources() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedWebSearch", "-InglenookSeedEveryday"])
        open("Ask")
        put("How do I make pancakes?")
        let agree = app.buttons["Agree and send"].firstMatch
        if agree.waitForExistence(timeout: 5) { agree.tap() }
        XCTAssertTrue(text(containing: "Whisk flour, egg and milk.").waitForExistence(timeout: 10), "The steps aren't there.")
        XCTAssertTrue(find(text(containing: "Table. Kind: Thin, Time: 15 minutes")), "The table isn't there.")
        XCTAssertTrue(find(text(containing: "Easy pancakes")), "The answer doesn't name its sources.")
        XCTAssertFalse(app.buttons["Search the web"].exists, "It offers a search it has already made.")
        snap("An everyday answer")
        try auditElements(labelled: ["Easy pancakes", "Better batter"], on: "An everyday answer's sources")

        put("Which one?")
        XCTAssertTrue(answer("The thin one. It is the quickest to make.").waitForExistence(timeout: 10),
                      "The follow-up wasn't answered.")
    }
}
