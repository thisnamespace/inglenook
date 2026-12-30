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
}
