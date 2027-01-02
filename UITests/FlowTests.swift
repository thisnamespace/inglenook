import XCTest

/// What a person does by hand, start to finish, the way Playwright walks a page on the web
/// projects. None of it needs a brain (AGENTS.md rule 12), so every flow runs as on a phone that
/// can't run Apple's model. Each keeps a screenshot of every step in the test report.
final class FlowTests: FlowTestCase {
    /// A day out: off until switched on, ideas for who is going, and one passed over.
    @MainActor
    func testADayOutSuitsWhoIsGoing() throws {
        try launch(arguments: ["-InglenookSeedBoard"])
        open("Days out")
        XCTAssertTrue(app.navigationBars["Days out"].waitForExistence(timeout: 5))
        let on = app.buttons["Turn on Days out"].firstMatch
        XCTAssertTrue(find(on, swipes: 6), "Days out doesn't start off.")
        on.tap()
        let look = app.buttons["Find ideas"].firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 5))
        look.tap()
        // UI tests have no home area, so it says what is missing rather than finding nothing.
        XCTAssertTrue(find(text(containing: "Inglenook doesn't know your area yet"), swipes: 6))
        snap("Days out")
    }

    /// Home (30 Dec 2026): the sentence at the top, the day and a few cards, with no menu and no plus. Your face leads
    /// to your own settings, and the conversation is one tap away.
    @MainActor
    func testHomeIsTheMomentTheDayAndAFewCards() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedExtras", "-InglenookSeedHomeDay",
                               "-InglenookHomeCalm", "morning"])
        let top = homeHeadline
        XCTAssertTrue(top.waitForExistence(timeout: 8), "Home doesn't open on the day.")
        XCTAssertTrue(top.label.hasPrefix("Leave by") && top.label.contains("for Ella's school"), "It doesn't say when to leave: \(top.label)")
        XCTAssertTrue(top.label.contains("4°, and rain by nine. Coats."), "It doesn't say the weather: \(top.label)")
        // The day is first, and a visitor who comes tomorrow is a small card under it.
        let school = app.buttons.matching(NSPredicate(format: "identifier == 'home-event' AND label CONTAINS 'School'")).firstMatch
        XCTAssertTrue(school.isHittable, "The day isn't on the first screen.")
        let visitor = app.buttons["home-visit"].firstMatch
        XCTAssertTrue(visitor.exists && visitor.frame.minY > school.frame.minY, "Something for tomorrow is over the day.")
        for gone in ["More", "Show", "Add event"] { XCTAssertFalse(app.navigationBars.buttons[gone].exists, "Home still has \(gone).") }
        XCTAssertTrue(app.buttons["home-face"].firstMatch.exists, "Home has no way to your own settings.")
        snap("Home on a school morning")
        // An iPad has the room for both: the conversation sits beside the day, with no Talk bar.
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertTrue(growingField.waitForExistence(timeout: 5), "The conversation isn't beside the day.")
            snap("The day and the conversation")
            return
        }
        XCTAssertEqual(app.buttons["home-conversation"].firstMatch.label, "Quick add", "The day has no bar.")
        app.buttons["home-conversation"].firstMatch.tap()
        XCTAssertTrue(top.waitForNonExistence(timeout: 5), "The conversation doesn't take the screen.")
        snap("The conversation")
    }

    /// What belongs to an event is in its row. The kit is ticked there, and dinner swapped there, each with Undo.
    @MainActor
    func testTheDayTicksAndSwapsWithUndo() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedHomeDay", "-InglenookHomeCalm", "day"])
        let kit = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'home-need' AND label == 'PE kit'")).firstMatch
        XCTAssertTrue(kit.waitForExistence(timeout: 8), "School has no kit in its row.")
        XCTAssertEqual(kit.value as? String, "Not done")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'home-event' AND label CONTAINS 'Robin is taking Percy'")).firstMatch.exists,
                      "Swimming doesn't say who is taking them.")
        kit.tap()
        XCTAssertEqual(kit.value as? String, "Done", "A tap doesn't tick it.")
        snap("The kit is in")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertEqual(kit.value as? String, "Not done", "Undo doesn't untick it.")

        let dinner = app.buttons["home-dinner"].firstMatch
        XCTAssertTrue(find(dinner) && dinner.label.contains("Fish pie"), "Dinner isn't in the day.")
        app.buttons["home-swap"].firstMatch.tap()
        XCTAssertTrue(text(containing: "not Fish pie").waitForExistence(timeout: 5), "Swap doesn't say what it did.")
        XCTAssertFalse(dinner.label.contains("Fish pie"), "Swap left the same dinner.")
        snap("Dinner swapped")
        app.buttons["Undo"].firstMatch.tap()
        let back = expectation(for: NSPredicate(format: "label CONTAINS 'Fish pie'"), evaluatedWith: dinner)
        wait(for: [back], timeout: 5)
    }

    /// A day with nothing on is a short screen. Its end has to come clear of the bar, and it says what is next.
    @MainActor
    func testAQuietDayScrollsToItsEnd() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedQuiet", "-InglenookSeedExtras",
                               "-InglenookHomeCalm", "day"])
        let talk = app.buttons["home-conversation"].firstMatch
        XCTAssertTrue(talk.waitForExistence(timeout: 8), "Home doesn't open on the day.")
        XCTAssertTrue(homeHeadline.label.contains("Nothing on today"), "A free day doesn't say so: \(homeHeadline.label)")
        XCTAssertTrue(app.staticTexts["Tomorrow"].firstMatch.exists, "A day with nothing on doesn't say what is on tomorrow.")
        snap("A quiet day")
        let more = app.buttons["home-more-line"].firstMatch
        if find(more) { more.tap() }
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertLessThanOrEqual(more.frame.maxY, talk.frame.minY + 1, "The end stops under the bar.")
        // What the line opens comes under it, so the end of the page is the lowest thing above the box.
        let box = talk.frame.minY
        let lowest = (app.buttons.allElementsBoundByIndex + app.staticTexts.allElementsBoundByIndex)
            .map { $0.frame.maxY }.filter { $0 <= box + 1 }.max() ?? 0
        XCTAssertGreaterThan(lowest, box - 160, "It scrolls on past the end, with nothing on screen.")
        snap("The end of a quiet day")
        // Put away from its foot, what is left is a short page, and it is all on screen.
        guard more.label == "Show less" else { return }
        more.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(more.isHittable && more.frame.maxY <= talk.frame.minY + 1, "Show less leaves nothing on screen.")
    }

    /// Holding a card says why it is there, and more, less, always or never, each with Undo and in What Home shows.
    @MainActor
    func testHoldingACardSaysWhyAndChangesHome() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedShopping"])
        let list = app.buttons["home-card-shopping"].firstMatch
        XCTAssertTrue(find(list, swipes: 10), "The shopping list isn't under more.")
        list.press(forDuration: 1.2)
        for choice in ["Why is this here?", "More of this", "Less of this", "Always show it", "Never on Home"] {
            XCTAssertTrue(app.buttons[choice].firstMatch.waitForExistence(timeout: 5), "Holding a card has no \(choice)")
        }
        snap("Holding a card")
        app.buttons["Why is this here?"].firstMatch.tap()
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS 'to buy'")).firstMatch.waitForExistence(timeout: 5), "It doesn't say why.")
        snap("Why is this here?")
        app.alerts.buttons["OK"].firstMatch.tap()

        list.press(forDuration: 1.2)
        app.buttons["Never on Home"].firstMatch.tap()
        XCTAssertTrue(list.waitForNonExistence(timeout: 5), "Never on Home leaves the card there.")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(find(list, swipes: 10) || findAbove(list), "Undo doesn't put the card back.")

        list.press(forDuration: 1.2)
        app.buttons["Always show it"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Shopping list always shows").waitForExistence(timeout: 5))
        XCTAssertTrue(findAbove(list) || find(list))
        list.press(forDuration: 1.2)
        app.buttons["What Home shows"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["What Home shows"].waitForExistence(timeout: 5), "What Home shows doesn't open.")
        openFully("What Home shows")
        let row = app.descendants(matching: .any)["home-shows-part-shopping"].firstMatch
        XCTAssertTrue(find(row), "What Home shows doesn't list the card.")
        snap("What Home shows")
    }

    /// Home as someone chose it, on a full day and on a quiet one: what they asked for is there, and what they took off isn't.
    @MainActor
    func testAChosenHomeOnAFullAndAQuietDay() throws {
        for quiet in [false, true] {
            let day = quiet ? "a quiet day" : "a full day"
            try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedHomeEdited", "-InglenookHomeCalm", "day"]
                       + (quiet ? ["-InglenookSeedQuiet"] : []))
            XCTAssertTrue(homeHeadline.waitForExistence(timeout: 8), "Home doesn't open on \(day).")
            let kept = app.buttons["home-card-daysOut"].firstMatch
            XCTAssertTrue(find(kept), "Days out isn't always there on \(day).")
            XCTAssertTrue(kept.label.contains("Find somewhere to go"), "One with nothing in it doesn't say what a tap does.")
            XCTAssertFalse(app.buttons["home-all-to-do"].exists, "The to-dos are on Home on \(day).")
            snap("A chosen home on \(day)")
            app.terminate()
        }
    }

    /// The shopping list has been opened at this time for weeks: Home puts it in front, says so once, and Undo takes it back.
    @MainActor
    func testHomeSaysWhatItLearnedAndUndoTakesItBack() throws {
        let seed = ["-InglenookSeedBoard", "-InglenookSeedQuiet", "-InglenookSeedHomeLearned", "-InglenookHomeCalm", "day"]
        try launch(arguments: seed)
        let line = app.staticTexts["home-learned"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 8), "Home doesn't say what it changed.")
        XCTAssertTrue(line.label.contains("Shopping list comes forward"), line.label)
        XCTAssertTrue(app.buttons["home-card-shopping"].firstMatch.exists, "The shopping list isn't in front.")
        snap("What Home learned")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 5), "Undo leaves the line there.")
        app.terminate()

        try launch(arguments: seed + ["-InglenookSeedHomeAsks"])
        XCTAssertTrue(line.waitForExistence(timeout: 8) && line.label.hasPrefix("Put Shopping list in front"), "At Ask me it doesn't ask.")
        snap("What Home asks")
        app.buttons["No thanks"].firstMatch.tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 5), "No thanks leaves the question there.")
    }

    /// The sentence at the top, a button where it opens something.
    @MainActor
    var homeHeadline: XCUIElement { app.descendants(matching: .any)["home-headline"].firstMatch }

    /// One bar on all five tabs, with the same words and a microphone, and the conversation in a sheet over the others.
    @MainActor
    func testEveryTabHasTheSameBar() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard"])
        for tab in ["Home", "Calendar", "Everyday", "Family", "Settings"] {
            openTab(tab)
            // An iPad has the conversation beside the day on Home, with a box of its own.
            if tab == "Home", UIDevice.current.userInterfaceIdiom == .pad { continue }
            let words = app.buttons["home-conversation"].firstMatch, talk = app.buttons["home-talk"].firstMatch
            XCTAssertTrue(words.waitForExistence(timeout: 8), "\(tab) has no bar.")
            XCTAssertEqual(words.label, "Ask or tell Inglenook")
            XCTAssertTrue(talk.exists, "\(tab) has no microphone.")
            XCTAssertEqual(talk.label, "Talk to Inglenook")
            snap("The bar on \(tab)")
            guard tab != "Home" else { continue }
            words.tap()
            let close = app.buttons["way-out"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 5), "\(tab)'s bar opens nothing.")
            snap("The conversation over \(tab)")
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 5), "Close doesn't close the conversation over \(tab).")
        }
        // And on a page opened from one, and one opened from that.
        open("To do")
        XCTAssertTrue(app.buttons["home-conversation"].firstMatch.isHittable, "A page inside Family has no bar.")
        reach(app.buttons["todo-check-ins"].firstMatch)
        XCTAssertTrue(app.buttons["home-conversation"].firstMatch.waitForExistence(timeout: 5), "A page two deep has no bar.")
        snap("The bar two pages deep")
    }

    /// With no brain there is nobody to talk to, so the bar is Quick add, on every tab alike, with no microphone.
    @MainActor
    func testWithNoBrainEveryTabHasQuickAdd() throws {
        try launch(arguments: ["-InglenookSeedBoard"])
        for tab in ["Home", "Calendar", "Everyday", "Family", "Settings"] {
            openTab(tab)
            if tab == "Home", UIDevice.current.userInterfaceIdiom == .pad { continue }
            let words = app.buttons["home-conversation"].firstMatch
            XCTAssertTrue(words.waitForExistence(timeout: 8), "\(tab) has no bar.")
            XCTAssertEqual(words.label, "Quick add")
            XCTAssertFalse(app.buttons["home-talk"].exists, "\(tab) has a microphone with no brain to talk to.")
        }
    }

    /// A first run with the home screen opens the short set-up over it (`HomeCalmFlowTests` goes through it).
    @MainActor
    func testAFirstRunOpensTheWelcomeOverHome() throws {
        try launch(arguments: ["-InglenookShowSetup", "-InglenookShowWelcome"])
        XCTAssertTrue(app.buttons["use-skip"].firstMatch.waitForExistence(timeout: 8), "The set-up doesn't open.")
        snap("Set-up over home")
    }

    /// A gift idea in a sentence, checked, kept and marked bought.
    @MainActor
    func testAGiftIdeaIsKeptAndBought() throws {
        try launch(arguments: ["-InglenookSeedBoard"])
        openPage("gifts", typing: "presents")
        XCTAssertTrue(app.navigationBars["Gift ideas"].waitForExistence(timeout: 5))
        let field = app.descendants(matching: .any)["A gift idea"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Priya would like a blue scarf")
        app.buttons["Read the idea"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Gift idea"].waitForExistence(timeout: 5))
        snap("Gift idea to check")
        // The price's number pad has no return key: Done above it puts it away (28 Dec 2026).
        let price = app.textFields["Price, if you know it"].firstMatch
        XCTAssertTrue(price.waitForExistence(timeout: 5), "The gift idea has no price.")
        price.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "No number pad came up.")
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 3), "The number pad has no Done.")
        snap("Done above the number pad")
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "Done didn't put the number pad away.")
        app.navigationBars["Gift idea"].buttons["Add"].tap()
        let person = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Priya")).firstMatch
        XCTAssertTrue(person.waitForExistence(timeout: 5), "The idea has nobody to be for.")
        person.tap()
        let bought = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "I've bought")).firstMatch
        XCTAssertTrue(bought.waitForExistence(timeout: 5))
        bought.tap()
        XCTAssertTrue(app.staticTexts["Bought and given"].waitForExistence(timeout: 5))
        snap("Gift bought")
    }

    /// Calendar's three: it opens on the week, with a way to the week after, then everyone, then one day.
    @MainActor
    func testCalendarShowsADayAWeekAndEveryone() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBills"])
        openTab("Calendar")
        XCTAssertTrue(app.staticTexts["This week"].waitForExistence(timeout: 5), "Calendar doesn't open on the week.")
        snap("The week")
        // On a large iPad, seven columns the same width, and the day chosen in full under them.
        let columns = app.buttons.matching(identifier: "week-column")
        if columns.count > 0 {
            XCTAssertEqual(columns.count, 7, "A day of the week has no card.")
            let first = columns.element(boundBy: 0), last = columns.element(boundBy: 6)
            XCTAssertEqual(first.frame.width, last.frame.width, accuracy: 1, "The days aren't the same width.")
            last.tap()
            XCTAssertTrue(last.isSelected, "A day tapped isn't the one chosen.")
            XCTAssertTrue(app.descendants(matching: .any)["week-day-chosen"].firstMatch.exists, "The day chosen isn't shown under the week.")
            snap("A day chosen in the week")
        }
        let control = app.segmentedControls.firstMatch, top = control.exists ? control.frame.minY : 0
        app.buttons["Week after"].firstMatch.tap()
        XCTAssertNotEqual(app.staticTexts["week-stepper-title"].firstMatch.label, "This week")
        // One tap back to this week, then the week before, and on to the week after again.
        let thisWeek = app.buttons["week-this"].firstMatch
        XCTAssertTrue(thisWeek.waitForExistence(timeout: 5), "Another week has no way back to this week.")
        thisWeek.tap()
        XCTAssertTrue(app.staticTexts["This week"].waitForExistence(timeout: 5), "This week didn't come back.")
        app.buttons["Week before"].firstMatch.tap()
        XCTAssertTrue(thisWeek.waitForExistence(timeout: 5), "The week before isn't on show.")
        thisWeek.tap()
        app.buttons["Week after"].firstMatch.tap()
        // The day picked in one is the day in the other two, with one way back to today, and the control doesn't move.
        let back = app.buttons["today.back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Another week has no way back to today.")
        open("Today")
        // The week after, Monday to Sunday, so today isn't in it.
        let days = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'day-[0-9]+'"))
        XCTAssertTrue(days.firstMatch.waitForExistence(timeout: 5), "Day has no week strip.")
        XCTAssertTrue(back.exists, "Day forgot the week that was on show.")
        if control.exists { XCTAssertEqual(control.frame.minY, top, accuracy: 1, "Day, Week and Everyone moves as Day opens.") }
        back.tap()
        open("Everyone")
        XCTAssertTrue(app.staticTexts["On now"].waitForExistence(timeout: 5), "Everyone doesn't show the day.")
        if control.exists { XCTAssertEqual(control.frame.minY, top, accuracy: 1, "Day, Week and Everyone moves as Everyone opens.") }
        snap("Everyone")
        // A row opens the event, and another day shows its own.
        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Next: '")).firstMatch
        reach(next)
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "A person's next thing doesn't open.")
        app.buttons["way-out"].firstMatch.tap()
        showDay(1)
        XCTAssertTrue(app.staticTexts["On now"].waitForNonExistence(timeout: 5), "Everyone is still on today.")
        snap("Everyone, tomorrow")
        back.tap()
        open("Today")
        snap("One day")
        // What it has besides, in its menu. Hear the day is only here, on Day.
        app.buttons["calendar-menu"].firstMatch.tap()
        for entry in ["Find a time", "Share the day", "Go to date", "Hear the day", "Week names"] {
            XCTAssertTrue(app.buttons[entry].firstMatch.waitForExistence(timeout: 5), "Calendar's menu has no \(entry).")
        }
        snap("Calendar's menu")
        app.buttons["Week names"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Week names"].waitForExistence(timeout: 5), "Week names doesn't open.")
    }

    /// Everyday and Family: each feature there in its usual order, a face that opens that person's page, and one search for
    /// all of it, a setting included.
    @MainActor
    func testFamilyHasEveryonePlacesAndASearch() throws {
        try launch(arguments: ["-InglenookSeedBoard"])
        // On an iPad mini the bar once hid Settings behind an arrow (2 Jan 2027).
        XCTAssertFalse(app.buttons["Next Page"].firstMatch.waitForExistence(timeout: 1), "The tabs don't all fit.")
        XCTAssertTrue(app.tab("Settings").isHittable, "Settings isn't in reach.")
        for (tab, ids) in [("Everyday", ["toDo", "shopping", "meals", "recipes", "house", "bills", "money", "tidyUp", "workouts", "healthPlan", "steps", "food"]),
                           ("Family", ["daysOut", "crafts", "stars", "aims", "storyFriends", "stories", "gifts", "collections", "firsts", "books"])] {
            openFront(tab)
            snap(tab)
            var before: XCUIElement?
            for id in ids {
                let tile = app.buttons["place-\(id)"].firstMatch
                let wasThere = tile.exists && tile.isHittable
                XCTAssertTrue(find(tile), "\(tab) has no \(id).")
                if !wasThere, before != nil { snap("\(tab), further down") }
                // Finding one can scroll the page, which moves them all, so both are read once it has stopped.
                if let before, before.exists {
                    let last = before.frame, this = tile.frame
                    XCTAssertTrue(this.minY > last.minY + 1 || this.minX > last.minX, "\(id) is out of its order: \(last), then \(this).")
                }
                before = tile
                // Two across on an iPhone and four on an iPad, never one stretched over the screen.
                XCTAssertLessThan(tile.frame.width, app.windows.firstMatch.frame.width * 0.55, "\(id) stretches across the screen.")
            }
        }
        let percy = app.buttons["face-Percy"].firstMatch
        XCTAssertTrue(findAbove(percy), "Percy has no face in Family.")
        // A tap while the page is still coming to rest only stops it, as anywhere in iOS.
        Thread.sleep(forTimeInterval: 1.5)
        percy.tap()
        XCTAssertTrue(app.buttons["person-food"].firstMatch.waitForExistence(timeout: 5), "A face doesn't open their page.")
        snap("Percy's page")
        for id in ["person-calendar", "person-stars", "person-presents", "person-collections"] {
            XCTAssertTrue(find(app.buttons[id].firstMatch), "Percy's page has no \(id).")
        }
        XCTAssertTrue(app.buttons["person-edit"].firstMatch.exists, "Percy's page has no Edit.")

        openPage("briefing", typing: "quiet")
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 5), "Looking for quiet doesn't open Notifications.")
        openPage("bills", typing: "bills")
        XCTAssertTrue(app.navigationBars["Bills and renewals"].waitForExistence(timeout: 5), "Looking for bills doesn't open them.")
    }

    /// Settings has what is just for you, then how the household is set up, and each opens its page.
    @MainActor
    func testSettingsHasOneRowForEachThing() throws {
        try launch(arguments: ["-InglenookSeedBoard"])
        let pages = [("connections", "Connections"), ("ai", "AI"), ("screens", "Screens"), ("privacy", "Privacy"),
                     ("backup", "Backup"), ("help", "Help")]
        openSettings()
        snap("Settings")
        XCTAssertTrue(app.buttons["settings-people"].firstMatch.exists, "Settings has no People and invites.")
        for id in ["matters", "notifications", "home", "look", "travel", "health", "lock"] {
            XCTAssertTrue(app.buttons["settings-you-\(id)"].firstMatch.exists || findAbove(app.buttons["settings-you-\(id)"].firstMatch), "Settings has no \(id) for you.")
        }
        XCTAssertFalse(app.buttons["settings-home"].exists, "Home Assistant shows in a build without it.")
        for (row, title) in pages {
            openSettings(row)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(title) doesn't open.")
            snap("Settings, \(title)")
        }
    }

    /// You: what only changes things for you, and the way to your own page in Family.
    @MainActor
    func testYouHasWhatIsOnlyForYou() throws {
        // Somebody is always you once Inglenook has been unlocked, which a test's never is.
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookOwner", "Sam", "-InglenookOpenTab", "You"])
        for id in ["matters", "notifications", "home", "look", "travel", "health", "private", "lock"] {
            XCTAssertTrue(find(app.buttons["you-\(id)"].firstMatch), "You has no \(id).")
        }
        snap("You")
        let lock = app.buttons["you-lock"].firstMatch
        lock.tap()
        XCTAssertTrue(app.navigationBars["Lock"].waitForExistence(timeout: 5), "Lock doesn't open.")
        goBack()
        reach(app.buttons["you-page"].firstMatch)
        XCTAssertTrue(app.buttons["person-books"].firstMatch.waitForExistence(timeout: 5), "Your page in Family doesn't open.")
        snap("Your page")
        goBack()
        XCTAssertTrue(app.descendants(matching: .any)["you-header"].firstMatch.waitForExistence(timeout: 5), "Back from your page isn't You.")
        app.buttons["way-out"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["you-header"].firstMatch.waitForNonExistence(timeout: 5), "You doesn't close.")
        XCTAssertTrue(app.tab("Home").isSelected, "Your page left the tab you were on.")
    }

    /// What matters most is picked from your face, and is first on Home after the day. A tap opens it, and Back is Home.
    @MainActor
    func testWhatMattersMostComesFirstOnHome() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOwner", "Sam", "-InglenookOpenTab", "You"])
        reach(app.buttons["you-matters"].firstMatch)
        // Down the list: looking back up it can pull the sheet closed.
        for id in ["recipes", "bills", "gifts"] { reach(app.buttons["matters-\(id)"].firstMatch) }
        let fourth = app.buttons["matters-collections"].firstMatch
        XCTAssertTrue(find(fourth), "Collections isn't there to pick.")
        XCTAssertFalse(fourth.isEnabled, "A fourth can be picked.")
        snap("What matters most")
        goBack()
        app.buttons["way-out"].firstMatch.tap()
        let recipes = app.buttons["home-pick-recipes"].firstMatch, gifts = app.buttons["home-pick-gifts"].firstMatch
        XCTAssertTrue(find(gifts), "What was picked isn't on Home.")
        snap("Home, with what matters most")
        XCTAssertLessThan(recipes.frame.minY, gifts.frame.minY, "They aren't in the order they were picked.")
        gifts.tap()
        XCTAssertTrue(app.navigationBars["Gift ideas"].waitForExistence(timeout: 5), "A pick doesn't open.")
        goBack()
        XCTAssertTrue(gifts.waitForExistence(timeout: 5), "Back from a pick isn't Home.")
    }

    /// Settings has the search Family has, and what it finds opens in Settings, wherever it lives.
    @MainActor
    func testTheSearchInSettingsStaysThere() throws {
        try launch(arguments: ["-InglenookSeedBoard"])
        for (words, id, title) in [("tidy", "tidyUp", "Tidy up"), ("calories", "food", "Food tracking"), ("invite", "people", "People and invites"), ("quiet", "briefing", "Notifications")] {
            openSettings()
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5), "Settings has no search.")
            type(words, into: search)
            let found = app.buttons["find-\(id)"].firstMatch
            XCTAssertTrue(find(found), "Looking for \(words) in Settings doesn't find it.")
            snap("Looking for \(words) in Settings")
            found.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(title) doesn't open.")
            XCTAssertTrue(app.tab("Settings").isSelected, "\(title) left Settings.")
            app.terminate()
            try launch(arguments: ["-InglenookSeedBoard"])
        }
    }

    /// The names the tabs had before still open what they were.
    @MainActor
    func testTheOldTabNamesStillOpenTheirPlace() throws {
        for (name, tab, seen) in [("Today", "Calendar", "day-0"), ("Board", "Calendar", "calendar-menu"), ("To do", "Everyday", "todo-aims"),
                                  ("Ask", "Home", "")] {
            try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenTab", name])
            XCTAssertTrue(app.tab(tab).isSelected, "\(name) doesn't open in \(tab).")
            if !seen.isEmpty { XCTAssertTrue(find(app.buttons[seen].firstMatch, swipes: 12), "\(name) doesn't open its own page.") }
            app.terminate()
        }
    }

    /// What is taken out before a brain off the device is asked: the list in Settings, with a word
    /// of the family's own added to it, and contact details that can't be set to Keep.
    @MainActor
    func testAWordOfTheFamilysOwnIsTakenOut() throws {
        try launch()
        openSettings("ai")
        let rules = button(startingWith: "What is taken out")
        XCTAssertTrue(find(rules, swipes: 8), "Settings, AI has no way to what is taken out.")
        rules.tap()
        XCTAssertTrue(app.navigationBars["What is taken out"].waitForExistence(timeout: 5))
        snap("What is taken out")
        let phones = button(startingWith: "Phone numbers")
        XCTAssertTrue(find(phones, swipes: 4))
        phones.tap()
        XCTAssertTrue(app.buttons["Always remove"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Keep"].exists, "A phone number can be set to Keep.")
        app.buttons["Always remove"].firstMatch.tap()
        let field = app.textFields["Your own word"].firstMatch
        XCTAssertTrue(find(field, swipes: 10))
        field.tap()
        field.typeText("Larch Grove\n")
        XCTAssertTrue(button(startingWith: "Larch Grove").waitForExistence(timeout: 5), "The word isn't in the list.")
        snap("A word of the family's own")
    }

    /// Bills and renewals, from Home and from Money: by date, the next one first, a price that went
    /// up, and a form that opens on one.
    @MainActor
    func testBillsAreListedByDate() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBills"])
        let coming = app.buttons["home-card-bills"].firstMatch
        XCTAssertTrue(find(coming, swipes: 10), "Home has no card for the bills.")
        XCTAssertTrue(coming.label.contains("Council tax, 2 days"), "Home doesn't say Council tax is coming up: \(coming.label)")
        XCTAssertFalse(text(containing: "£182.50").exists, "Home shows an amount.")
        snap("Coming up on Home")
        open("Money")
        let row = button(startingWith: "Bills and renewals")
        XCTAssertTrue(find(row, swipes: 10), "Money has no way into Bills and renewals.")
        row.tap()
        XCTAssertTrue(app.navigationBars["Bills and renewals"].waitForExistence(timeout: 5))
        XCTAssertTrue(text(containing: "£182.50 a month").waitForExistence(timeout: 5))
        snap("Bills and renewals")
        XCTAssertTrue(find(text(containing: "Up from £9.99 a month")), "The price that went up isn't said.")
        try auditElements(labelled: ["Council tax", "Film service", "MOT", "passport"], on: "Bills and renewals")
        XCTAssertTrue(find(text(containing: "About £")), "The list doesn't say what it comes to.")
        snap("What it comes to")
    }

    /// The money lock: a PIN of its own takes the prices off the list, a wrong one opens nothing, and
    /// the right one brings them back.
    @MainActor
    func testTheMoneyLockHidesPrices() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBills"])
        open("Money")
        reach(button(startingWith: "Money lock"))
        // At the largest text size the card above it fills more than the screen (28 Dec 2026).
        XCTAssertTrue(find(app.buttons["Set up the lock"].firstMatch, swipes: 8), "Money lock has no Set up the lock.")
        snap("Money lock")
        app.buttons["Set up the lock"].firstMatch.tap()
        type("482915", into: app.secureTextFields["PIN"].firstMatch)
        type("482915", into: app.secureTextFields["PIN again"].firstMatch)
        snap("Choosing a PIN")
        app.buttons["Next"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["recovery-code"].waitForExistence(timeout: 15), "No recovery code was shown.")
        snap("Recovery code")
        // At the largest text size the switch sits under its words and has no switch inside it to tap.
        let kept = app.switches["I've kept it somewhere safe"].firstMatch
        XCTAssertTrue(find(kept, swipes: 6), "The recovery code has no switch to say it was kept.")
        let knob = kept.switches.firstMatch
        (knob.exists ? knob : kept).tap()
        app.buttons["way-out"].firstMatch.tap()
        XCTAssertTrue(find(app.buttons["Lock now"].firstMatch, swipes: 8), "Money lock has no Lock now.")
        XCTAssertFalse(app.descendants(matching: .any)["money-code-not-kept"].exists, "It says a code that was kept wasn't.")
        app.buttons["Lock now"].firstMatch.tap()
        XCTAssertTrue(find(app.buttons["Unlock"].firstMatch, swipes: 8), "Money lock doesn't offer Unlock once locked.")
        snap("Money locked")

        open("Money")
        reach(button(startingWith: "Bills and renewals"))
        let unlock = app.buttons["money-unlock"].firstMatch
        XCTAssertTrue(unlock.waitForExistence(timeout: 5) && find(unlock), "Bills doesn't say prices are locked.")
        XCTAssertFalse(text(containing: "£").exists, "An amount shows while money is locked.")
        XCTAssertTrue(text(containing: "Council tax").exists, "The bill itself should still be listed.")
        snap("Bills with money locked")
        unlock.tap()
        type("736402", into: app.secureTextFields["PIN"].firstMatch)
        app.buttons["Unlock"].firstMatch.tap()
        XCTAssertTrue(text(containing: "That didn't open it.").waitForExistence(timeout: 15), "A wrong PIN wasn't refused.")
        type("482915", into: app.secureTextFields["PIN"].firstMatch)
        app.buttons["Unlock"].firstMatch.tap()
        XCTAssertTrue(text(containing: "£182.50 a month").waitForExistence(timeout: 15), "The right PIN didn't bring the prices back.")
        snap("Bills with money open")
    }

    /// Monthly totals: this month is so far, since the card's statement is missing, last month is whole, a
    /// budget says what is left, and What Inglenook knows lists the months and deletes them all.
    @MainActor
    func testAMonthShowsItsTotalsAndBudgets() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBills", "-InglenookSeedMonths", "-InglenookOpenSettings", "months"])
        XCTAssertTrue(app.navigationBars["Months and budgets"].waitForExistence(timeout: 8), "Months and budgets didn't open.")
        XCTAssertTrue(text(containing: "spent so far").waitForExistence(timeout: 5), "A month with a card missing doesn't say so far.")
        XCTAssertTrue(text(containing: "Puffin card has no statement in").exists, "It doesn't say which account is missing.")
        snap("This month so far")
        XCTAssertTrue(find(text(containing: "left of £400"), swipes: 8), "The food budget doesn't say what is left.")
        XCTAssertTrue(find(text(containing: "Council tax"), swipes: 8), "The bills due aren't on the month.")
        snap("Budgets and bills due")
        reach(app.buttons["money-budgets"].firstMatch)
        XCTAssertTrue(app.navigationBars["Budgets"].waitForExistence(timeout: 5))
        snap("Budgets")
        app.buttons["Cancel"].firstMatch.tap()

        openPrivacy("What Inglenook knows")
        let all = app.buttons["Delete every month and budget"].firstMatch
        XCTAssertTrue(find(all, swipes: 20), "What Inglenook knows doesn't list the monthly totals.")
        snap("Monthly totals in What Inglenook knows")
        all.tap()
        app.buttons["Delete all"].firstMatch.tap()
        XCTAssertTrue(all.waitForNonExistence(timeout: 5), "The totals are still listed after Delete all.")
    }

    /// Money has a way in from Family, and says the latest month. It is on Home only for whoever asks for it there.
    @MainActor
    func testMoneyHasItsOwnWayIn() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBills", "-InglenookSeedMonths"])
        XCTAssertFalse(app.buttons["home-card-money"].firstMatch.waitForExistence(timeout: 3), "Money is on Home unasked.")
        XCTAssertFalse(text(containing: "£").exists, "Home says an amount.")
        open("Money")
        XCTAssertTrue(app.navigationBars["Money"].waitForExistence(timeout: 5), "Family has no way into Money.")
        XCTAssertTrue(app.buttons["money-latest"].firstMatch.label.contains("£"), "Money doesn't say the latest month.")
        snap("Money")
        // Capture is off, so reading a statement says what it needs, with the switch beside it.
        reach(app.buttons["money-turn-on-capture"].firstMatch)
        XCTAssertTrue(app.buttons["money-read-statement"].firstMatch.waitForExistence(timeout: 5), "Capture didn't come on there.")
        XCTAssertTrue(findAbove(app.buttons["money-months"].firstMatch), "Money has no way to Months and budgets.")
        app.buttons["money-months"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Months and budgets"].waitForExistence(timeout: 5))
    }

    /// A statement being read when money locks: no amount stays, and unlocking puts it back as it was. Money locks when
    /// the test says, once the amount has been seen, however long that took. That it locks itself in time is in the
    /// audit of a covered statement (`testMoneysOwnScreenPassesTheAudit`).
    @MainActor
    func testAStatementIsCoveredOnceMoneyLocks() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedSpent", "-InglenookMoneyCloses", "asked", "-InglenookOpenSettings", "statement"])
        XCTAssertTrue(app.navigationBars["Bank statement"].waitForExistence(timeout: 10), "The statement didn't open.")
        XCTAssertTrue(find(text(containing: "£10.99 a month"), swipes: 8), "Apple's dearer payment isn't asked about.")
        snap("A statement being read")
        let unlock = app.buttons["money-cover-unlock"].firstMatch
        XCTAssertFalse(unlock.exists, "It is covered while money is open.")
        tellApp("com.thisnamespace.inglenook.uitest.money-closes")
        XCTAssertTrue(unlock.waitForExistence(timeout: 20), "Nothing covers the statement once money locks.")
        // Every amount goes as the cover comes up, on Money under the sheet too.
        let amounts = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '£'")).allElementsBoundByIndex.map { "\($0.label) at \($0.frame)" }
        XCTAssertEqual(amounts, [], "An amount shows once money is locked.")
        snap("The statement covered")
        unlock.tap()
        type("482915", into: app.secureTextFields["PIN"].firstMatch)
        app.buttons["money-unlock-open"].firstMatch.tap()
        XCTAssertTrue(unlock.waitForNonExistence(timeout: 15), "The right PIN didn't uncover it.")
        XCTAssertTrue(text(containing: "£10.99 a month").waitForExistence(timeout: 5), "It isn't back where it was.")
        snap("The statement back")
    }

    /// Payments saved as they were spent: the month is up to date to today and says a budget is nearly spent, the two
    /// questions are answered, one is typed by hand, and money locked shows none of it.
    @MainActor
    func testPaymentsAsYouSpendCountInTheMonth() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedSpent", "-InglenookOpenSettings", "months"])
        XCTAssertTrue(app.navigationBars["Months and budgets"].waitForExistence(timeout: 8), "Months and budgets didn't open.")
        XCTAssertTrue(text(containing: "Up to date to today").waitForExistence(timeout: 5), "The month doesn't say it's up to date.")
        XCTAssertTrue(find(text(containing: "Eating out is near its budget")), "A budget nearly spent isn't said.")
        snap("The month so far, as you spend")
        reach(app.buttons["The same payment"].firstMatch)
        XCTAssertTrue(app.buttons["The same payment"].waitForNonExistence(timeout: 5), "It's still asked about.")
        reach(app.buttons["Remove it"].firstMatch)
        XCTAssertTrue(app.buttons["Remove it"].waitForNonExistence(timeout: 5), "It's still asked about.")
        let add = app.buttons["payment-add"].firstMatch
        XCTAssertTrue(find(add, swipes: 10), "There's no way to add a payment by hand.")
        let field = app.textViews["payment-words"].firstMatch.exists ? app.textViews["payment-words"].firstMatch : app.textFields["payment-words"].firstMatch
        type("£12 at the butcher's", into: field)
        reach(add)
        XCTAssertTrue(text(containing: "Added £12 at Butcher").waitForExistence(timeout: 5), "The payment typed wasn't added.")
        snap("A payment by hand")
    }

    /// A build that came with the logos shows them with nothing switched on, and has no switch to get them.
    @MainActor
    func testLogosThatCameWithTheApp() throws {
        for came in [true, false] {
            try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "money"] + (came ? ["-InglenookSeedBundledLogos"] : []))
            XCTAssertTrue(app.navigationBars["Money"].waitForExistence(timeout: 8), "Money didn't open.")
            XCTAssertEqual(find(app.buttons["money-company-logos"].firstMatch), !came, came ? "The switch is still offered." : "There's no way to the switch.")
            app.terminate()
        }
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedBundledLogos", "-InglenookOpenSettings", "bundledlogos"])
        XCTAssertTrue(text(containing: "In this build: ").waitForExistence(timeout: 8), "The set isn't shown.")
        snap("Logos in this build")
    }

    /// A place that isn't a well-known one: its name goes on a tap, its website is shown, and only a second tap gets the logo.
    /// Everything that comes back is invented, and nothing is asked.
    @MainActor
    func testALogoForAnotherPlace() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedSpent", "-InglenookSeedPlaceLogos", "-InglenookOpenSettings", "otherlogos"])
        XCTAssertTrue(app.navigationBars["Logos for other places"].waitForExistence(timeout: 8), "The screen didn't open.")
        XCTAssertTrue(find(app.switches["coffee cart"].firstMatch), "The names aren't on the screen before they go.")
        let send = app.buttons["place-logos-send"].firstMatch
        XCTAssertTrue(find(send, swipes: 8), "There's no way to ask.")
        snap("Names to send")
        send.tap()
        let get = app.buttons["place-logos-get"].firstMatch
        XCTAssertTrue(find(get, swipes: 8), "The websites aren't shown.")
        XCTAssertTrue(text(containing: "Each site you allow sees your internet address").exists, "It doesn't say what a site learns.")
        snap("Websites to allow")
        get.tap()
        XCTAssertTrue(get.waitForNonExistence(timeout: 10), "The logos weren't kept.")
        XCTAssertTrue(findAbove(text(containing: "Got ")) || find(text(containing: "Got ")), "It doesn't say how many came.")
        snap("Logos kept")
    }

    /// A place is given a symbol and put back, and another has its photo removed and photos switched off.
    @MainActor
    func testAPlaceIsGivenAPicture() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedSpent", "-InglenookSeedLogos", "-InglenookOpenSettings", "spent"])
        XCTAssertTrue(app.navigationBars["Not on a statement yet"].waitForExistence(timeout: 8), "The payments didn't open.")
        snap("Payments with pictures and tiles")
        reach(button(startingWith: "Clothing store"))
        reach(app.buttons["place-look-choose"].firstMatch)
        reach(app.buttons["Star"].firstMatch)
        reach(app.buttons["Teal"].firstMatch)
        XCTAssertTrue(app.buttons["Teal"].firstMatch.isSelected, "The colour tapped isn't the one chosen.")
        snap("Choosing a picture")
        let save = app.buttons["place-look-save"].firstMatch
        XCTAssertTrue(findAbove(save), "There's no way to use it.")
        save.tap()
        let reset = app.buttons["place-look-reset"].firstMatch
        XCTAssertTrue(find(reset), "The picture chosen wasn't kept.")
        reset.tap()
        XCTAssertTrue(reset.waitForNonExistence(timeout: 5), "It wasn't put back.")
        app.navigationBars.buttons.firstMatch.tap()
        reach(button(startingWith: "Harbour cinema"))
        XCTAssertTrue(find(reset), "Its photo isn't there.")
        reach(app.buttons["place-look-choose"].firstMatch)
        XCTAssertTrue(find(app.buttons["place-look-photo"].firstMatch, swipes: 8), "There's no way to choose a photo.")
        snap("A photo for a place")
        let remove = app.buttons["place-look-remove-photo"].firstMatch
        reach(remove)
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5), "The photo is still there.")
        // The switch itself, at the right of its row: a tap on the words does nothing on some devices.
        let photos = app.switches["place-photos"].firstMatch
        XCTAssertTrue(findAbove(photos), "There's no switch for photos.")
        photos.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["place-look-photo"].firstMatch.waitForNonExistence(timeout: 5), "Photos are still offered with the switch off.")
    }

    /// A child's own screen, from their page in Family: today's chores, and stars traded for a reward the
    /// parents made, then put back with Undo. Face ID isn't asked for in test mode.
    @MainActor
    func testAChildTradesStarsForAReward() throws {
        try launch(arguments: ["-InglenookSeedBoard"])
        openFamily()
        app.buttons["face-Percy"].firstMatch.tap()
        reach(app.buttons["person-stars"].firstMatch)
        XCTAssertTrue(app.navigationBars["Percy's stars"].waitForExistence(timeout: 5), "Percy's screen didn't open.")
        XCTAssertTrue(text(containing: "17 stars").waitForExistence(timeout: 5), "Percy's stars aren't at the top.")
        XCTAssertTrue(find(text(containing: "Feed the fish")), "Today's chore isn't on Percy's screen.")
        snap("Percy's chores")
        try auditElements(labelled: ["17 stars", "Feed the fish"], on: "a child's chores")

        let trade = app.buttons["Trade for Choose the film"].firstMatch
        XCTAssertTrue(find(trade, swipes: 8), "Choose the film can't be traded for, with stars to spare.")
        XCTAssertFalse(app.buttons["Trade for Cinema trip"].exists, "Cinema trip can be traded for without enough stars.")
        snap("Percy's rewards")
        trade.tap()
        let agree = app.buttons["Trade 5 stars"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 5), "Trading doesn't ask first.")
        agree.tap()
        XCTAssertTrue(text(containing: "Traded 5 stars for Choose the film").waitForExistence(timeout: 5))
        snap("Traded")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Trade for Choose the film"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Traded"].exists, "Undo left the trade in the list.")
    }

    /// The sheet for two chores: a favourite chosen for the first, and Not now for the second, which stays
    /// to be chosen later. Then a new sticker, looked at before it is kept. Nothing is sent in test mode.
    @MainActor
    func testAChildPicksASticker() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedStickers", "-InglenookOpenSettings", "stickersheet"])
        XCTAssertTrue(app.buttons["Not now"].firstMatch.waitForExistence(timeout: 10), "The sheet didn't open.")
        XCTAssertTrue(text(containing: "Feed the fish").exists, "The sheet doesn't say which chore it is for.")
        snap("Choosing a sticker")
        let unicorn = app.buttons["unicorn"].firstMatch
        XCTAssertTrue(unicorn.waitForExistence(timeout: 5), "Percy's favourite isn't there.")
        unicorn.tap()
        XCTAssertTrue(text(containing: "Tidy the room").waitForExistence(timeout: 10), "The second chore didn't come next.")
        app.buttons["Not now"].firstMatch.tap()
        XCTAssertTrue(find(text(containing: "5 of 6 stickers for Cinema trip")), "The path didn't take the sticker.")
        snap("Percy's path")
    }

    @MainActor
    func testANewStickerIsLookedAtFirst() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedStickers", "-InglenookOpenSettings", "newstickers"])
        let field = app.textFields["What to draw"].firstMatch.exists ? app.textFields["What to draw"].firstMatch
                                                                     : app.textViews["What to draw"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        type("a green dinosaur", into: field)
        XCTAssertTrue(find(text(containing: "Only these words go")), "The words that go aren't shown.")
        let ask = app.buttons["Ask Claude"].firstMatch
        XCTAssertTrue(find(ask))
        ask.tap()
        let use = app.buttons["Use it"].firstMatch
        XCTAssertTrue(find(use), "There is no Use it under the drawing.")
        XCTAssertFalse(app.staticTexts["a green dinosaur"].exists, "It was kept before it was approved.")
        snap("Looking at a new sticker")
        use.tap()
        XCTAssertTrue(find(text(containing: "a green dinosaur")), "The approved sticker isn't in the list.")
    }

    /// An aim made by hand, refused while it is about eating less, then ticked off, taken back and deleted.
    @MainActor
    func testAFamilyAimIsMadeAndTicked() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "aims"])
        XCTAssertTrue(find(text(containing: "No family aims yet")), "The empty screen doesn't say so.")
        reach(app.buttons["aim-new"].firstMatch)
        let field = app.textFields["aim-title"].firstMatch.exists ? app.textFields["aim-title"].firstMatch
                                                                  : app.textViews["aim-title"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The form didn't open.")
        type("Eat less", into: field)
        let save = app.buttons["Save"].firstMatch
        save.tap()
        XCTAssertTrue(text(containing: "Family aims stay away from weight").waitForExistence(timeout: 5), "It took an aim about eating less.")
        snap("An aim that is refused")
        discardForm()

        reach(button(startingWith: "Family walks"))
        XCTAssertTrue(save.waitForExistence(timeout: 5), "An idea doesn't open the form.")
        save.tap()
        let row = button(startingWith: "Family walks, 0 of 5")
        XCTAssertTrue(findAbove(row), "The new aim isn't on the list.")
        row.tap()
        reach(app.buttons["aim-tick"].firstMatch)
        XCTAssertTrue(text(containing: "1 of 5").waitForExistence(timeout: 5), "The tick didn't count.")
        snap("Counted today")
        app.buttons["Undo today, Family walks"].firstMatch.tap()
        XCTAssertTrue(text(containing: "0 of 5").waitForExistence(timeout: 5), "Undo didn't take it back.")
        reach(app.buttons["Delete this aim"].firstMatch)
        // One tap, and Undo puts it back (agreed 2 Jan 2027).
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Deleting doesn't offer Undo.")
        XCTAssertTrue(findAbove(text(containing: "No family aims yet")), "It is still there.")
        undo.tap()
        XCTAssertTrue(findAbove(button(startingWith: "Family walks, 0 of 5")), "Undo didn't put it back.")
    }

    /// The link with the home isn't in a normal build: no row in Settings, and no source in Connections.
    @MainActor
    func testTheHomeLinkIsHidden() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "connections"])
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 8), "Connections didn't open.")
        XCTAssertFalse(text(containing: "Coming later").exists, "Connections lists something that can't be switched on.")
        reach(app.buttons["connections-homeAndDevices"].firstMatch)
        XCTAssertTrue(find(button(startingWith: "Home Assistant"), swipes: 12))
        XCTAssertFalse(find(button(startingWith: "Your home"), swipes: 12), "The link with the home shows in Connections.")
        // Sharing with the other adult, by its row's own name: Family is a tab as well. It would be at the foot, or on the way back up.
        let sharing = app.buttons["connection-family"].firstMatch
        XCTAssertFalse(sharing.exists || findAbove(sharing, swipes: 12), "A build without families lists Family.")
        XCTAssertTrue(app.buttons["connection-homeAssistant"].firstMatch.exists, "The rows of Connections have no names to look for.")
        XCTAssertFalse(text(containing: "Coming later").exists, "A group lists something that can't be switched on.")
        openSettings()
        XCTAssertFalse(find(button(startingWith: "Link this phone to your home"), swipes: 12), "The link with the home shows in Settings.")
    }

    /// Linking: whose home it is comes first, then a yes, then nothing goes until something is chosen, and what
    /// goes can be read first. The home is played on this device, so nothing is sent.
    @MainActor
    func testAHomeIsLinkedAndUnlinked() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookSeedHomeOffer", "-InglenookOpenSettings", "homelink"])
        let use = app.buttons["Use this code"].firstMatch
        XCTAssertTrue(find(use), "There is nowhere to paste a code.")
        use.tap()
        XCTAssertTrue(text(containing: "Seaview").waitForExistence(timeout: 5), "It doesn't say whose home it is.")
        snap("Is this your home?")
        app.buttons["home-link-yes"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Linked to").waitForExistence(timeout: 10), "It didn't link.")
        let meals = app.switches["Meals"].firstMatch
        XCTAssertTrue(find(meals, swipes: 8))
        XCTAssertEqual(meals.value as? String, "0", "Meals starts on.")
        meals.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        snap("Choosing what to send")
        reach(app.buttons["See exactly what goes"].firstMatch)
        XCTAssertTrue(find(text(containing: "Cottage pie")), "The meals aren't in what goes.")
        XCTAssertFalse(text(containing: "Feed the fish").exists, "A chore goes that wasn't chosen.")
        snap("Exactly what goes")
        goBack()
        reach(app.buttons["Unlink this phone"].firstMatch)
        app.buttons["Unlink"].firstMatch.tap()
        XCTAssertTrue(text(containing: "has deleted what this phone sent").waitForExistence(timeout: 10), "It didn't unlink.")
    }

    static let controlledHome = ["-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookSeedHomeLink", "-InglenookSeedHomeControl"]

    /// A light goes straight away when asked for in words, and shows as the home says it is (30 Dec 2026).
    @MainActor
    func testALightGoesStraightAway() throws {
        try launch(brain: .scripted, script: ["zebra": ["reply": "Not this."]], arguments: Self.controlledHome)
        ask("Turn off the kitchen lights", expecting: "Turned off Kitchen ceiling light and turned off Worktop lamp.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "A light waited for a tap.")
        snap("The kitchen lights, off")
    }

    /// A lock asked for in words is only a card. A tap brings Face ID, and without it nothing changes.
    @MainActor
    func testALockWaitsForATapAndFaceID() throws {
        for says in ["no", "yes"] {
            try launch(brain: .scripted, script: ["zebra": ["reply": "Not this."]], arguments: Self.controlledHome + ["-InglenookFaceID", says])
            ask("Unlock the front door", expecting: "It's on a card below.")
            XCTAssertTrue(find(text(containing: "Unlock Front door")), "The card doesn't name the door.")
            snap("The card for the front door")
            reach(app.buttons["Confirm"].firstMatch)
            let words = says == "no" ? "Face ID didn't say it was you" : "Front door is unlocked."
            XCTAssertTrue(text(containing: words).waitForExistence(timeout: 10), "After Face ID says \(says): \(words)")
            app.terminate()
        }
    }

    /// The rooms: a light at a tap, a lock behind its card, and an automation that says all of it first.
    @MainActor
    func testTheRoomsAndAnAutomation() throws {
        try launch(arguments: Self.controlledHome + ["-InglenookOpenSettings", "homecontrol"])
        reach(app.buttons["Turn off, Worktop lamp"].firstMatch)
        XCTAssertTrue(app.buttons["Turn on, Worktop lamp"].firstMatch.waitForExistence(timeout: 10), "The lamp doesn't show as off.")
        XCTAssertTrue(find(app.buttons["Unlock, Front door"].firstMatch, swipes: 12))
        app.buttons["Unlock, Front door"].firstMatch.tap()
        let yes = app.buttons["home-secure-yes"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "The lock has no card.")
        snap("The lock's card")
        yes.tap()
        XCTAssertTrue(text(containing: "Front door is unlocked.").waitForExistence(timeout: 10))

        app.terminate()
        try launch(arguments: Self.controlledHome + ["-InglenookOpenSettings", "homeautomations"])
        XCTAssertTrue(text(containing: "None yet.").waitForExistence(timeout: 10))
        reach(app.buttons["Every day at sunset: turn on Kitchen ceiling light."].firstMatch)
        let add = app.buttons["home-automation-yes"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "An idea was added without a card.")
        snap("What the automation will do")
        add.tap()
        XCTAssertTrue(app.switches["Running"].firstMatch.waitForExistence(timeout: 10), "It isn't in the list.")
    }

    /// A child's chart on their frame at home: a sticker is given and taken back, and it says whose chores these are.
    @MainActor
    func testAStickerGoesOnTheFrameAtHome() throws {
        try launch(arguments: Self.controlledHome + ["-InglenookOpenSettings", "homecharts"])
        let percy = app.buttons["Percy"].firstMatch
        XCTAssertTrue(percy.waitForExistence(timeout: 10), "Percy's chart isn't listed.")
        snap("Whose chart")
        percy.tap()
        XCTAssertTrue(text(containing: "4 of 5 stickers towards Swimming with Gran").waitForExistence(timeout: 10), "The way to the present isn't there.")
        XCTAssertFalse(text(containing: "Ella").exists, "Another child is on Percy's chart.")
        reach(app.buttons["Choose a sticker, Tidy toys"].firstMatch)
        let robot = app.buttons["robot"].firstMatch
        XCTAssertTrue(find(robot), "The stickers didn't open.")
        snap("Choosing a sticker for the frame")
        robot.tap()
        XCTAssertTrue(text(containing: "It's on the frame.").waitForExistence(timeout: 10), "The home didn't say it was done.")
        // The way to the present is over the chores.
        XCTAssertTrue(findAbove(text(containing: "All 5 stickers towards Swimming with Gran")), "The sticker isn't on the way to the present.")
        XCTAssertTrue(find(app.buttons["Take back, Tidy toys"].firstMatch), "It can't be taken back.")
        XCTAssertTrue(find(text(containing: "They aren't the ones in Reminders")), "It doesn't say which chores these are.")
        snap("Percy's chart")
    }

    /// A room is kept warm only after a tap on the sentence that says all of it, and can be ended.
    @MainActor
    func testARoomIsKeptWarmForAStay() throws {
        try launch(arguments: Self.controlledHome + ["-InglenookOpenSettings", "homestays"])
        reach(app.buttons["Keep it warm"].firstMatch)
        let yes = app.buttons["Yes, keep it warm"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "It didn't ask first.")
        snap("Keep a room warm?")
        yes.tap()
        XCTAssertTrue(text(containing: "Your home will keep it warm.").waitForExistence(timeout: 10), "The home didn't say it was done.")
        let end = button(startingWith: "End it: Spare room at 19 degrees")
        XCTAssertTrue(find(end), "The stay isn't listed.")
        end.tap()
        app.buttons["End it"].firstMatch.tap()
        XCTAssertTrue(end.waitForNonExistence(timeout: 10), "It is still kept warm.")
    }

    /// A picture is pinned from the screen that shows exactly what goes, comes down by its date, and is taken down with a tap.
    @MainActor
    func testAPictureIsPinnedAtHomeAndTakenDown() throws {
        try launch(arguments: Self.controlledHome + ["-InglenookSeedPin", "-InglenookOpenSettings", "homepins"])
        let yes = app.buttons["home-pin-yes"].firstMatch
        XCTAssertTrue(app.navigationBars["Pin a picture"].waitForExistence(timeout: 10), "The sheet didn't open.")
        XCTAssertTrue(find(text(containing: "Anyone in the room can see it.")), "It doesn't say who can see it.")
        snap("Before a picture goes up")
        let comesDown = app.switches["home-pin-comes-down"].firstMatch
        XCTAssertTrue(find(comesDown), "Its date isn't offered.")
        XCTAssertEqual(comesDown.value as? String, "1", "The date read off it isn't taken up.")
        reach(yes)
        XCTAssertTrue(text(containing: "It's up at home.").waitForExistence(timeout: 10), "The home didn't say it was up.")
        XCTAssertTrue(find(text(containing: "Also on it")), "What was read off it isn't offered.")
        snap("Pinned, with what was on it")
        app.buttons["way-out"].firstMatch.tap()
        let down = app.buttons["Take it down: A picture"].firstMatch
        XCTAssertTrue(find(down, swipes: 8), "It isn't in the list.")
        snap("Up at home")
        down.tap()
        XCTAssertTrue(down.waitForNonExistence(timeout: 10), "It is still up.")
    }

    /// Everything plain checks find is pointed out before a picture goes, and it is still the person's to decide.
    @MainActor
    func testAPictureIsLookedOverBeforeItGoesUp() throws {
        try launch(arguments: Self.controlledHome + ["-InglenookSeedPin", "warns", "-InglenookOpenSettings", "homepins"])
        for words in ["2 faces in it", "a password, a door code or a Wi-Fi key", "a phone number on it", "an address on it", "when you're away"] {
            XCTAssertTrue(find(text(containing: words)), "It doesn't point out: \(words)")
        }
        snap("What is pointed out")
    }

    /// "Pin this to the kitchen" is answered here, with the way to the picture, and no brain is asked.
    @MainActor
    func testPinningIsAskedForInWords() throws {
        try launch(brain: .scripted, script: ["zebra": ["reply": "Not this."]], arguments: Self.controlledHome)
        ask("Pin this to the kitchen", expecting: "Tap below to choose the picture or take one. You see exactly what goes before it does.")
        XCTAssertTrue(find(app.buttons["Open Pin a picture"].firstMatch), "There is no way to the picture.")
        snap("Pin this to the kitchen")
    }

    /// Each control opens Inglenook at its own place, once it is unlocked.
    @MainActor
    func testTheControlsOpenTheirPlaces() throws {
        for (control, title) in [("capture", "Capture"), ("next", "Now"), ("eat", "What shall we eat?")] {
            // The pin seed has Capture switched on.
            try launch(arguments: Self.controlledHome + ["-InglenookSeedPin", "-InglenookControl", control])
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "\(control) didn't open \(title).")
            snap("Opened by the control, \(control)")
            app.terminate()
        }
    }

    /// What was asked aloud is off until switched on, then collected, then cleared.
    @MainActor
    func testSpokenAtHomeIsOffThenCollectedThenCleared() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookSeedHomeLink", "-InglenookSeedHomeAdult", "-InglenookOpenSettings", "spokenathome"])
        let keep = app.switches["Keep what's asked aloud at home"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 10), "There is no switch.")
        XCTAssertEqual(keep.value as? String, "0", "It starts on.")
        app.terminate()
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookSeedHomeLink", "-InglenookSeedSpoken", "-InglenookOpenSettings", "spokenathome"])
        let look = app.buttons["Look now"].firstMatch
        if look.waitForExistence(timeout: 10), look.isEnabled { look.tap() }
        XCTAssertTrue(find(text(containing: "How long do you boil an egg?")), "What was asked in the kitchen didn't come.")
        snap("Spoken at home")
        reach(app.buttons["Clear all of it"].firstMatch)
        app.alerts.buttons["Clear"].firstMatch.tap()
        XCTAssertTrue(text(containing: "How long do you boil an egg?").waitForNonExistence(timeout: 5), "Clear left it there.")
    }

    /// What was ticked off at home is ticked here, and what was added there waits for a yes (rule 4).
    @MainActor
    func testTicksFromHomeComeInAndTheRestWaits() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookSeedHomeLink", "-InglenookOpenSettings", "homelink"])
        XCTAssertTrue(text(containing: "Ticked off at home: Bread").waitForExistence(timeout: 15), "The tick at home didn't come in.")
        let add = app.buttons["Add Oat milk"].firstMatch
        XCTAssertTrue(find(add), "What was added at home doesn't wait for a yes.")
        snap("Asked for at home")
        add.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 5), "It is still asked for after a yes.")
    }

    /// Steps together, with an invented family: Robin's figure is on Family aims against Robin's own goal, sharing yours
    /// has a switch of its own that goes off again, and Clear in What Inglenook knows deletes what was shared.
    @MainActor
    func testStepsSharedByAnotherAdultAreShownAndCleared() throws {
        let seeded = ["-InglenookSeedBoard", "-InglenookSeedSteps", "-InglenookOpenSettings"]
        try launch(arguments: seeded + ["aims"])
        XCTAssertTrue(find(text(containing: "8,250 of 8,000")), "Robin's steps aren't there.")
        XCTAssertTrue(text(containing: "Goal reached on 3 days this week").exists, "The week's days aren't there.")
        snap("Steps today, each against their own goal")
        reach(app.buttons["Share steps"].firstMatch)
        let mine = app.switches["Share my steps with Robin"].firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "There is no switch for Robin.")
        let days = app.switches["Tell Robin how many days I reached my goal this week"].firstMatch
        XCTAssertTrue(days.exists, "The week's days have no switch of their own.")
        XCTAssertEqual(days.value as? String, "0", "The week's days are shared without being asked for.")
        snap("Whom steps are shared with")
        mine.tap()
        if mine.value as? String != "0" { mine.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        XCTAssertTrue(days.waitForNonExistence(timeout: 5), "Switching it off left the week's days shared.")

        app.terminate()
        try launch(arguments: seeded + ["knows"])
        XCTAssertTrue(find(text(containing: "Robin, 8,250 of 8,000"), swipes: 12), "What Inglenook knows doesn't list it.")
        reach(app.buttons["steps-clear"].firstMatch)
        XCTAssertTrue(text(containing: "Robin, 8,250 of 8,000").waitForNonExistence(timeout: 5), "Clear left it there.")
    }

    /// Calendars on, an event added by hand, changed, then deleted with its second tap.
    @MainActor
    func testAddChangeAndDeleteAnEvent() throws {
        try launch()
        let tick = app.buttons["tick-what-it-may-use"].firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 5) && tick.label.contains("Calendars are off"),
                      "A fresh install reads no calendar until it is turned on.")
        snap("Today with Calendars off")

        turnOn("Calendars")
        let title = unique("Dentist")
        addEvent(title)
        snap("Event in Calendar")

        // Change it: the form opens on the event, and Save puts the new title on the row.
        eventRow(title).swipeLeft()
        app.buttons["Edit"].firstMatch.tap()
        let editing = app.textFields["Title"].firstMatch
        XCTAssertTrue(editing.waitForExistence(timeout: 5))
        XCTAssertEqual(editing.value as? String, title)
        editing.tap()
        editing.typeText(" moved")
        app.buttons["Save"].firstMatch.tap()
        let moved = eventRow("\(title) moved")
        XCTAssertTrue(find(moved), "The changed title is not in Calendar.")
        snap("Event changed")

        // A tap on the row opens it to read, as Mail opens a message: nothing there to type in.
        moved.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "A tap on the row didn't open the event.")
        XCTAssertTrue(text(containing: "\(title) moved, ").exists, "The opened event doesn't show its title and when it is.")
        XCTAssertFalse(app.textFields["Title"].exists, "The opened event can be typed in.")
        snap("Event opened from its row")
        try auditElements(labelled: ["\(title) moved", "Calendar", "Edit"], on: "the opened event")
        // Edit there opens the form on it.
        app.buttons["Edit"].firstMatch.tap()
        let opened = app.textFields["Title"].firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 5), "Edit on the opened event didn't open the form.")
        XCTAssertEqual(opened.value as? String, "\(title) moved")
        snap("Form opened from the event")
        // Cancel comes back to the event, and not to the day behind it.
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(opened.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout: 5), "Cancel on the form didn't come back to the event.")
        // Delete is on the event itself, and its own Cancel leaves you there.
        reach(app.buttons["Delete event"].firstMatch)
        let asks = app.alerts.firstMatch
        XCTAssertTrue(asks.waitForExistence(timeout: 5), "Delete on the event did not ask first.")
        asks.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(asks.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Event"].exists, "Cancel left the event.")
        app.buttons["way-out"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForNonExistence(timeout: 5))

        // Delete always takes a second tap (rule 4).
        swipe(moved, toShow: "Delete")
        app.buttons["Delete"].firstMatch.tap()
        let confirm = app.buttons["Delete event"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Delete did not ask first.")
        XCTAssertTrue(moved.exists, "The event went before the delete was confirmed.")
        snap("Delete asks first")
        confirm.tap()
        dismissResult()
        XCTAssertTrue(moved.waitForNonExistence(timeout: 5), "The event is still in Calendar after Delete.")
        snap("Event deleted")
    }

    /// Reminders on, a reminder added, ticked off, then deleted.
    @MainActor
    func testAddTickOffAndDeleteAReminder() throws {
        try launch()
        open("To do")
        let tick = app.buttons["tick-what-it-may-use"].firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 5) && tick.label.contains("Reminders are off"),
                      "A fresh install reads no reminders until they are turned on.")

        turnOn("Reminders")
        let title = unique("Water the plants")
        addReminder(title)
        snap("Reminder on To do")
        app.buttons["Mark \(title) as done"].firstMatch.tap()

        // Ticked at once and still in its place, with Undo, and written once Undo has had its time.
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 10), "Ticking off offers no Undo.")
        XCTAssertTrue(app.buttons["Mark \(title) as not done"].firstMatch.exists, "A ticked reminder left the list.")
        XCTAssertFalse(app.staticTexts["No matches"].exists, "Ticking the only reminder says nothing matches.")
        snap("Reminder just ticked, in its place")
        XCTAssertTrue(app.staticTexts["Done today"].waitForExistence(timeout: 40), "A ticked-off reminder is not under Done today.")
        let untick = app.buttons["Mark \(title) as not done"].firstMatch
        XCTAssertTrue(find(untick), "The reminder was not ticked off.")
        snap("Reminder ticked off")

        // One that is done opens as any other does, with Delete in view. Cancel stays on the form.
        text(containing: title).tap()
        XCTAssertTrue(app.navigationBars["Reminder"].waitForExistence(timeout: 5), "A done reminder doesn't open.")
        reach(app.buttons["Delete reminder"].firstMatch)
        let asks = app.alerts["Delete \(title)?"]
        XCTAssertTrue(asks.waitForExistence(timeout: 5), "Delete did not ask first.")
        asks.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Reminder"].exists, "Cancel left the form.")
        app.buttons["way-out"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Reminder"].waitForNonExistence(timeout: 5))

        deleteReminder(title)
        snap("Reminder deleted")
        // The bar goes by itself, and doesn't follow to another tab.
        let bar = app.descendants(matching: .any)["result.text"].firstMatch
        XCTAssertTrue(bar.exists, "Deleting says nothing.")
        open("Home")
        XCTAssertFalse(bar.waitForExistence(timeout: 2), "What was deleted on To do is said on Home.")
    }

    /// What a tap on Home did is said at the foot of the screen, clear of the headline, and goes by itself.
    @MainActor
    func testWhatHappenedGoesByItself() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedHomeDay", "-InglenookHomeCalm", "day"])
        let kit = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'home-need' AND label == 'PE kit'")).firstMatch
        XCTAssertTrue(kit.waitForExistence(timeout: 8), "School has no kit in its row.")
        kit.tap()
        let bar = app.descendants(matching: .any)["result.text"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "A tick on Home says nothing.")
        XCTAssertGreaterThan(bar.frame.minY, homeHeadline.frame.maxY, "The bar is over the headline.")
        XCTAssertTrue(bar.waitForNonExistence(timeout: 40), "The bar doesn't go by itself.")
    }

    /// A timer started on a to-do shows at the top of To do and on Home, passes the audit, and
    /// stops. In test mode nothing is handed to iOS, so no notification or Live Activity appears.
    @MainActor
    func testStartAndStopATimerOnAToDo() throws {
        try launch()
        turnOn("Reminders")
        let title = unique("Ring the plumber")
        addReminder(title)

        // A long press, as a right click on the Mac: a quick swipe right would tick it off.
        text(containing: title).press(forDuration: 1.2)
        let start = app.buttons["Start a timer"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5), "The to-do's menu has no Start a timer.")
        start.tap()
        let five = app.buttons["5 minutes"].firstMatch
        XCTAssertTrue(five.waitForExistence(timeout: 5), "The timer lengths were not offered.")
        snap("Timer lengths")
        five.tap()

        let stop = app.buttons["Stop the timer"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "The timer is not at the top of To do.")
        XCTAssertTrue(app.buttons["Done: \(title)"].firstMatch.exists, "The timer has no Done for its to-do.")
        XCTAssertTrue(text(containing: "5 minutes left").exists, "A new 5 minute timer should say 5 minutes left.")
        snap("Timer running on To do")

        // The timer's own text and buttons must pass; the rest of To do has its own audit.
        var findings: [String] = []
        try app.performAccessibilityAudit { issue in
            guard let element = issue.element else { return true }
            // Dynamic Type findings are measured at an accessibility size in the audit tests; here
            // the to-do's own row shares the title and was being counted as the timer's.
            if issue.auditType == .dynamicType { return true }
            let label = element.label
            if label.contains(title) || label.contains("timer") || label == "Timer" || label.contains("left") {
                findings.append("\(issue.compactDescription) on \(label)")
            }
            return true
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings on the timer:\n" + findings.joined(separator: "\n"))

        open("Home")
        // One button on Home, and Stop in the card's menu.
        let done = app.buttons["Done: \(title)"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "The timer is not on Home.")
        XCTAssertFalse(app.buttons["Stop the timer"].exists, "The timer on Home has more than one button.")
        snap("Timer running on Home")
        hold(app.staticTexts["Timer"].firstMatch, choosing: "Stop the timer")
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "The timer is still showing after Stop.")

        // Leave Reminders as it was found.
        deleteReminder(title)
    }

    /// A chore is a reminder that repeats. Search narrows the list by title, and says when nothing matches.
    @MainActor
    func testAddAChoreAndSearchToDo() throws {
        try launch()
        turnOn("Reminders")
        let reminder = unique("Post the card")
        let chore = unique("Put the bins out")
        addReminder(reminder)
        addReminder(chore) {
            // Picking a repeat turns the date on, since a repeat needs one.
            reach(button(startingWith: "Repeats"))
            app.buttons["Every week"].firstMatch.tap()
            snap("New chore form")
        }
        XCTAssertTrue(find(text(containing: "Every week")), "The chore doesn't say how often it repeats.")
        snap("Reminder and chore on To do")

        // Search is under the title, out of sight until the list is pulled down.
        let search = app.searchFields.firstMatch
        if !search.exists || !search.isHittable { pullDownToDo() }
        type("bins", into: search)
        XCTAssertTrue(app.buttons["Mark \(reminder) as done"].firstMatch.waitForNonExistence(timeout: 5),
                      "Search did not narrow the list.")
        XCTAssertTrue(app.buttons["Mark \(chore) as done"].firstMatch.exists, "Search hid the chore it should have found.")
        snap("Search narrows To do")

        clearSearch(search)
        type("xylophone", into: search)
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 5), "Search with no match doesn't say so.")
        snap("Search with no match")
        clearSearch(search)
        // Cancel puts Search away again, so the rows are back in reach.
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close"])).firstMatch
        if cancel.exists { cancel.tap() }

        deleteReminder(reminder)
        deleteReminder(chore)
    }

    /// Pulls To do's list down a little, which brings Search out from under the title.
    @MainActor
    private func pullDownToDo() {
        let list = app.collectionViews.firstMatch
        let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        from.press(forDuration: 0.1, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
    }

    /// Empties the system's search field with its own clear button.
    @MainActor
    private func clearSearch(_ search: XCUIElement) {
        let clear = search.buttons.firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5), "Search has no clear button.")
        clear.tap()
    }

    /// The first reminder is on screen when To do opens, with no Search or Show row above it. Show
    /// is in the View menu, and Me there is the list of whoever this device belongs to. It only
    /// narrows the screen: All brings everyone's back.
    @MainActor
    func testToDoShowsMeFromTheViewMenu() throws {
        try launch(arguments: ["-InglenookSeedToDo", "-InglenookOwner", "Ella", "-InglenookOpenTab", "To do"])
        let sams = app.buttons["Mark Book the dentist as done"].firstMatch
        let ellas = app.buttons["Mark Feed the cat as done"].firstMatch
        XCTAssertTrue(sams.waitForExistence(timeout: 10), "To do did not open with its seeded reminders.")
        XCTAssertTrue(sams.isHittable, "The first reminder is not on screen when To do opens.")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Show")).firstMatch.exists,
                       "To do still has a Show row above the list.")
        snap("To do opens on its first reminder")

        let view = app.buttons["View"].firstMatch
        XCTAssertTrue(view.waitForExistence(timeout: 5), "To do has no View menu.")
        view.tap()
        XCTAssertTrue(app.buttons["Me"].firstMatch.waitForExistence(timeout: 5), "Show has no Me for the owner.")
        XCTAssertFalse(app.buttons["Ella"].firstMatch.exists, "Show offers the owner twice, as Me and by name.")
        snap("View menu with Show and Group by")
        app.buttons["Me"].firstMatch.tap()
        XCTAssertTrue(sams.waitForNonExistence(timeout: 5), "Me still shows someone else's reminder.")
        XCTAssertTrue(ellas.exists, "Me hid the owner's own reminder.")
        snap("To do showing Me")

        view.tap()
        let all = app.buttons["All"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5), "Show has no All.")
        all.tap()
        XCTAssertTrue(sams.waitForExistence(timeout: 5), "All did not bring everyone's reminders back.")

        view.tap()
        let person = app.buttons["Person"].firstMatch
        XCTAssertTrue(person.waitForExistence(timeout: 5), "Group by has no Person.")
        person.tap()
        // It comes after each person's own, below the fold.
        XCTAssertTrue(find(app.staticTexts["Everyone"].firstMatch),
                      "Grouped by person, lists that are no one's are not under Everyone.")
    }

    /// Two events at once for the same person show as a clash in Calendar's day and for everyone. The person
    /// comes from the name given to their calendar in Settings, People and invites.
    @MainActor
    func testAClashShowsOnTheDayAndForEveryone() throws {
        try launch()
        turnOn("Calendars")
        addProfile("Robin")
        // From their own page to every calendar, and the simulator's own one, which new events go to.
        reach(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose' AND label ENDSWITH 'calendars and lists'")).firstMatch)
        reach(button(startingWith: "Calendar, "))
        choose("Robin", for: "Whose it is")
        snap("Robin's calendar chosen from the list")
        goBack()

        // Both start at the next full hour, so they mustn't be added either side of it.
        waitClearOfTheHour()
        let first = unique("Football")
        let second = unique("Piano")
        addEvent(first)
        addEvent(second)
        open("Today")
        // A clash is said once on a screen. On the day that is on the rows of its own events: each
        // says whose it is and what it clashes with, in words.
        let row = eventRow(first)
        XCTAssertTrue(find(row) || findAbove(row), "\(first) is not in Calendar.")
        // Everyone's row says "In 34 minutes" between the two when the event is within the hour.
        // Another test's event at the same hour may be named in the clash too.
        XCTAssertTrue(row.label.contains(", Robin, ") && row.label.contains("Clashes with ") && row.label.contains(second),
                      "The row doesn't name Robin and the clash: \(row.label)")
        // Both events are on show, so no list of clashes says it again.
        let summary = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' overlaps '")).firstMatch
        XCTAssertFalse(summary.exists, "The day says the clash again in a list: \(summary.exists ? summary.label : "")")
        snap("Clash on the event's row")
        // The clash line is EmberInk, #9A3410 on white (7.3 to 1) and #FFA27C on the dark row: the
        // audit fails it now and then once leftover events make it several lines long.
        try auditElements(labelled: [first, second], on: "the day's event rows", contrastMeasuredOn: ["Clashes with "])

        // For everyone it is on the events' lines in the day's list, and not in a card as well.
        open("Everyone")
        // As on the day, another test's event at the same hour may be named in the clash too.
        let boardClash = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'Clashes with ' AND label CONTAINS %@", first, second)).firstMatch
        XCTAssertTrue(find(boardClash), "Everyone doesn't say the clash beside the event.")
        XCTAssertFalse(text(containing: "Robin: ").exists, "Everyone says the clash again in a card.")
        snap("Clash, for everyone")
        try auditElements(labelled: [first, second, "Robin"], on: "Everyone")

        deleteEvent(first)
        let left = eventRow(second)
        XCTAssertTrue(find(left) || findAbove(left), "\(second) is not in Calendar.")
        // Another test's event at the same hour may still clash with it, so only the one deleted
        // must be gone from the row.
        let quiet = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT label CONTAINS %@", first), object: left)
        XCTAssertEqual(XCTWaiter().wait(for: [quiet], timeout: 5), .completed,
                       "The clash is still shown with one event gone: \(left.label)")
        deleteEvent(second)
    }

    /// An event that clashes offers Find a time: free times of the same length for its person,
    /// worked out on the device with no brain. Tapping one opens the form with that time filled
    /// in, and nothing changes until Save. Invented events, seeded in test mode (rule 7), where
    /// Calendars are Read only, so the form offers the switch and Move isn't offered.
    @MainActor
    func testAClashFindsATimeAndOpensTheFormThere() throws {
        try launch(arguments: ["-InglenookSeedToday"])
        open("Today")
        reach(eventRow("Piano lesson"))
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "The piano lesson didn't open.")
        XCTAssertFalse(app.buttons["Move"].exists, "Move is offered on an event Inglenook may not change.")
        reach(app.buttons["Find a time"].firstMatch)
        XCTAssertTrue(app.navigationBars["Find a time"].waitForExistence(timeout: 5), "Find a time didn't open.")

        // "Today, 17:00 to 17:45", or a day after: the time is whatever is free when the test runs.
        let slot = app.buttons.matching(NSPredicate(format: "label CONTAINS ' to ' AND label CONTAINS ', '")).firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 5), "Find a time shows no free times.")
        snap("Find a time for a clash")
        let when = slot.label.components(separatedBy: " to ")[0]
        let time = when.components(separatedBy: ", ").last ?? when
        slot.tap()

        XCTAssertTrue(app.buttons["Save"].firstMatch.waitForExistence(timeout: 5), "Tapping a time didn't open the form.")
        XCTAssertTrue(app.navigationBars["Event"].exists, "The form isn't on the piano lesson.")
        // Moving puts the time first, so the first picker is Starts. iOS gives it no label of its own.
        let starts = app.datePickers.firstMatch
        XCTAssertTrue(starts.exists, "The form has no Starts.")
        XCTAssertTrue(starts.buttons[time].exists, "The form doesn't start at \(time): \(starts.debugDescription)")
        snap("The form at the time found")
        app.buttons["Save"].firstMatch.tap()
        dismissAlert("Let Inglenook add events first, at the top of the form.")
        app.buttons["Cancel"].firstMatch.tap()
    }

    /// Calendar's day reaches any day: a week on by a swipe, a week back by its arrow, and any
    /// date, and the day on show is the one picked. Invented events, seeded in test mode (rule 7).
    @MainActor
    func testTheDayPagesByWeekAndGoesToADate() throws {
        try launch(arguments: ["-InglenookSeedToday"])
        open("Today")
        let back = app.buttons["today.back"].firstMatch
        XCTAssertTrue(app.buttons["day-0"].firstMatch.waitForExistence(timeout: 5), "The day has no week strip.")
        XCTAssertTrue(app.buttons["day-0"].firstMatch.isSelected, "The day doesn't open on today.")
        XCTAssertFalse(back.exists, "The way back to today shows on today.")

        // Tomorrow, from the strip: the day picked is the one on show.
        showDay(1)
        XCTAssertTrue(app.buttons["day-1"].firstMatch.isSelected, "Tomorrow is not the day on show.")
        XCTAssertTrue(find(eventRow("Film club")), "Tomorrow's event is not on show.")
        snap("Tomorrow")

        // A week on, by a swipe across the strip: seven more days, and a way back to today.
        let heading = app.staticTexts["week-stepper-title"].firstMatch, day = heading.label
        showWeekAfter(from: app.buttons["day-1"].firstMatch)
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Another day is on show with no way back to today.")
        XCTAssertNotEqual(heading.label, day, "A swipe left the heading as it was.")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier MATCHES 'day--?[0-9]+'")).count, 7, "The week on show doesn't have seven days.")
        snap("A week on")

        // Back to today in one tap, then a week back by the arrow: days that have passed
        // can be read too, without a swipe.
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5), "Today didn't come back.")
        app.buttons["Previous week"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Nothing was on").waitForExistence(timeout: 5), "A week back is not on show.")
        snap("A week back")

        // Go to date, from Calendar's menu, opens a calendar, and Today in it comes back.
        app.buttons["calendar-menu"].firstMatch.tap()
        app.buttons["Go to date"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Go to date"].waitForExistence(timeout: 5), "Go to date didn't open.")
        snap("Go to date")
        app.buttons["goToDate.today"].firstMatch.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5), "Go to date's Today didn't come back to today.")
        XCTAssertTrue(app.buttons["day-0"].firstMatch.isSelected, "Go to date's Today didn't show today.")
    }

    /// The briefing has nothing to say until Calendars are on, then shows what it would say at the level chosen.
    @MainActor
    func testBriefingPreviewFollowsCalendarsAndLevel() throws {
        try launch()
        openPage("briefing", typing: "notifications")
        XCTAssertTrue(find(text(containing: "Calendars are off in Settings, Connections")),
                      "The briefing doesn't say why it has nothing to show.")
        snap("Briefing with Calendars off")

        turnOn("Calendars", to: "Read only")
        openPage("briefing", typing: "notifications")
        choose("Counts only", for: "Show")
        // In the order they are on the page: `find` only scrolls down, and the words are under Show.
        XCTAssertTrue(find(text(containing: "No titles or names")), "Counts only doesn't say what it leaves out.")
        XCTAssertTrue(find(app.staticTexts["Today's message"].firstMatch), "No briefing preview at Counts only.")
        snap("Briefing at Counts only")
    }

    /// A check-in, added from To do, is asked on Home from the day it is added, and goes when it is deleted.
    @MainActor
    func testACheckInIsAskedThenDeleted() throws {
        try launch()
        open("To do")
        reach(app.buttons["todo-check-ins"].firstMatch)
        XCTAssertTrue(app.staticTexts["No check-ins"].waitForExistence(timeout: 5))
        app.buttons["Add a check-in"].firstMatch.tap()
        let question = "Have you fed the fish?"
        type(question, into: growingField)
        snap("New check-in")
        // An alarm is offered only for one that keeps asking, and starts off (roadmap 8.5).
        XCTAssertFalse(app.switches["Finish with an alarm"].exists, "An alarm is offered for a check-in that asks once.")
        switchOn("Keep asking until answered")
        let alarm = app.switches["Finish with an alarm"].firstMatch
        XCTAssertTrue(find(alarm), "There's no Finish with an alarm switch.")
        XCTAssertEqual(alarm.value as? String, "0", "The alarm isn't off to start with.")
        snap("Finish with an alarm, off")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(button(startingWith: question).waitForExistence(timeout: 5), "The check-in is not listed.")

        open("Home")
        let row = button(startingWith: question)
        XCTAssertTrue(find(row), "The check-in is not on Home.")
        snap("Check-in on Home")
        // Done is only offered while the check-in is waiting, which depends on the time of day.
        let done = app.buttons["Done: \(question)"].firstMatch
        if done.exists {
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 5), "Done is still offered after it was tapped.")
            snap("Check-in done")
        }

        open("To do")
        reach(app.buttons["todo-check-ins"].firstMatch)
        button(startingWith: question).swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No check-ins"].waitForExistence(timeout: 5), "The check-in is still listed after Delete.")
        open("Home")
        XCTAssertFalse(button(startingWith: question).exists, "A deleted check-in is still on Home.")
    }

    /// "Rough day?" moves a to-do due today to tomorrow.
    @MainActor
    func testRoughDayMovesAToDoToTomorrow() throws {
        // A new reminder's date starts at the next full hour, which in the last hour of the day is tomorrow.
        try XCTSkipIf(Calendar.current.component(.hour, from: Date()) == 23, "No full hour is left today.")
        try launch()
        turnOn("Reminders")
        let title = unique("Renew the library books")
        addReminder(title) { switchOn("Due date") }

        open("Home")
        reach(button(startingWith: "Rough day?"))
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), "Rough day doesn't offer to move the to-do.")
        snap("Rough day sheet")
        app.buttons["Move"].firstMatch.tap()
        // Other tests' to-dos due today may be in the same simulator, so the count isn't always 1.
        XCTAssertTrue(text(containing: " to tomorrow.").waitForExistence(timeout: 5), "Rough day didn't say what it moved.")
        snap("Rough day moved it")
        app.buttons["way-out"].firstMatch.tap()

        open("To do")
        XCTAssertTrue(find(text(containing: "Tomorrow")), "The to-do is not due tomorrow.")
        snap("To-do due tomorrow")

        deleteReminder(title)
    }

    /// Capture reads a date out of pasted text with plain code. Nothing is added until Add is tapped.
    @MainActor
    func testCaptureProposesAnEventFromPastedText() throws {
        try launch()
        turnOn("Capture", to: "Read only")
        turnOn("Calendars")
        open("Ask")

        let title = unique("School trip")
        UIPasteboard.general.string = "\(title) on \(britishDate(daysFromNow: 2)) at 9am. Bring a packed lunch."
        // With no brain it is on Quick add. With one, it is under the plus in the conversation's box.
        reach(app.buttons["quick-add-letter"].firstMatch)
        reach(app.buttons["Paste"].firstMatch)
        // Another Add event button may still be in the tree behind the sheet; the draft's is the last.
        XCTAssertTrue(app.staticTexts["Found"].waitForExistence(timeout: 10), "Capture found no date in the pasted text.")
        snap("Capture found an event")
        // Change it first opens the form filled in. Closed again, nothing is added.
        reach(app.buttons["Change it first"].firstMatch)
        let form = app.navigationBars["New event"]
        XCTAssertTrue(form.waitForExistence(timeout: 5), "Change it first didn't open the form.")
        XCTAssertEqual(app.textFields["Title"].firstMatch.value as? String, title)
        form.buttons["Cancel"].tap()
        // One tap adds what is ticked (agreed 2 Jan 2027).
        reach(app.buttons["capture-add-all"].firstMatch)
        XCTAssertTrue(text(containing: "Added 1 event").waitForExistence(timeout: 5), "Capture didn't say the event was added.")
        snap("Capture added it")
        app.buttons["Close"].firstMatch.tap()

        // It is two days from now, so it is on that day in the week strip.
        open("Today")
        showDay(2)
        XCTAssertTrue(find(eventRow(title)), "The captured event is not in Calendar.")
        snap("Captured event in Calendar")
        deleteEvent(title)
    }

    /// An event deleted here is in Recently deleted, from What Inglenook knows, and Put back adds it to its calendar again.
    @MainActor
    func testDeletedEventCanBePutBack() throws {
        let title = unique("Dentist")
        try launch()
        turnOn("Calendars")
        addEvent(title)
        deleteEvent(title)

        openPrivacy("What Inglenook knows")
        reach(app.buttons["deleted-events"].firstMatch)
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'deleted-event' AND label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The event isn't in Recently deleted.")
        XCTAssertTrue(row.label.contains("Goes on "), "It doesn't say when it goes: \(row.label)")
        snap("Recently deleted events")
        row.tap()
        XCTAssertTrue(find(text(containing: "If a file was attached")), "It doesn't say what can't come back.")
        snap("A deleted event")
        reach(app.buttons["deleted-event-put-back"].firstMatch)
        XCTAssertTrue(text(containing: "Added \(title) back to ").waitForExistence(timeout: 5), "It doesn't say it was put back.")
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "It is still in Recently deleted.")

        open("Today")
        XCTAssertTrue(find(eventRow(title)), "It isn't in Calendar again.")
        deleteEvent(title)
    }

    /// A fact added in What Inglenook knows is listed as the person's own, and can be deleted (rule 6).
    @MainActor
    func testRememberAndForgetAFact() throws {
        try launch()
        openPrivacy("What Inglenook knows")

        let fact = "Robin drives on Tuesdays"
        let field = app.textFields["Add a fact"].firstMatch
        type(fact, into: field)
        app.buttons["Remember"].firstMatch.tap()

        let row = app.staticTexts[fact].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The fact is not listed in What Inglenook knows.")
        XCTAssertTrue(text(containing: "Added by you").exists, "The fact doesn't say where it came from.")
        XCTAssertNotEqual(field.value as? String, fact, "The field was not cleared for the next fact.")
        snap("Fact in What Inglenook knows")

        row.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "The fact is still in What Inglenook knows after Delete.")
        snap("Fact deleted")
    }

    /// With no brain, a typed line still becomes an event to check, read by plain code. And with
    /// Calendars off, the form says so and can't add it.
    @MainActor
    func testQuickAddWithNoBrainFillsInTheForm() throws {
        try launch(brain: .none)
        open("Ask")
        let quickAdd = app.buttons["Add to calendar"].firstMatch
        XCTAssertTrue(quickAdd.waitForExistence(timeout: 5), "With no brain, Ask doesn't offer Quick add.")

        type("Swimming tomorrow 5pm", into: growingField)
        snap("Quick add")
        quickAdd.tap()

        XCTAssertTrue(app.navigationBars["New event"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Title"].firstMatch.value as? String, "Swimming")
        snap("Quick add filled in the form")
        app.navigationBars["New event"].buttons["Add"].firstMatch.tap()
        dismissAlert("Let Inglenook add events first, at the top of the form.")
        app.buttons["Cancel"].firstMatch.tap()
    }

    /// A profile keeps an allergy you add, and What Inglenook knows lists it to change or delete (rule 6).
    @MainActor
    func testAProfileKeepsAnAllergyAndCanBeDeleted() throws {
        try launch()
        addProfile("Percy", as: "child")
        let allergy = app.textFields["Add an allergy"].firstMatch
        type("sesame", into: allergy)
        // Return adds it, as the add button does.
        allergy.typeText("\n")
        XCTAssertTrue(app.staticTexts["sesame"].waitForExistence(timeout: 5), "The allergy isn't in the profile.")
        snap("Profile with an allergy")

        openPrivacy("What Inglenook knows")
        let row = button(startingWith: "Percy")
        XCTAssertTrue(find(row), "The profile isn't in What Inglenook knows.")
        snap("Profile in What Inglenook knows")
        row.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        // The swipe asks first, as the profile's own Delete does.
        XCTAssertTrue(row.exists, "The profile went before the second tap.")
        let confirm = app.buttons["Delete profile"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Swiping a profile away didn't ask first.")
        confirm.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "The profile is still there after Delete.")
        // Undo puts it back.
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "There's no Undo after deleting a profile.")
        undo.tap()
        XCTAssertTrue(button(startingWith: "Percy").waitForExistence(timeout: 5), "Undo didn't put the profile back.")
    }

    /// The line at the top of Calendar's day says what matters, and each part opens what it names. The
    /// seeded day has Ella's piano lesson and the vet at the same time: the clash in the line opens
    /// one of them. Invented events, seeded in test mode (rule 7). A clash is two events for the
    /// same person, so two events added by hand with no one's calendar wouldn't do.
    @MainActor
    func testTheDaysSummarySaysAClashAndOpensIt() throws {
        try launch(arguments: ["-InglenookSeedToday"])
        open("Today")
        let count = app.links.matching(NSPredicate(format: "label ENDSWITH 'things on.'")).firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 5), "The summary doesn't say how many things are on.")
        let clash = app.links.matching(NSPredicate(format: "label CONTAINS 'Piano lesson' AND label CONTAINS 'clash'")).firstMatch
        XCTAssertTrue(clash.exists, "The summary doesn't say the piano lesson clashes.")
        snap("The day's summary with a clash")
        clash.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "The clash in the summary didn't open the event.")
    }

    /// Home saved, Travel times on, and an event with a place: its row says when to leave, and
    /// Directions, on the opened event, names the app each way of travelling opens. The Sent log
    /// lists Apple Maps with no place.
    /// In test mode Apple Maps isn't asked: every journey takes 20 minutes and home is a made-up point.
    @MainActor
    func testAnEventWithAPlaceSaysWhenToLeaveAndOffersDirections() throws {
        try launch()
        turnOn("Calendars")
        openPage("travel", typing: "travel")
        // Below the Travel times footer, so off screen on an iPhone until the list is scrolled. It is People's Home too.
        reach(app.buttons["travel-home"].firstMatch)
        let home = app.textFields["Home address"].firstMatch
        XCTAssertTrue(find(home), "Home has no field for an address.")
        type("1 Sample Street", into: home)
        hideKeyboard()
        reach(app.buttons["Save home"].firstMatch)
        XCTAssertTrue(find(app.buttons["Delete home"].firstMatch), "Home wasn't saved.")
        goBack()
        switchOn("Leave-by times")
        XCTAssertTrue(find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Usually travel by'")).firstMatch),
                      "Travel times has no way of travelling to choose.")
        snap("Home and travel, under your face on Home")

        let title = unique("Swimming")
        open("Today")
        app.buttons["Add event"].firstMatch.tap()
        type(title, into: app.textFields["Title"].firstMatch)
        type("Leisure Centre, London", into: app.textFields["Location"].firstMatch)
        app.buttons["Add"].firstMatch.tap()
        let row = eventRow(title)
        XCTAssertTrue(find(row), "\(title) is not in Calendar.")
        let leaving = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS 'Leave by '", title)).firstMatch
        XCTAssertTrue(leaving.waitForExistence(timeout: 10), "The row doesn't say when to leave: \(row.label)")
        snap("Leave by on the row")

        // Directions are on the opened event, not on the row.
        XCTAssertFalse(app.buttons["Directions to \(title)"].exists, "Directions are still on the row.")
        row.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "A tap on the row didn't open the event.")
        let directions = app.buttons["Directions to \(title)"].firstMatch
        reach(directions)
        // No Citymapper app in the simulator, so London's public transport opens its website.
        XCTAssertTrue(button(startingWith: "By public transport, in Citymapper").waitForExistence(timeout: 5),
                      "Directions doesn't offer Citymapper for public transport in London.")
        XCTAssertTrue(button(startingWith: "On foot, in Apple Maps").exists, "Walking doesn't open Apple Maps.")
        snap("Directions")
        // A tap outside the menu closes it without opening a maps app.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(button(startingWith: "On foot, in").waitForNonExistence(timeout: 5), "The Directions menu didn't close.")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForNonExistence(timeout: 5), "The event didn't close.")

        openPrivacy("Sent log")
        XCTAssertTrue(find(text(containing: "Apple Maps")), "The Sent log doesn't list Apple Maps.")
        XCTAssertFalse(text(containing: "Leisure Centre").exists, "The Sent log names the place.")
        XCTAssertFalse(text(containing: "Sample Street").exists, "The Sent log names home.")
        snap("Apple Maps in the Sent log")

        deleteEvent(title)
    }

    /// Who on the event form picks that person's calendar, Everyone picks the one that is no one's,
    /// and a calendar chosen by hand shows whose it is. Robin, a profile with no calendar, leaves
    /// the calendar as it was, and the footer says so. Invented calendars, seeded in test mode (rule 7).
    @MainActor
    func testWhoOnTheEventFormPicksTheirCalendar() throws {
        try launch(arguments: ["-InglenookSeedToday", "-InglenookOwner", "Robin", "-InglenookOpenTab", "Today",
                               "-InglenookOpenEventForm", "new"])
        XCTAssertTrue(app.navigationBars["New event"].waitForExistence(timeout: 10), "The event form didn't open.")
        putKeyboardAway()
        XCTAssertTrue(find(picker("Who", showing: "Everyone")), "A new event doesn't start in the calendar that is no one's.")
        XCTAssertTrue(picker("Calendar", showing: "Home").exists)

        choose("Sam", for: "Who")
        XCTAssertTrue(picker("Calendar", showing: "Sam's calendar").waitForExistence(timeout: 5), "Sam didn't pick Sam's calendar.")
        snap("Who picked Sam's calendar")

        // With its comma: the Calendar tab is a button behind the form.
        choose("Ella's calendar (Ella)", for: "Calendar, ")
        XCTAssertTrue(picker("Who", showing: "Ella").waitForExistence(timeout: 5), "Ella's calendar didn't show Ella under Who.")

        choose("Everyone", for: "Who")
        XCTAssertTrue(picker("Calendar", showing: "Home").waitForExistence(timeout: 5), "Everyone didn't pick Home.")

        choose("Robin", for: "Who")
        XCTAssertTrue(find(text(containing: "Robin has no calendar of their own")), "The footer doesn't say Robin has no calendar.")
        XCTAssertTrue(picker("Calendar", showing: "Home").exists, "A person with no calendar changed the calendar.")
        snap("Robin has no calendar")
        app.buttons["Cancel"].firstMatch.tap()
    }

    /// The same on the reminder form, with Reminders lists.
    @MainActor
    func testWhoOnTheReminderFormPicksTheirList() throws {
        try launch(arguments: ["-InglenookSeedToDo", "-InglenookOwner", "Robin", "-InglenookOpenTab", "To do"])
        let add = app.buttons["Add reminder"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "To do has no Add reminder button.")
        add.tap()
        XCTAssertTrue(app.navigationBars["New reminder"].waitForExistence(timeout: 5), "The reminder form didn't open.")
        putKeyboardAway()
        XCTAssertTrue(find(picker("Who", showing: "Everyone")), "A new reminder doesn't start in the list that is no one's.")
        XCTAssertTrue(picker("List", showing: "House jobs").exists)

        choose("Percy", for: "Who")
        XCTAssertTrue(picker("List", showing: "Percy's jobs").waitForExistence(timeout: 5), "Percy didn't pick Percy's list.")
        snap("Who picked Percy's list")

        choose("Sam's jobs", for: "List")
        XCTAssertTrue(picker("Who", showing: "Sam").waitForExistence(timeout: 5), "Sam's list didn't show Sam under Who.")

        choose("Robin", for: "Who")
        XCTAssertTrue(find(text(containing: "Robin has no list of their own")), "The footer doesn't say Robin has no list.")
        XCTAssertTrue(picker("List", showing: "Sam's jobs").exists, "A person with no list changed the list.")
        app.buttons["Cancel"].firstMatch.tap()
    }

    /// A form's picker row showing a choice.
    @MainActor
    private func picker(_ label: String, showing choice: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND (label CONTAINS %@ OR value CONTAINS %@)", label, choice, choice)).firstMatch
    }

    /// A new form starts in its title with the keyboard up. Return puts it away without
    /// dragging, which would close the sheet.
    @MainActor
    private func putKeyboardAway() {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.waitForExistence(timeout: 2) else { return }
        // By where it is: a plain tap asks to scroll the key into view first, and the keyboard refuses.
        keyboard.buttons.matching(NSPredicate(format: "label ==[c] 'return' OR label ==[c] 'done'")).firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        _ = keyboard.waitForNonExistence(timeout: 3)
    }

    /// A date as a school letter writes it, such as "Friday 18 December".
    private func britishDate(daysFromNow days: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date())
    }

    /// Home's card: a walk in Apple Health, invented in test mode, is offered and counts only with a yes. Then
    /// Calendar's one line, for everyone, has the family's total.
    @MainActor
    func testAWalkIsOfferedOnHomeAndCalendarHasTheTotal() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedAims"])
        XCTAssertTrue(find(button(startingWith: "Family walks, 3 of 5")), "The aim isn't on home.")
        let yes = app.buttons["aim-offer-yes"].firstMatch
        XCTAssertTrue(find(yes), "The walk isn't offered.")
        XCTAssertTrue(button(startingWith: "Family walks, 3 of 5").label.contains("You logged a walk"), "It doesn't say what it would count.")
        snap("A walk offered on home")
        yes.tap()
        XCTAssertTrue(button(startingWith: "Family walks, 4 of 5").waitForExistence(timeout: 5), "A yes didn't count it.")
        XCTAssertTrue(yes.waitForNonExistence(timeout: 5), "It is offered again.")
        open("Everyone")
        XCTAssertTrue(find(text(containing: "Family walks: 4 of 5")), "Everyone has no line for it.")
        snap("Everyone, with the family's total")
    }

    // MARK: One control for talking, and conversations of their own (30 Dec 2026)

    /// While an answer is read aloud, the bar on every tab says so and stops it, and nothing floats over any of them.
    @MainActor
    func testNothingFloatsOverATabWhileItSpeaks() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedSpeaking"])
        let talk = app.buttons["home-talk"].firstMatch
        let mark = app.descendants(matching: .any).matching(identifier: "speaking-mark").firstMatch
        for tab in ["Home", "Calendar", "Everyday", "Family", "Settings"] {
            openTab(tab)
            // An iPad has the conversation beside the day, with its own Stop reading.
            if tab == "Home", UIDevice.current.userInterfaceIdiom == .pad {
                XCTAssertTrue(app.buttons["Stop reading aloud"].firstMatch.waitForExistence(timeout: 8), "Home says nothing while it speaks.")
            } else {
                XCTAssertTrue(talk.waitForExistence(timeout: 8), "\(tab) has no bar.")
                XCTAssertTrue(app.buttons["Stop reading aloud"].firstMatch.waitForExistence(timeout: 5), "\(tab)'s bar doesn't stop it.")
            }
            XCTAssertFalse(mark.exists, "The tile floats over \(tab).")
            snap("\(tab) while it speaks")
        }
        talk.tap()
        let quiet = NSPredicate(format: "label == %@", "Talk to Inglenook")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: quiet, object: talk)], timeout: 5), .completed,
                       "Settings' bar didn't stop it.")
    }

    /// Said to Talk an hour after the last message, a question starts a conversation of its own. The change that
    /// was waiting is still there to confirm, and the old one is in Past conversations.
    @MainActor
    func testTalkAnHourLaterStartsANewConversation() throws {
        try launch(brain: .scripted, script: ["bins": ["reply": "The bins go out on Tuesday."]],
                   arguments: ["-InglenookSeedAskThread", "-InglenookAskThreadAge", "60",
                               "-InglenookSaysToTalk", "When do the bins go out?"])
        let said = answer("The bins go out on Tuesday."), conversation = app.buttons["home-conversation"].firstMatch
        // Answered out loud, the day may still be on show, with the words one tap away.
        if !said.waitForExistence(timeout: 8), conversation.exists { conversation.tap() }
        XCTAssertTrue(said.waitForExistence(timeout: 10), "What was said wasn't answered.")
        XCTAssertFalse(text(containing: "Is there anything to buy before Saturday?").exists, "It went in the old conversation.")
        XCTAssertTrue(find(text(containing: "Add event: Vet for Percy")), "The change that was waiting has gone.")
        snap("A conversation of its own")
        app.buttons["Past conversations"].firstMatch.tap()
        XCTAssertTrue(button(startingWith: "What's on this week?").waitForExistence(timeout: 5), "The old one isn't in Past conversations.")
        snap("The old one in Past conversations")
    }

    /// With Past conversations on, a question that looks back is answered with the conversation it came from, which opens.
    @MainActor
    func testAsksAboutAPastConversation() throws {
        try launch(brain: .scripted, script: ["when do the bins": ["reply": "The bins go out on Tuesday."],
                                              "decide about the bins": ["reply": "You settled on Tuesday."]])
        turnOn("Past conversations", to: "Read only")
        ask("When do the bins go out?", expecting: "The bins go out on Tuesday.")
        type("Start a new conversation", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(answer("The bins go out on Tuesday.").waitForNonExistence(timeout: 5), "It didn't start a new one.")
        ask("What did we decide about the bins?", expecting: "You settled on Tuesday.")
        let from = app.buttons["past-from"].firstMatch
        XCTAssertTrue(from.waitForExistence(timeout: 5) || find(from), "It doesn't say where the answer came from.")
        snap("From an earlier conversation")
        from.tap()
        XCTAssertTrue(answer("The bins go out on Tuesday.").waitForExistence(timeout: 5), "The earlier conversation didn't open.")
    }

    /// A conversation about to-dos, put back as after a lock, leaves Home on the day.
    @MainActor
    func testAKeptConversationLeavesHomeOnTheDay() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedAskThread", "-InglenookAskThreadEnds", "todo"])
        let conversation = app.buttons["home-conversation"].firstMatch
        XCTAssertTrue(conversation.waitForExistence(timeout: 10), "Home didn't open on the day.")
        XCTAssertFalse(app.navigationBars["To do"].waitForExistence(timeout: 3), "The old answer opened To do.")
        snap("Home on the day, with a conversation kept")
        conversation.tap()
        XCTAssertTrue(text(containing: "What's on my to-do list?").waitForExistence(timeout: 5), "The conversation isn't there.")
    }

    /// One long conversation from before: split where hours passed, every question kept, and undone.
    @MainActor
    func testALongConversationIsSplitAndJoined() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedLongThread", "-InglenookOpenTab", "Ask"])
        let split = app.buttons["split-thread"].firstMatch
        XCTAssertTrue(split.waitForExistence(timeout: 8) || find(split), "Splitting isn't offered.")
        snap("Split into separate conversations?")
        split.tap()
        XCTAssertTrue(text(containing: "Split into 3 conversations").waitForExistence(timeout: 5), "It wasn't split in three.")
        app.buttons["Past conversations"].firstMatch.tap()
        for title in ["What colour goes with a slate blue hall?", "Ideas for Ella's class picnic?", "How do you clean a fish tank?"] {
            XCTAssertTrue(button(startingWith: title).waitForExistence(timeout: 5), "\(title) isn't a conversation of its own.")
        }
        snap("Three conversations")
        app.buttons["split-undo"].firstMatch.tap()
        XCTAssertTrue(button(startingWith: "How do you clean a fish tank?").waitForNonExistence(timeout: 5), "Undo didn't join them.")
        goBack()
        XCTAssertTrue(text(containing: "How do you clean a fish tank?").waitForExistence(timeout: 5), "The conversation isn't back as it was.")
    }

    /// "Can you fix my calendar?" is answered from the calendar itself: what is doubled, what clashes, and Hide.
    @MainActor
    func testTheCalendarIsLookedThrough() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedCalendarCheck", "-InglenookOpenTab", "Ask"])
        type("Can you fix my calendar? There's lots of clashes and duplicate calendars. What do I need to do??", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "Two calendars hold the same 2 events: Family (iCloud) and Family (Google). Hide one?")
            .waitForExistence(timeout: 10), "The doubled calendar isn't named.")
        XCTAssertTrue(text(containing: "One clash").exists, "The clash isn't said.")
        XCTAssertFalse(app.buttons["Open Tidy"].exists, "Tidy is offered with nothing for it to do.")
        snap("What is wrong with the calendar")
        let hide = app.buttons["calendar-check-hide"].firstMatch
        XCTAssertTrue(find(hide), "There is no button to hide one.")
        hide.tap()
        let show = app.buttons["calendar-check-show"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 5), "It wasn't hidden.")
        snap("One calendar hidden")
        show.tap()
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "It didn't come back.")
    }

    /// With nothing wrong it says what it looked at, and lists nothing.
    @MainActor
    func testATidyCalendarSaysWhatWasLookedAt() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedCalendarCheck", "-InglenookSeedQuiet", "-InglenookOpenTab", "Ask"])
        type("Any clashes?", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "Nothing overlaps. I looked at 2 events in 1 calendar").waitForExistence(timeout: 10),
                      "It doesn't say what it looked at.")
        snap("Nothing wrong with the calendar")
    }

    /// "Yes", typed, does what the button does for an offer about Inglenook's own data: going back to an earlier
    /// conversation, and hiding a doubled calendar.
    @MainActor
    func testAYesInWordsTakesUpAnOffer() throws {
        try launch(brain: .scripted, script: ["choir": ["reply": "Ella asked for blue ones."]],
                   arguments: ["-InglenookSeedAskThread", "-InglenookAskThreadAge", "60",
                               "-InglenookSaysToTalk", "What about those choir folders?"])
        let words = answer("Ella asked for blue ones."), conversation = app.buttons["home-conversation"].firstMatch
        if !words.waitForExistence(timeout: 8), conversation.exists { conversation.tap() }
        // The thread is at its end, so the answer may be above what waits and what is offered.
        XCTAssertTrue(words.waitForExistence(timeout: 10) || findAbove(words), "What was said wasn't answered.")
        XCTAssertTrue(find(app.buttons["carry-on-from-it"].firstMatch), "Going back isn't offered.")
        snap("Going back is offered")
        type("Yes please", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(app.buttons["carry-on-from-it"].firstMatch.waitForNonExistence(timeout: 5), "A yes didn't take it up.")
        hideKeyboard()
        // Asked again at the end of the earlier conversation, so what was said there before is above.
        XCTAssertTrue(answer("Ella asked for blue ones.").waitForExistence(timeout: 10), "It wasn't asked again there.")
        XCTAssertTrue(findAbove(text(containing: "Is there anything to buy before Saturday?")), "It didn't go back to the earlier conversation.")
        app.terminate()

        try launch(brain: .scripted, arguments: ["-InglenookSeedCalendarCheck", "-InglenookOpenTab", "Ask"])
        type("Tidy my calendar", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "Hide one?").waitForExistence(timeout: 10))
        type("Yes, hide it", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "Done. Family (Google) is hidden in Inglenook.").waitForExistence(timeout: 5), "A yes didn't hide it.")
        snap("Hidden with a word")
    }

    /// A change waiting on a card that hasn't just been said back isn't made by a yes in words, such as one kept
    /// across a lock: it says it needs a tap, with the card under it (`SpokenYesFlowTests` has the rest).
    @MainActor
    func testAYesInWordsNeverConfirmsACard() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedAskThread", "-InglenookOpenTab", "Ask"])
        type("Yes", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "so it needs your tap").waitForExistence(timeout: 5), "It doesn't say it needs a tap.")
        XCTAssertTrue(find(app.buttons["Confirm"].firstMatch), "The button has gone.")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Confirm'")).count, 1, "The card shows twice.")
        snap("A yes that needs a tap")
    }
}
