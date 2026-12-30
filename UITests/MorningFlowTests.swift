import XCTest

/// Emails that came by themselves (`EmailsSeed`), and the headlines and podcast after a spoken morning (`NewsSeed`).
/// Everything is invented, no server is asked and no other app is opened.
final class MorningFlowTests: FlowTestCase {
    /// An email is one line on Home. A tap opens it, and the date in it waits for Add.
    @MainActor
    func testAnEmailThatCameWaitsForATap() throws {
        try launch(arguments: ["-InglenookSeedToday", "-InglenookSeedEmails", "-InglenookConversationFirst", "YES"])
        let card = app.buttons["home-saved-emails"].firstMatch
        XCTAssertTrue(find(card), "Home doesn't say an email came.")
        XCTAssertFalse(text(containing: "Ballet show").exists, "It says what is in it before it is opened.")
        snap("Emails, on Home")
        card.tap()
        XCTAssertTrue(find(text(containing: "Ballet show"), swipes: 15), "The email isn't on the sheet.")
        XCTAssertTrue(find(text(containing: "office@riverside-school.example.com")), "It doesn't say who sent it.")
        XCTAssertTrue(find(text(containing: "New lockers"), swipes: 15), "One with no date isn't shown.")
        snap("Emails, opened")
        let skip = app.buttons["emails-skip-rest"].firstMatch
        XCTAssertTrue(find(skip, swipes: 5))
        skip.tap()
        XCTAssertFalse(text(containing: "New lockers").waitForExistence(timeout: 2), "Skip the rest left something.")
    }

    /// A bill in an email opens Bills' own form, filled in, and nothing is added before its Add.
    @MainActor
    func testABillInAnEmailFillsTheBillForm() throws {
        try launch(arguments: ["-InglenookSeedEmails", "-InglenookOpenSettings", "emailsfound"])
        XCTAssertTrue(find(text(containing: "Quayside Energy"), swipes: 15), "The bill isn't on the sheet.")
        XCTAssertTrue(text(containing: "Inglenook can't check who sent this").exists, "It doesn't say nobody checked the sender.")
        let add = app.buttons["Add to Bills"].firstMatch
        XCTAssertTrue(find(add, swipes: 5))
        snap("A bill in an email")
        add.tap()
        XCTAssertTrue(app.navigationBars["New bill or renewal"].waitForExistence(timeout: 10), "The form didn't open.")
        XCTAssertTrue(text(containing: "The email says £84.20").exists, "The form doesn't say the amount.")
        snap("The bill form, filled in")
    }

    /// A renewal that is in Bills already is offered as a change.
    @MainActor
    func testARenewalThatIsThereIsChanged() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBills", "-InglenookSeedEmails", "-InglenookOpenSettings", "emailsfound"])
        XCTAssertTrue(find(text(containing: "Already in Bills"), swipes: 15), "It doesn't say it is there already.")
        snap("A renewal that is there")
    }

    /// What Siri handed over is one line on Home. A tap opens it, and Add has every field in the form.
    @MainActor
    func testDetailsFromSiriFillTheForm() throws {
        try launch(arguments: ["-InglenookSeedToday", "-InglenookSeedDetails", "-InglenookConversationFirst", "YES"])
        let card = app.buttons["home-saved-details"].firstMatch
        XCTAssertTrue(find(card), "Home doesn't say something is waiting.")
        XCTAssertFalse(text(containing: "Ballet dress-up day").exists, "It says what it is before it is opened.")
        snap("Details from Siri, on Home")
        card.tap()
        XCTAssertTrue(find(text(containing: "Ballet dress-up day")), "The details aren't on the sheet.")
        XCTAssertTrue(find(text(containing: "Wear: fairy outfit, wings.")), "It doesn't say what to wear.")
        snap("Details from Siri, opened")
        let reminder = app.buttons["Add as a reminder"].firstMatch
        XCTAssertTrue(find(reminder), "It can't be a reminder.")
        let add = app.buttons["Add event"].firstMatch
        XCTAssertTrue(find(add))
        add.tap()
        XCTAssertTrue(app.textFields["Title"].firstMatch.waitForExistence(timeout: 10), "The form didn't open.")
        XCTAssertEqual(app.textFields["Title"].firstMatch.value as? String, "Ballet dress-up day")
        XCTAssertEqual(app.textFields["Location"].firstMatch.value as? String, "Town Hall")
        snap("The form, filled in")
    }

    /// The guide says whether it works, has each address to copy, and offers the test.
    @MainActor
    func testTheGuideSaysWhetherItWorks() throws {
        try launch(arguments: ["-InglenookSeedEmails", "-InglenookOpenSettings", "emails"])
        XCTAssertTrue(text(containing: "Working: last one came today at 09:12").waitForExistence(timeout: 10), "It doesn't say that it works.")
        let copy = app.buttons["Copy Riverside School's address"].firstMatch
        XCTAssertTrue(find(copy))
        copy.tap()
        XCTAssertTrue(app.buttons["Copied Riverside School"].waitForExistence(timeout: 5))
        XCTAssertTrue(find(app.buttons["emails-open-shortcuts"].firstMatch), "Nothing opens Shortcuts.")
        snap("The steps")
        XCTAssertTrue(find(app.buttons["emails-test"].firstMatch), "There is no test to send.")
        snap("The test")
    }

    /// Good morning has the day first, then the BBC's headlines by name, with the upsetting one left out and said so.
    @MainActor
    func testTheHeadlinesFollowTheDay() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedToday", "-InglenookSeedNews"])
        open("Ask")
        type("Good morning", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "Good morning. It's ").waitForExistence(timeout: 10), "The day isn't said.")
        XCTAssertTrue(find(text(containing: "From the BBC")), "The BBC isn't named.")
        XCTAssertTrue(find(app.buttons["Harbour bridge opens a year early"].firstMatch), "A headline isn't there to open.")
        // Children are taken to be up from 05:00 to 21:00.
        if (5..<21).contains(Calendar.current.component(.hour, from: Date())) {
            XCTAssertFalse(text(containing: "motorway crash").exists, "An upsetting one was shown.")
        }
        XCTAssertTrue(find(app.buttons["Play Today in Focus"].firstMatch), "There is nothing to play next.")
        snap("The day, the headlines and a podcast")
    }

    /// Off, it says so and asks nobody.
    @MainActor
    func testTheNewsIsOffToStartWith() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedToday"])
        open("Ask")
        type("What's the news?", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "News headlines is off").waitForExistence(timeout: 10))
        snap("News headlines, off")
    }

    /// A podcast is added with a tap, and a link to anywhere else is refused.
    @MainActor
    func testChoosingWhatToPlay() throws {
        try launch(arguments: ["-InglenookSeedNews", "off", "-InglenookOpenSettings", "thenplay"])
        let add = app.buttons["Add Today in Focus"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 5), "It is still offered.")
        XCTAssertTrue(text(containing: "Today in Focus").exists, "It isn't on the list.")
        type("https://bad.example/podcast/id123456789", into: growingField)
        app.buttons["Add podcast"].firstMatch.tap()
        XCTAssertTrue(find(text(containing: "Paste a link from Apple Podcasts")), "Another site's link was taken.")
        snap("Then play")
    }
}
