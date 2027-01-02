import XCTest

/// Every screen can be left: one button, at the top left, that is always there. The rule itself is read from the
/// source by `WayOutTests`, and these tap it.
extension FlowTests {
    private static let home = ["-InglenookSeedBoard", "-InglenookSeedExtras"]

    /// The sheets that open by themselves for a test, each with its seed: the button is there, takes a tap, and the
    /// screen goes. At the usual text size and the largest.
    @MainActor
    func testEveryScreenCanBeLeft() throws {
        let screens: [(name: String, title: String, seed: [String])] = [
            ("statement", "Bank statement", ["-InglenookSeedBills", "-InglenookSeedMonths"]),
            ("cookerybook", "From a cookery book", ["-InglenookSeedRecipePages"]),
            ("pastelist", "Paste a list", ["-InglenookSeedFavourites"]),
            ("newaim", "New aim", ["-InglenookSeedAims"]),
            ("newfirst", "A first", ["-InglenookSeedFirsts"]),
            ("newquestion", "A question", ["-InglenookSeedFirsts"]),
            ("newbook", "Add a book", ["-InglenookSeedBooks"]),
            ("newstory", "A story", ["-InglenookSeedStories"]),
            ("replace", "Change it", ["-InglenookSeedHouse"]),
            ("bins", "Bins", ["-InglenookSeedHouse"])
        ]
        for size in [nil, "UICTContentSizeCategoryAccessibilityXXXL"] {
            for screen in screens {
                let text = size.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []
                try launch(arguments: ["-InglenookSeedBoard"] + screen.seed + text + ["-InglenookOpenSettings", screen.name])
                let bar = app.navigationBars[screen.title].firstMatch
                XCTAssertTrue(bar.waitForExistence(timeout: 10), "\(screen.title) didn't open.")
                let out = app.buttons["way-out"].firstMatch
                XCTAssertTrue(out.waitForExistence(timeout: 5) && out.isHittable, "\(screen.title) has no way out in reach.")
                XCTAssertTrue(out.isEnabled, "\(screen.title)'s way out is turned off.")
                XCTAssertLessThan(out.frame.midX, app.frame.midX, "\(screen.title)'s way out isn't at the left.")
                snap("\(screen.title)\(size == nil ? "" : ", largest text")")
                out.tap()
                // Recipes not saved yet, or a list pasted, are asked about first.
                for answer in ["Don't save", "Discard changes"] {
                    let button = app.buttons[answer].firstMatch
                    if button.waitForExistence(timeout: 1) { button.tap() }
                }
                XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "\(screen.title) didn't go.")
            }
        }
    }

    /// The sheets from Calendar's menu, and You from your face, upright and on its side.
    @MainActor
    func testCalendarsSheetsAndYouCanBeLeft() throws {
        try launch(arguments: Self.home)
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        for side in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = side
            openTab("Calendar")
            for entry in ["Find a time", "Share the day", "Go to date"] {
                let menu = app.buttons["calendar-menu"].firstMatch
                XCTAssertTrue(menu.waitForExistence(timeout: 8), "Calendar isn't on show.")
                menu.tap()
                let item = app.buttons[entry].firstMatch
                XCTAssertTrue(item.waitForExistence(timeout: 5), "Calendar's menu has no \(entry).")
                item.tap()
                leave(entry)
            }
            openTab("Home")
            app.buttons["home-face"].firstMatch.tap()
            leave("You")
        }
    }

    @MainActor
    private func leave(_ title: String) {
        let bar = app.navigationBars[title].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "\(title) didn't open.")
        let out = bar.buttons["way-out"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout: 5) && out.isHittable, "\(title) has no way out in reach.")
        out.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "\(title) didn't go.")
    }

    /// Bills on Home has Back at the top left, named Home, and so does the conversation. Tapping Home's tab does the same.
    @MainActor
    func testHomeHasAWayBackToTheDay() throws {
        try launch(brain: .scripted, arguments: Self.home + ["-InglenookSeedBills", "-InglenookStageShow", "bills"])
        let back = app.buttons["way-out"].firstMatch
        XCTAssertTrue(app.navigationBars["Bills and renewals"].waitForExistence(timeout: 8), "Home isn't on bills.")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Bills on Home has no Back.")
        XCTAssertEqual(back.label, "Back to Home")
        snap("Bills on Home, with Back")
        back.tap()
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 5), "Back doesn't lead to the day.")
        XCTAssertFalse(back.exists, "The day has a Back to itself.")

        // An iPad has the conversation beside the day.
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        app.buttons["home-conversation"].firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "The conversation has no Back.")
        XCTAssertEqual(back.label, "Back to Home")
        snap("The conversation, with Back")
        back.tap()
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 5), "Back doesn't lead to the day.")

        app.buttons["home-conversation"].firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        app.tab("Home").tap()
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 5), "Tapping Home's tab doesn't lead to the day.")
    }

    /// Send puts the keyboard away, so the tabs are in reach again.
    @MainActor
    func testSendPutsTheKeyboardAway() throws {
        try launch(brain: .scripted, arguments: Self.home)
        if UIDevice.current.userInterfaceIdiom == .phone { app.buttons["home-conversation"].firstMatch.tap() }
        type("What's on this week?", into: growingField)
        app.buttons["ask-send"].firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard stayed up after Send.")
    }

    /// A form half filled in as the phone locked comes back on what was typed, and still asks. With no tab kept, it is over
    /// Home's day.
    @MainActor
    func testWhatWasTypedComesBackAfterALock() throws {
        try launch(arguments: Self.home + ["-InglenookComeBack", "nextweek"])
        let bar = app.navigationBars["Next week"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "The form didn't come back.")
        let typed = app.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@", "Fewer clubs")).firstMatch
        XCTAssertTrue(typed.waitForExistence(timeout: 5), "What was typed didn't come back.")
        snap("Put back after a lock")
        discardForm()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        XCTAssertTrue(homeHeadline.exists, "It didn't come back over the day.")
    }

    /// An event being added from Calendar comes back over Calendar, once.
    @MainActor
    func testAFormComesBackOverItsOwnTab() throws {
        try launch(arguments: Self.home + ["-InglenookComeBack", "event", "-InglenookComeBackTo", "Calendar"])
        let bar = app.navigationBars["New event"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "The form didn't come back.")
        let typed = app.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@", "Swimming gala")).firstMatch
        XCTAssertTrue(typed.waitForExistence(timeout: 5), "What was typed didn't come back.")
        snap("Put back over Calendar")
        discardForm()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["calendar-menu"].firstMatch.waitForExistence(timeout: 5), "It didn't come back over Calendar.")
        XCTAssertTrue(app.tab("Calendar").isSelected, "Calendar isn't the tab in front.")
        XCTAssertFalse(bar.waitForExistence(timeout: 2), "The form opened a second time.")
    }

    /// The shopping list comes back on Everyday's own pages: Back leads to Everyday, its title is the size it is when it is
    /// opened by hand, and Home has none.
    @MainActor
    func testTheShoppingListComesBackInEveryday() throws {
        try launch(arguments: Self.home + ["-InglenookComeBack", "shopping", "-InglenookComeBackTo", "Everyday"])
        let bar = app.navigationBars["Shopping list"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "The shopping list didn't come back.")
        XCTAssertTrue(app.tab("Everyday").isSelected, "Everyday isn't the tab in front.")
        Thread.sleep(forTimeInterval: 1)
        let height = bar.frame.height
        snap("The shopping list, put back in Everyday")
        goBack()
        XCTAssertTrue(app.buttons["place-toDo"].firstMatch.waitForExistence(timeout: 5), "Back doesn't lead to Everyday.")
        XCTAssertFalse(bar.exists, "The shopping list opened twice.")
        let everyday = app.navigationBars["Everyday"].firstMatch
        Thread.sleep(forTimeInterval: 1)
        let everydayHeight = everyday.frame.height
        open("Shopping list")
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(bar.frame.height, height, accuracy: 1, "Its title isn't the size it is when opened by hand.")
        // A pushed page's title sits in the bar, about 54 points high, with no gap under it.
        XCTAssertLessThan(height, 80, "Its title leaves a gap at the top.")
        // Everyday's own bar is one height, whatever it was left for.
        goBack()
        for place in ["money", "meals"] {
            let row = app.buttons["place-\(place)"].firstMatch
            XCTAssertTrue(find(row), "Everyday has no \(place).")
            row.tap()
            XCTAssertTrue(everyday.waitForNonExistence(timeout: 5), "\(place) didn't open.")
            goBack()
            XCTAssertTrue(everyday.waitForExistence(timeout: 5), "Back from \(place) doesn't lead to Everyday.")
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(everyday.frame.height, everydayHeight, accuracy: 1, "Everyday's bar changed height after \(place).")
        }
        openTab("Home")
        XCTAssertTrue(homeHeadline.waitForExistence(timeout: 5), "Home isn't on the day.")
        XCTAssertFalse(bar.exists, "The shopping list is on Home too.")
    }

    /// Something typed is never dropped without a word, and Save says what is missing.
    @MainActor
    func testAFormAsksBeforeItDropsWhatWasTyped() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedHouse", "-InglenookOpenSettings", "replace"])
        let bar = app.navigationBars["Change it"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "The form didn't open.")
        type(" for the fridge", into: growingField)
        app.buttons["way-out"].firstMatch.tap()
        let keep = app.buttons["Keep editing"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "Cancel dropped what was typed without asking.")
        snap("Discard what you changed?")
        keep.tap()
        XCTAssertTrue(bar.exists, "Keep editing left the form.")
        discardForm()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "Discard changes didn't leave the form.")

        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBooks", "-InglenookOpenSettings", "newbook"])
        XCTAssertTrue(app.navigationBars["Add a book"].waitForExistence(timeout: 10), "The form didn't open.")
        app.buttons["form-save"].firstMatch.tap()
        dismissAlert("Give the book a title.")
        XCTAssertTrue(app.navigationBars["Add a book"].exists, "Save left the form with nothing saved.")
    }

    /// The recovery code is shown once. Closed without saying it was kept, Money lock says so and makes a new one.
    @MainActor
    func testARecoveryCodeNotKeptIsOfferedAgain() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBills"])
        open("Money")
        reach(button(startingWith: "Money lock"))
        reach(app.buttons["Set up the lock"].firstMatch)
        type("482915", into: app.secureTextFields["PIN"].firstMatch)
        app.buttons["Next"].firstMatch.tap()
        dismissAlert("Type it again in the second box.")
        type("482915", into: app.secureTextFields["PIN again"].firstMatch)
        app.buttons["Next"].firstMatch.tap()
        let code = app.staticTexts["recovery-code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 15), "No recovery code was shown.")
        let first = code.label
        app.buttons["way-out"].firstMatch.tap()
        XCTAssertTrue(code.waitForNonExistence(timeout: 5), "The code can't be closed.")

        XCTAssertTrue(text(containing: "You haven't said you kept your recovery code").waitForExistence(timeout: 5), "Money lock says nothing of it.")
        snap("A recovery code not kept")
        reach(app.buttons["money-new-code"].firstMatch)
        XCTAssertTrue(code.waitForExistence(timeout: 10), "No new code was shown.")
        XCTAssertNotEqual(code.label, first, "It is the same code.")
        let kept = app.switches["I've kept it somewhere safe"].firstMatch
        XCTAssertTrue(find(kept, swipes: 6))
        let knob = kept.switches.firstMatch
        (knob.exists ? knob : kept).tap()
        app.buttons["way-out"].firstMatch.tap()
        XCTAssertTrue(text(containing: "You haven't said you kept").waitForNonExistence(timeout: 5), "It still says so once it was kept.")

        // The recovery code's box has a way back to the PIN.
        reach(app.buttons["Lock now"].firstMatch)
        reach(app.buttons["Unlock"].firstMatch)
        reach(app.buttons["Use the recovery code"].firstMatch)
        XCTAssertTrue(app.buttons["money-use-secret"].firstMatch.waitForExistence(timeout: 5), "There is no way back to the PIN.")
        app.buttons["money-use-secret"].firstMatch.tap()
        XCTAssertTrue(app.secureTextFields["PIN"].firstMatch.waitForExistence(timeout: 5), "The PIN didn't come back.")
    }

    /// An event opened from Home can be deleted there, after a second tap, with Undo.
    @MainActor
    func testAnEventOpenedFromHomeCanBeDeleted() throws {
        // The next full hour is tomorrow's in the last hour of the day, and Home's day is today.
        try XCTSkipIf(Calendar.current.component(.hour, from: Date()) == 23, "No full hour is left today.")
        try launch()
        turnOn("Calendars")
        let title = unique("Swimming")
        addEvent(title)
        open("Home")
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'home-event' AND label CONTAINS %@", title)).firstMatch
        reach(row)
        reach(app.buttons["Delete event"].firstMatch)
        let alert = app.alerts["Delete \(title)?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Delete did not ask first.")
        snap("Delete, from Home")
        alert.buttons["Delete event"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 5), "Deleting offers no Undo.")
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "The event is still there after Delete.")
    }

    /// Any day at all is reached from Calendar, whichever way it is shown, and opens on Day.
    @MainActor
    func testCalendarGoesToADateFromAnyView() throws {
        try launch(arguments: Self.home)
        for shows in ["Week", "Everyone"] {
            open(shows)
            app.buttons["calendar-menu"].firstMatch.tap()
            app.buttons["Go to date"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Go to date"].waitForExistence(timeout: 5), "Go to date didn't open.")
            app.buttons["goToDate.today"].firstMatch.tap()
            XCTAssertTrue(app.buttons["day-0"].firstMatch.waitForExistence(timeout: 5), "Its Today didn't show today.")
        }
    }
}
