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
        XCTAssertTrue(find(text(containing: "60 a week")), "The targets weren't filled in.")
        snap("A health plan to look over")
        reach(app.buttons["guide-use"].firstMatch)
        XCTAssertTrue(find(text(containing: "That's set up")), "It wasn't set up.")
    }
}
