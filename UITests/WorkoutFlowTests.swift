import XCTest

/// Home workouts (1 Jan 2027): one done and recorded, and a plan asked of an AI. Invented, and nothing is sent.
extension FlowTests {
    private var workouts: [String] { ["-InglenookOwner", "Robin", "-InglenookSeedWorkouts", "-InglenookOpenSettings", "workouts"] }

    @MainActor
    func testRecordsAWorkout() throws {
        try launch(arguments: workouts)
        reach(app.buttons["workout-start"].firstMatch)
        reach(app.buttons["workout-set"].firstMatch)
        XCTAssertTrue(find(app.buttons["Take the last set back"].firstMatch), "The set wasn't recorded.")
        snap("A workout being done")
        // Closed part-way through, it carries on where it was.
        app.buttons["way-out"].firstMatch.tap()
        reach(app.buttons["workout-start"].firstMatch)
        XCTAssertTrue(find(app.buttons["Take the last set back"].firstMatch), "It didn't keep the set.")
        for _ in 0..<8 where !app.buttons["workout-felt-right"].firstMatch.exists { reach(app.buttons["workout-next"].firstMatch) }
        reach(app.buttons["workout-felt-right"].firstMatch)
        XCTAssertTrue(find(text(containing: "That's recorded")), "It wasn't recorded.")
        snap("A workout recorded")
    }

    @MainActor
    func testAnAIsPlanWaitsForATap() throws {
        try launch(arguments: workouts)
        reach(app.buttons["workouts-change"].firstMatch)
        reach(app.buttons["workouts-plan-ai"].firstMatch)
        XCTAssertTrue(find(text(containing: "Have you done strength workouts before?")), "It didn't ask.")
        // What is about the body stays here.
        type("I have a bad back", into: app.descendants(matching: .any)["workouts-answer"].firstMatch)
        hideKeyboard()
        reach(app.buttons["Answer"].firstMatch)
        XCTAssertTrue(find(text(containing: "so it stays here")), "It wasn't stopped.")
        snap("An answer that stays here")
        reach(app.buttons["workouts-skip"].firstMatch)
        reach(app.buttons["workouts-look-over"].firstMatch)
        reach(app.buttons["workouts-start-plan"].firstMatch)
        XCTAssertTrue(find(text(containing: "Your plan has started")), "It didn't start.")
    }
}
