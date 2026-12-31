import XCTest

/// One question a week (30 Dec 2026), from Home and in the conversation. The brain is scripted with nothing for
/// it, so an answer can only have come from Inglenook's own code.
extension FlowTests {
    @MainActor
    private func say(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    func testTheQuestionIsAnsweredFromHomeAndBecomesAToDo() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedNextWeek", "-InglenookSeedNextWeekHelped"])
        XCTAssertTrue(find(text(containing: "Did it help?"), swipes: 10), "It didn't ask about last week.")
        snap("Did it help?")
        reach(app.buttons["home-did-it-help"].firstMatch)
        app.buttons["Yes"].firstMatch.tap()
        let question = app.buttons["home-next-week"].firstMatch
        XCTAssertTrue(find(question), "This week's question didn't follow.")
        question.tap()
        let line = app.textFields["next-week-words"].firstMatch.exists ? app.textFields["next-week-words"].firstMatch : app.textViews["next-week-words"].firstMatch
        type("Planning the meals on Sunday", into: line)
        app.buttons["next-week-keep"].firstMatch.tap()
        let toDo = app.buttons["Make it a to-do: Plan the meals on Sunday"].firstMatch
        XCTAssertTrue(toDo.waitForExistence(timeout: 5), "It offered nothing.")
        snap("What an answer could become")
        toDo.tap()
        XCTAssertTrue(app.buttons["Save"].firstMatch.waitForExistence(timeout: 5) || app.buttons["Add"].firstMatch.exists, "The to-do's form didn't open.")
    }

    @MainActor
    func testItIsAskedOutLoudAndAHardWeekIsNotPlanned() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedNextWeek"])
        open("Ask")
        say("Ask me about next week")
        XCTAssertTrue(answer("What would make next week easier?").waitForExistence(timeout: 10), "It didn't ask.")
        say("I can't cope with it all")
        XCTAssertTrue(text(containing: "That sounds like a lot to carry").waitForExistence(timeout: 10), "It was planned, or sent on.")
        snap("When it's a lot")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Make it a to-do")).firstMatch.exists, "It offered a to-do.")
        reach(app.buttons["next-week-talk"].firstMatch)
        XCTAssertTrue(text(containing: "Samaritans").waitForExistence(timeout: 5), "There is nobody to talk to.")
    }
}
