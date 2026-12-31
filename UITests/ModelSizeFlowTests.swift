import XCTest

/// Choose the model for me, as a person meets it: an easy question goes to the small model of the company they chose, the
/// badge says so, and a stronger one is a tap away. Claude is a scripted stand-in on an invented key: nothing is sent.
final class ModelSizeFlowTests: FlowTestCase {
    @MainActor
    func testAnEasyQuestionGoesToTheSmallModelAndAStrongerOneIsATapAway() throws {
        try launch(brain: .scripted, script: ["spelling": ["reply": "Percy's recital is on Wednesday."]], arguments: ["-InglenookSeedSizes", "on"])
        open("Ask")
        type("Fix the spelling in this: Percys recital is on wensday", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        let agree = app.buttons["Agree and send"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 5), "The first send to a cloud brain didn't ask first.")
        agree.tap()
        XCTAssertTrue(answer("Percy's recital is on Wednesday.").waitForExistence(timeout: 10), "Ask did not answer.")
        hideKeyboard()
        XCTAssertTrue(find(text(containing: "Claude (Anthropic), Haiku 5.5")), "The badge doesn't name the small model.")

        // The next one up says what it will probably cost, and asks for nothing new: the same company was agreed to.
        let stronger = app.buttons["try-stronger"].firstMatch
        XCTAssertTrue(find(stronger), "A stronger model isn't offered.")
        XCTAssertTrue(stronger.label.contains("It will probably cost about"), "Its cost isn't said first.")
        snap("Try a stronger model")
        try auditElements(labelled: ["Try a stronger model"], on: "a stronger model offered")
        stronger.tap()
        XCTAssertTrue(text(containing: "Claude (Anthropic), Sonnet 5.6").waitForExistence(timeout: 10), "The stronger model didn't answer.")
        XCTAssertFalse(app.buttons["Agree and send"].exists, "Another size of the same company asked to be agreed to again.")
        snap("The stronger model answered")
    }

    /// Off as it comes, the model someone chose answers and nothing stronger is offered.
    @MainActor
    func testWithItOffTheirOwnModelAnswers() throws {
        try launch(brain: .scripted, script: ["spelling": ["reply": "Percy's recital is on Wednesday."]], arguments: ["-InglenookSeedSizes", "off"])
        open("Ask")
        type("Fix the spelling in this: Percys recital is on wensday", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        let agree = app.buttons["Agree and send"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 5), "The first send to a cloud brain didn't ask first.")
        agree.tap()
        XCTAssertTrue(answer("Percy's recital is on Wednesday.").waitForExistence(timeout: 10), "Ask did not answer.")
        hideKeyboard()
        XCTAssertTrue(find(text(containing: "Claude (Anthropic), Sonnet 5.6")), "Their own model didn't answer.")
        XCTAssertFalse(app.buttons["try-stronger"].exists, "A stronger model is offered with it off.")
    }

    /// The three sizes are there by name before any key check, and one picked is the one that answers.
    @MainActor
    func testWhoAnswersOffersTheThreeSizesByName() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedSizes", "off"])
        openClaudesModels()
        for row in ["Choose for me", "Claude Haiku 5.5, quick and cheap", "Claude Sonnet 5.6, for every day"] {
            XCTAssertTrue(app.buttons[row].firstMatch.exists, "\(row) isn't offered.")
        }
        snap("Claude's models by name")
        app.buttons["Claude Opus 5.6, for hard questions"].firstMatch.tap()
        XCTAssertTrue(whoAnswers(is: "Claude Opus 5.6"), "The model picked isn't the one that answers.")
    }

    /// See every model asks on the tap, says what each is called and costs, and is in the Sent log. The company's answer is
    /// invented: nothing is sent (`SizeSeed.listing`).
    @MainActor
    func testSeeEveryModelAsksTheCompanyAndOneCanBePicked() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedSizes", "off"])
        openClaudesModels()
        reachInMenu("See every model")
        XCTAssertTrue(app.navigationBars["Every model"].waitForExistence(timeout: 5), "The list didn't open.")
        let someday = app.buttons["model-claude-someday-9"].firstMatch
        XCTAssertTrue(someday.waitForExistence(timeout: 10), "What the company listed isn't shown.")
        XCTAssertTrue(someday.label.contains("Claude Someday 9") && someday.label.contains("Price not known"), someday.label)
        XCTAssertTrue(find(button(startingWith: "Claude Opus 5.5 (1 January 2027)")), "Two that read the same aren't told apart.")
        snap("Every model")
        XCTAssertTrue(findAbove(someday))
        someday.tap()
        XCTAssertTrue(whoAnswers(is: "Claude Someday 9"), "The model picked isn't the one that answers.")
        openPrivacy("Sent log")
        XCTAssertTrue(find(text(containing: "Checked the key")), "Asking for the list isn't in the Sent log.")
    }

    /// A key the company turns down is said plainly, with a way to try again.
    @MainActor
    func testSeeEveryModelSaysWhenItCannotAsk() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedSizes", "off", "-InglenookSeedModelList", "refused"])
        openClaudesModels()
        reachInMenu("See every model")
        XCTAssertTrue(text(containing: "refused the key").waitForExistence(timeout: 10), "It doesn't say why there is no list.")
        XCTAssertTrue(app.buttons["Try again"].firstMatch.exists, "There is no way to try again.")
        snap("Every model, refused")
    }

    /// Who answers, then Claude's own models.
    @MainActor
    private func openClaudesModels() {
        open("Ask")
        let who = app.buttons["ask-brain"].firstMatch
        XCTAssertTrue(who.waitForExistence(timeout: 5), "Nothing says who answers.")
        who.tap()
        reachInMenu("Claude (Anthropic)")
        XCTAssertTrue(app.buttons["Choose for me"].firstMatch.waitForExistence(timeout: 5), "Claude's models didn't open.")
    }

    @MainActor
    private func reachInMenu(_ row: String) {
        let button = app.buttons[row].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "\(row) isn't in the menu.")
        button.tap()
    }

    @MainActor
    private func whoAnswers(is name: String) -> Bool {
        let who = app.buttons.matching(NSPredicate(format: "identifier == 'ask-brain' AND value == %@", name)).firstMatch
        return who.waitForExistence(timeout: 5)
    }
}
