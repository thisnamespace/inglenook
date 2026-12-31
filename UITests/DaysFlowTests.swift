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
        XCTAssertTrue(find(text(containing: "calendar: Ballet")), "The class in the calendar wasn't found.")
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

    /// What one parent was sent goes in the calendar both have, which is named, with who sees it, before it is saved.
    @MainActor
    func testTellTheFamilyOpensInTheirCalendar() throws {
        try launch(arguments: ["-InglenookSeedMail", "-InglenookSeedToday", "-InglenookSeedDays", "-InglenookOpenSettings", "maildates"])
        XCTAssertTrue(find(text(containing: "Goes in Home. Anyone you share Home with")), "It doesn't say which calendar, and who sees it.")
        let tell = app.buttons["tell-the-family"].firstMatch
        XCTAssertTrue(find(tell))
        snap("Tell the family")
        tell.tap()
        XCTAssertTrue(app.navigationBars["New event"].waitForExistence(timeout: 5), "The form didn't open to be saved.")
        snap("The form, in the family's calendar")
    }

    /// An email with a different time from the calendar's says both, and where each came from, and changes nothing
    /// by itself.
    @MainActor
    func testADifferentTimeIsSaidAndOffered() throws {
        try launch(arguments: Self.seed + ["-InglenookSeedMail", "days", "-InglenookOpenSettings", "maildates"])
        let differs = text(containing: "This says 10:30, from an email from office@riverside-school.example.com")
        XCTAssertTrue(find(differs), "The two times aren't both said.")
        XCTAssertTrue(differs.label.contains("10:00"), "The calendar's own time isn't said beside it.")
        snap("Two times, and where each came from")
        let change = app.buttons["Change Science Museum"].firstMatch
        XCTAssertTrue(find(change))
        change.tap()
        let notes = NSPredicate(format: "value CONTAINS %@", "Be there by 10:15")
        XCTAssertTrue(find(app.textViews.matching(notes).firstMatch) || find(app.textFields.matching(notes).firstMatch),
                      "When to be there didn't move with it.")
        XCTAssertTrue(app.buttons["Save"].firstMatch.isEnabled, "The change can't be saved.")
        snap("The form, at the new time")
    }

    /// An appointment that is yours alone says on its own screen what the family sees instead, and shows exactly that
    /// before anything changes. The day shows it once.
    @MainActor
    func testTheFamilySeesDoctorInstead() throws {
        try launch(arguments: Self.seed + ["-InglenookOpenTab", "Today", "-InglenookTodayDay", "2", "-InglenookOpenEvent"])
        XCTAssertTrue(text(containing: "Fertility clinic").waitForExistence(timeout: 10), "The day's own event didn't open.")
        let row = app.buttons["show-family-as"].firstMatch
        XCTAssertTrue(find(row), "Its screen doesn't say what the family sees.")
        XCTAssertTrue(row.label.contains("Doctor"))
        snap("What the family sees, on the event")
        row.tap()
        XCTAssertTrue(app.navigationBars["Show the family as"].waitForExistence(timeout: 5))
        XCTAssertTrue(find(text(containing: "Never the real title")), "It doesn't say what they never get.")
        snap("Show the family as")
        // Everyone, in Calendar, is for everyone, and has only the plain one. An old name still opens it.
        app.terminate()
        try launch(arguments: Self.seed + ["-InglenookOpenTab", "Board"])
        XCTAssertFalse(text(containing: "Fertility clinic").waitForExistence(timeout: 3), "Everyone shows the real one.")
    }

    /// "Good morning" is answered by plain code with the day, whatever brain there is: who is where and what to bring,
    /// and nothing that is Only me.
    @MainActor
    func testGoodMorningSaysTheDay() throws {
        try launch(brain: .scripted, arguments: Self.seed)
        open("Ask")
        type("Good morning", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "Good morning. It's ").waitForExistence(timeout: 10), "The day isn't said.")
        XCTAssertFalse(text(containing: "Fertility").exists, "Something Only me was said.")
        snap("Good morning")
    }

    /// The evening's screen says when the phone goes quiet, and names what still comes.
    @MainActor
    func testQuietEveningsNameWhatStillComes() throws {
        try launch(arguments: Self.seed + ["-InglenookOpenSettings", "evenings"])
        XCTAssertTrue(text(containing: "Go quiet at").waitForExistence(timeout: 10))
        XCTAssertTrue(find(text(containing: "Are the bins out?")), "A check-in set for the evening isn't named.")
        XCTAssertTrue(find(text(containing: "To get ready: Ballet")) || find(text(containing: "Starts with Ballet")), "Tonight's line isn't shown.")
        snap("Evenings")
    }

    /// The sitter's sheet fills the screen with nothing else to tap, and finishing with it locks Inglenook.
    @MainActor
    func testTheSittersSheetLeadsNowhereButTheLock() throws {
        try launch(arguments: Self.seed + ["-InglenookOpenSettings", "sitter"])
        let show = app.buttons["sitter-show"].firstMatch
        XCTAssertTrue(find(show))
        snap("The sitter's sheet, to fill in")
        show.tap()
        XCTAssertTrue(text(containing: "Allergic to: nuts").waitForExistence(timeout: 5), "The allergy isn't on it.")
        XCTAssertEqual(app.buttons.count, 1, "There is more than one thing to tap.")
        XCTAssertFalse(app.tab("Settings").exists, "The tabs can be reached.")
        snap("Only the sitter's sheet")
        // One tap by a child would end it, so it asks, and staying leaves the sheet as it was.
        app.buttons["sitter-finished"].firstMatch.tap()
        XCTAssertTrue(app.alerts["Lock Inglenook?"].waitForExistence(timeout: 5), "Finished doesn't ask first.")
        app.buttons["Keep the sheet open"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Allergic to: nuts").waitForExistence(timeout: 5), "The sheet went.")
        app.buttons["sitter-finished"].firstMatch.tap()
        app.alerts["Lock Inglenook?"].buttons["Lock"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Inglenook is locked").waitForExistence(timeout: 5), "Finishing with it doesn't lock Inglenook.")
    }
}
