import XCTest

/// Email, from the pretend mailbox (`MailSeed`): invented senders and messages, signed in to nothing and with
/// no request sent. What each flow checks is that nothing happens without a tap (AGENTS.md rule 4).
final class MailFlowTests: FlowTestCase {
    /// A date in an email waits: it is on Home and on its own screen, Add opens a form rather than adding it, a
    /// forged sender is warned about, a one-time code is never offered, and Skip puts one away.
    @MainActor
    func testADateInAnEmailWaitsForAdd() throws {
        try launch(arguments: ["-InglenookSeedMail"])
        let waiting = app.buttons["home-mail-dates"].firstMatch
        XCTAssertTrue(find(waiting), "Home doesn't say there are dates in email.")
        snap("Dates in email, on Home")
        waiting.tap()
        XCTAssertTrue(app.navigationBars["Dates in your email"].waitForExistence(timeout: 5), "Home doesn't open the dates.")

        let gala = text(containing: "Club gala entries")
        XCTAssertTrue(find(gala), "The reminder in an email isn't offered.")
        XCTAssertTrue(find(text(containing: "Year 3 trip to the farm")), "The school's trip isn't offered.")
        XCTAssertTrue(text(containing: "From office@riverside-school.example.com").exists, "The suggestion doesn't say who sent it.")
        XCTAssertFalse(text(containing: "482913").exists, "A one-time code was shown.")
        snap("Dates waiting")

        let add = app.buttons["Add event"].firstMatch
        XCTAssertTrue(find(add), "The trip has no Add.")
        add.tap()
        let title = app.textFields.matching(NSPredicate(format: "value CONTAINS %@", "Year 3 trip to the farm")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Add doesn't open the form filled in.")
        snap("The form Add opens")
        app.buttons["Cancel"].firstMatch.tap()
        let discard = app.buttons["Discard changes"].firstMatch
        if discard.waitForExistence(timeout: 2) { discard.tap() }
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(findAbove(text(containing: "Year 3 trip to the farm")), "Cancelling the form lost the suggestion.")

        XCTAssertTrue(find(text(containing: "looks like riverside-school.example.com")), "A lookalike sender has no warning.")
        snap("A forged sender")

        XCTAssertTrue(findAbove(gala))
        let skip = app.buttons["Skip"].firstMatch
        XCTAssertTrue(find(skip))
        skip.tap()
        XCTAssertTrue(gala.waitForNonExistence(timeout: 5), "Skip doesn't put the first one away.")
    }

    /// Clean up asks for Read and write only when something is to be archived, archives nothing until the batch
    /// is agreed to, and puts it back. An unsubscribe names the host first.
    @MainActor
    func testArchivingWaitsForApproval() throws {
        try launch(arguments: ["-InglenookSeedMail", "-InglenookOpenSettings", "mailcleanup"])
        XCTAssertTrue(text(containing: "17 newsletters from 3 senders").waitForExistence(timeout: 10), "Clean up doesn't count the newsletters.")
        let garden = app.buttons["newsletter-<news.garden-news.example.org>"].firstMatch
        XCTAssertTrue(find(garden))
        garden.tap()
        let archive = app.buttons["mail-archive"].firstMatch
        XCTAssertFalse(archive.exists, "Archive is offered at Read only.")
        let allow = app.buttons["mail-allow-archiving"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 5), "Nothing says archiving needs Read and write.")
        snap("Read only, with one sender ticked")
        allow.tap()
        XCTAssertTrue(archive.waitForExistence(timeout: 5), "Read and write doesn't bring Archive.")
        XCTAssertTrue(archive.label.contains("Archive 6 emails"))

        archive.tap()
        let yes = app.buttons["Archive them"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "Archive doesn't ask first.")
        XCTAssertTrue(garden.exists, "It was archived before the yes.")
        snap("Archive asks first")
        yes.tap()
        XCTAssertTrue(garden.waitForNonExistence(timeout: 5), "The batch is still there.")
        XCTAssertTrue(text(containing: "Archived 6 emails").waitForExistence(timeout: 5))
        snap("Archived, with Undo")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(garden.waitForExistence(timeout: 5), "Undo doesn't put them back.")

        let leave = app.buttons["Unsubscribe from Garden News"].firstMatch
        XCTAssertTrue(find(leave), "A sender with one-click has no Unsubscribe.")
        leave.tap()
        XCTAssertTrue(app.staticTexts["garden-news.example.org"].firstMatch.waitForExistence(timeout: 5), "The sheet doesn't name the host.")
        snap("Before an unsubscribe")
        app.buttons["unsubscribe-send"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Asked garden-news.example.org to unsubscribe you").waitForExistence(timeout: 5))
        snap("Unsubscribed")
    }

    /// A build with no Google client id doesn't offer Gmail. Its page, if something opens it, says why it can't be used.
    @MainActor
    func testABuildWithNoClientIdDoesNotOfferIt() throws {
        try launch()
        openSettings("connections")
        reach(app.buttons["connections-photosAndPost"].firstMatch)
        XCTAssertTrue(find(app.buttons["connection-photos"].firstMatch, swipes: 8), "Connections has no row for a source beside it.")
        XCTAssertFalse(app.buttons["connection-gmail"].exists, "Gmail is offered with nothing to sign in to.")
        app.terminate()
        try launch(arguments: ["-InglenookOpenSettings", "gmail"])
        let choice = button(startingWith: "Inglenook may")
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "Gmail's screen didn't open.")
        XCTAssertFalse(choice.isEnabled, "Gmail can be switched on with nothing to sign in to.")
        XCTAssertTrue(text(containing: "Not set up in this build").exists, "Gmail doesn't say beside the choice that it isn't set up.")
        XCTAssertFalse(app.buttons["gmail-sign-in"].exists)
        snap("Gmail, not set up")
    }

    /// "Has the school emailed about the trip?" is answered here from the pretend mailbox, with no brain.
    @MainActor
    func testAQuestionAboutAnEmailIsAnsweredWithNoBrain() throws {
        try launch(arguments: ["-InglenookSeedMail"])
        open("Ask")
        type("Has the school emailed about the trip?", into: growingField)
        // With no AI the bar is Quick add, which has Ask for a line that asks something.
        let ask = app.buttons["quick-add-ask"].firstMatch
        XCTAssertTrue(find(ask), "Quick add has no way to ask.")
        ask.tap()
        XCTAssertTrue(text(containing: "Year 3 trip to the farm").waitForExistence(timeout: 10), "The email isn't named in the answer.")
        snap("Answered from email")
    }
}
