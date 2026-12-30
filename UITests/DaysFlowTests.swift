import XCTest

/// The days that matter (`DaysSeed`): invented events and a pretend mailbox, with nothing sent and nothing written.
/// What each flow checks is that something found is held against the calendar and still waits for a Save (rule 4).
final class DaysFlowTests: FlowTestCase {
    private static let seed = ["-InglenookSeedToday", "-InglenookSeedDays"]

    /// A dress-up day at a class that is in the calendar already is offered on that event, not as a second one.
    @MainActor
    func testWhatToWearGoesOnTheEventThatIsThere() throws {
        try launch(arguments: Self.seed + ["-InglenookSeedMail", "days", "-InglenookOpenSettings", "maildates"])
        XCTAssertTrue(find(text(containing: "Wear: fairy outfit")), "The email's outfit isn't said.")
        XCTAssertTrue(find(text(containing: "Already in your calendar: Ballet")), "The class in the calendar wasn't found.")
        snap("A dress-up day, held against the calendar")
        let add = app.buttons["Add to Ballet"].firstMatch
        XCTAssertTrue(find(add), "It isn't offered on the event that is there.")
        add.tap()
        let title = app.textFields.matching(NSPredicate(format: "value == %@", "Ballet")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "The form doesn't open on the event that is there.")
        let notes = app.textViews.matching(NSPredicate(format: "value CONTAINS %@", "Wear: fairy outfit")).firstMatch
        let field = app.textFields.matching(NSPredicate(format: "value CONTAINS %@", "Wear: fairy outfit")).firstMatch
        XCTAssertTrue(find(notes) || find(field), "What to wear isn't in the notes to save.")
        snap("The form, with what to wear")
    }
}
