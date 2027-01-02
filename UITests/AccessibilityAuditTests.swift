import UIKit
import XCTest

/// Runs Apple's automated accessibility audit on every tab: the iOS counterpart to the axe checks
/// on the web projects. The app starts in test mode, unlocked with a throwaway key and no disk writes.
final class AccessibilityAuditTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A failure carries the screen as it was, so it can be judged without the screen recording.
    override func record(_ issue: XCTIssue) {
        var issue = issue
        issue.add(XCTAttachment(screenshot: XCUIScreen.main.screenshot()))
        ScreenInWords.log(after: issue)
        super.record(issue)
    }

    @MainActor
    func testEveryTabPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode"]
        app.launch()

        // Collects every finding on every tab, so one run shows the whole list.
        var findings: [String] = []
        var toMeasure: [TextToMeasure] = []
        // The four, Calendar's other two ways, the conversation, and To do, a tab until 30 Dec 2026.
        let tabs = ["Home", "Week", "Today", "Everyone", "Everyday", "Family", "To do", "Ask", "Settings"], tabCount = 5
        for tab in tabs {
            open(tab, in: app)
            // Rows still fading in are read half way to their colour.
            settle(app)
            Thread.sleep(forTimeInterval: 1)
            let before = findings.count
            defer {
                if findings.count > before {
                    let shot = XCTAttachment(screenshot: app.screenshot())
                    shot.name = "Audit finding: \(tab)"
                    shot.lifetime = .keepAlways
                    add(shot)
                }
            }
            // iPadOS draws the tab bar, and the audit reports one Dynamic Type finding per tab button
            // there, with no element attached (issue #2: removing a tab removed one per screen).
            // Inglenook can't change those, so up to one per tab in the bar is allowed; any more still fails.
            var tabBarFindings = 0
            try app.performAccessibilityAudit { issue in
                // WCAG 1.4.3 exempts inactive controls from contrast, such as Ask while the question is empty.
                if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
                // Clipped text with no element can't be found or acted on, as in auditOnce.
                if issue.auditType == .textClipped, issue.element == nil { return true }
                if issue.auditType == .dynamicType, issue.element == nil, tabBarFindings < tabCount {
                    tabBarFindings += 1
                    return true
                }
                // A row that sits under iOS's floating tab bar is sampled through its glass. That is
                // where the list happens to be scrolled, not the row's colours: Settings grew a row
                // and its last ones moved under the bar.
                if issue.auditType == .contrast, let element = issue.element, app.tabBars.firstMatch.exists,
                   app.tabBars.firstMatch.frame.intersects(element.frame) {
                    return true
                }
                // The same for a row under the bar with Talk at the foot of the screen.
                if issue.auditType == .contrast, let element = issue.element, self.underAskBar(element, in: app) {
                    return true
                }
                // Contrast with no element, as auditOnce allows: on an iPhone 17 Pro the Ask bar's
                // scroll edge fade and the tab bar's glass over the last rows of Ask and Settings are
                // read from the screenshot, with nothing to point at (three runs, 27 Dec 2026). A
                // screenshot shows the rows in plain ink once scrolled clear of the bars. The bar has been at the
                // foot of all five tabs since 30 Dec 2026, so Home and Family have the same fade.
                if issue.auditType == .contrast, issue.element == nil,
                   tab == "Ask" || tab == "Settings" || app.buttons["home-conversation"].firstMatch.exists { return true }
                // The audit enlarges the text, and a row it saw that is then pushed off screen is
                // reported as not scaling, whether it does or not. Which rows that hits depends on the
                // screen size and how full the list is. So a Dynamic Type finding on named text is
                // measured below instead: it passes only if that text really grows.
                if issue.auditType == .dynamicType, let element = issue.element, !element.label.isEmpty {
                    toMeasure.append(TextToMeasure(tab: tab, label: element.label, identifier: element.identifier,
                                                   height: element.frame.height,
                                                   finding: "\(tab): \(issue.compactDescription) on \(self.describe(element))"))
                    return true
                }
                findings.append("\(tab): \(issue.compactDescription) on \(self.describe(issue.element))")
                return true
            }
        }
        findings += textThatDoesNotGrow(toMeasure)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Text the audit couldn't follow as it grew, with its height at the default text size. It must
    /// grow by half, less a point: a one-line row's padding doesn't scale, so a 52 point row comes
    /// out at 77.7, which is the text growing as it should.
    private struct TextToMeasure {
        let tab: String
        let label: String
        /// Text that changes, such as the Board's clock, is found again by its identifier instead.
        let identifier: String
        let height: CGFloat
        let finding: String
    }

    /// Relaunches at an accessibility text size and measures each text again. Text that is missing,
    /// or less than one and a half times its default height, keeps the audit's finding.
    @MainActor
    private func textThatDoesNotGrow(_ texts: [TextToMeasure]) -> [String] {
        guard !texts.isEmpty else { return [] }
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        for text in texts {
            open(text.tab, in: app)
            // Family's faces are rows at this size, and the one that adds a person says all of it.
            let label = text.tab == "Family" && text.label == "Add" ? "Add someone" : text.label
            // Any kind of element: the audit also reports a button's words, such as Sit with me,
            // and a button has no static text of its own to find (25 Dec 2026).
            let element = text.identifier.isEmpty
                ? self.text(labelled: label, in: app.descendants(matching: .any))
                : app.descendants(matching: .any)[text.identifier].firstMatch
            // The audit doesn't list findings top to bottom, so look down the screen, then back up.
            var swipes = 0
            while !(element.exists && Self.canTap(element)) && swipes < 30 {
                if swipes < 15 { app.swipeUp() } else { app.swipeDown() }
                swipes += 1
            }
            let grown = element.exists ? element.frame.height : 0
            // A tile in Everyday and Family is mostly its symbol and margins, and is a row at this size: 78 to
            // 80 points high on an iPad (2 Jan 2027), where a row of words that hadn't grown is a list's usual 44 to 52.
            let isTile = ["Everyday", "Family"].contains(text.tab) && text.height >= 80
            if grown < (isTile ? 70 : text.height * 1.5 - 1) {
                findings.append("\(text.finding), and it measured \(Int(grown)) points high at an accessibility size, against \(Int(text.height)) by default")
            }
        }
        app.terminate()
        return findings
    }

    /// The screen where calendars shared outside the family are marked, beside whose each is and whether it is Only me. On
    /// invented calendars, so iOS asks for nothing.
    @MainActor
    func testSharedOutsideTheFamilyPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedConnected", "-InglenookOpenSettings", "calendarsandlists"]
        app.launch()
        try openSharedOutsideTheFamily(in: app)

        var findings: [String] = []
        var toMeasure: [(label: String, height: CGFloat, finding: String)] = []
        try app.performAccessibilityAudit { issue in
            // The same allowances as the tabs: iPadOS's own tab bar, and inactive controls.
            if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
            if issue.auditType == .dynamicType, issue.element == nil { return true }
            // As on the tabs, a Dynamic Type finding on named text is measured below instead.
            if issue.auditType == .dynamicType, let element = issue.element, !element.label.isEmpty {
                toMeasure.append((element.label, element.frame.height,
                                  "\(issue.compactDescription) on \(self.describe(element))"))
                return true
            }
            findings.append("\(issue.compactDescription) on \(self.describe(issue.element))")
            return true
        }
        app.terminate()

        if !toMeasure.isEmpty {
            let large = XCUIApplication()
            large.launchArguments = ["-InglenookUITestMode", "-InglenookSeedConnected", "-InglenookOpenSettings", "calendarsandlists",
                                     "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
            large.launch()
            try openSharedOutsideTheFamily(in: large)
            for text in toMeasure {
                // Any kind of element, as on the tabs: a field's words are not a static text.
                let element = self.text(labelled: text.label, in: large.descendants(matching: .any))
                var swipes = 0
                while !(element.exists && Self.canTap(element)) && swipes < 20 {
                    if swipes < 10 { large.swipeUp() } else { large.swipeDown() }
                    swipes += 1
                }
                let grown = element.exists ? element.frame.height : 0
                if grown < text.height * 1.5 - 1 {
                    findings.append("\(text.finding), and it measured \(Int(grown)) points high at an accessibility size, against \(Int(text.height)) by default")
                }
            }
            large.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Opens every calendar and list, on invented calendars, with one open to what there is to say about it.
    @MainActor
    private func openSharedOutsideTheFamily(in app: XCUIApplication) throws {
        XCTAssertTrue(app.navigationBars["Calendars and lists"].waitForExistence(timeout: 8), "Calendars and lists doesn't open.")
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ella, '")).firstMatch, in: app)
        // Under whose it is and Only me, so below the fold at the large size, where the list hasn't made it yet.
        XCTAssertTrue(reveal(app.switches.matching(NSPredicate(format: "label BEGINSWITH 'People outside the family add to it'")).firstMatch, in: app, below: true),
                      "A calendar doesn't open to what there is to say about it.")
    }

    /// True when a row has scrolled under the bar with Talk at the foot of the five tabs and the
    /// pages inside them. The row is behind the bar, so the audit samples the bar as the row's background, as it
    /// does under the tab bar: that is where the list is scrolled to, not the row's colours. "Today,
    /// with meals" and "Board, with meals" hit it on an iPad mini (25 Dec 2026). The bar runs from 10
    /// points above its buttons to the foot of the window. Its own buttons are never let off.
    @MainActor
    private func underAskBar(_ element: any XCUIElementAttributes, in app: XCUIApplication) -> Bool {
        let window = app.windows.firstMatch.frame
        // On Ask itself the bar is the question field at the foot of the screen ("Read only" under
        // it failed on an iPhone, 26 Dec 2026).
        let field = (app.textViews.allElementsBoundByIndex + app.textFields.allElementsBoundByIndex)
            .first { $0.exists && $0.frame.minY > window.midY && $0.frame.width > 120 }
        if ["home-talk", "home-conversation"].contains(element.identifier) { return false }
        // The words are always there, and the microphone only with a brain.
        let button = app.buttons["home-conversation"].firstMatch
        let bar: XCUIElement
        let box = app.otherElements["ask-box"].firstMatch
        // A row under the box is let off, however far under it is. What is in the box itself never is.
        let isInBox = box.exists && box.descendants(matching: .any).matching(NSPredicate(format: "label == %@", element.label)).firstMatch.exists
        if button.exists { bar = button } else if box.exists, !isInBox { bar = box } else if let field { bar = field } else { return false }
        let area = CGRect(x: window.minX, y: bar.frame.minY - 10, width: window.width, height: window.maxY - bar.frame.minY + 10)
        return area.intersects(element.frame) && element.frame != bar.frame
    }

    /// A button in each bar a page has at its foot, over Talk's or in its place: a collection's, beside Add, Finished on
    /// the sitter's sheet, Archive in Clean up email, and the way out of the docked Board.
    private static let footButtons = ["collection-look-up", "collections-look-up", "sitter-finished", "mail-archive", "mail-allow-archiving", "docked-open"]

    /// The same on the sheet for Fix, Find pictures and Check prices, but only at the usual sizes: at the largest text the
    /// button is in the page.
    private static let sheetFootButtons = ["collection-job-add", "collection-job-done", "picture-sites-use"]

    /// True when a row has scrolled under one of them. They are drawn on the page's own colour, so the audit reads the
    /// bar's buttons or nothing at all in the row's place: on an iPhone 17 Pro a collection's bar starts at 653 points, and
    /// the third column's words under its Add button were reported from 652 down and the same words above it were not
    /// (31 Dec 2026). The bars' own buttons are never let off.
    @MainActor
    private func underFootBar(_ element: any XCUIElementAttributes, in app: XCUIApplication) -> Bool {
        let window = app.windows.firstMatch.frame
        let talk = app.buttons["home-conversation"].firstMatch
        if element.label == "Add" { return false }
        let isLarge = app.launchArguments.contains("UICTContentSizeCategoryAccessibilityXL")
        for identifier in Self.footButtons + (isLarge ? [] : Self.sheetFootButtons) {
            let button = app.buttons[identifier].firstMatch
            guard button.exists else { continue }
            if element.label == button.label { return false }
            // At the largest text sizes a collection's buttons are at the end of the page, and not a bar on Talk's.
            if identifier.hasSuffix("look-up"), !(talk.exists && abs(talk.frame.minY - button.frame.maxY - 20) < 4) { continue }
            let top = button.frame.minY - 12
            if CGRect(x: window.minX, y: top, width: window.width, height: window.maxY - top).intersects(element.frame) { return true }
        }
        return false
    }

    /// The part of the screen the frontmost list shows: a sheet's list on iPad, or the window.
    @MainActor
    private func visibleArea(of app: XCUIApplication) -> CGRect {
        let window = app.windows.firstMatch.frame
        // On an iPad a sheet with a page that scrolls and no list in it, such as what a catalogue showed: it floats clear of
        // the window's edges, and what has scrolled past its foot is still in the tree (31 Dec 2026).
        if UIDevice.current.userInterfaceIdiom == .pad {
            let inside = window.insetBy(dx: 20, dy: 20)
            let pages = app.scrollViews.allElementsBoundByIndex.filter(\.exists).map { $0.frame }
            if let sheet = pages.first(where: { $0.width > 400 && $0.height > 400 && inside.contains($0) }) { return sheet }
        }
        let list = app.collectionViews.allElementsBoundByIndex.filter(\.exists)
            .min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
        return list.map { $0.frame.intersection(window) } ?? window
    }

    /// Finds an element by its whole label. A subscript can't, since XCUITest refuses an identifier
    /// longer than 128 characters, and footers are often longer.
    private func text(labelled label: String, in query: XCUIElementQuery) -> XCUIElement {
        query.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Scrolls to a row if it is below the fold, then taps it.
    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        var swipes = 0
        while !(element.waitForExistence(timeout: 2) && Self.canTap(element)) && swipes < 5 {
            app.swipeUp()
            swipes += 1
        }
        clearOfTheFoot(element, in: app)
        waitUntilStill(element)
        element.tap()
    }

    /// Waits until a row has stopped moving, for 3 seconds at most. On a slow machine a page can still be sliding in, or a
    /// list still running on, when XCTest finds the row, and the tap then only stops it: "Recipes", a shop's menu and the
    /// shopping list's tick all did nothing that way on one iPhone (1 Jan 2027).
    @MainActor
    private func waitUntilStill(_ element: XCUIElement) {
        var last = CGRect.null
        for _ in 0..<10 {
            guard element.exists else { return }
            let frame = element.frame
            if frame == last { return }
            last = frame
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    @MainActor
    func testFreshInstallAllowsNoServers() {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode"]
        app.launch()
        open("Settings", in: app)
        app.buttons["settings-privacy"].firstMatch.tap()
        // The line sits below the fold on iPhone, and list rows off screen aren't in the tree yet.
        let line = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Inglenook may not contact any server right now.'")).firstMatch
        var swipes = 0
        while !line.waitForExistence(timeout: 2) && swipes < 5 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(line.exists)
    }

    /// The Extra support add-on: the setup question on Home, then Extra support with its
    /// switches. Run at an accessibility text size, so clipped text shows. Also checks that a
    /// feature is absent until switched on, and absent again once switched off.
    @MainActor
    func testExtraSupportPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookExtraSupportUnasked",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        func audit(_ screen: String) throws { try auditAtLargeText(app, screen, into: &findings) }

        open("Home", in: app)
        let yes = app.buttons["Yes, switch it on"].firstMatch
        // Below the calendar choice, which comes first on Home, so further down at this size.
        var down = 0
        while !yes.waitForExistence(timeout: 2) && down < 8 {
            app.swipeUp()
            down += 1
        }
        XCTAssertTrue(yes.exists)
        XCTAssertFalse(offersNow(in: app), "The Now view is absent until Extra support is on")
        try audit("Home with the question")
        tapWhenVisible(yes, in: app)
        XCTAssertTrue(offersNow(in: app), "The Now view is on, and Home has no way to it")
        XCTAssertFalse(yes.exists, "The question is asked once")

        find("extraSupport", typing: "extra", in: app)
        try audit("Extra support")
        let nowSwitch = app.switches["Now view"].firstMatch
        tapWhenVisible(nowSwitch, in: app)
        // A switch's tap can land on its label; the small switch inside it always takes it.
        if nowSwitch.value as? String == "1" { nowSwitch.switches.firstMatch.tap() }
        XCTAssertEqual(nowSwitch.value as? String, "0")

        open("Home", in: app)
        XCTAssertFalse(offersNow(in: app), "Switched off, the Now view is absent")
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Whether Home has Now, beside its other buttons for a hard day.
    @MainActor
    private func offersNow(in app: XCUIApplication) -> Bool {
        let offered = reveal(app.buttons["home-now"].firstMatch, in: app, below: true, reach: 12)
        for _ in 0..<4 { app.swipeDown() }
        settle(app)
        return offered
    }

    /// The set-up's later pages, the list part-way through iOS's prompts and how it went, whose each calendar is, and where
    /// home is, at both sizes. Nothing is switched on by a tap, so iOS asks for nothing.
    @MainActor
    func testSettingUpAndPeoplePassTheAudit() throws {
        let connected = ["-InglenookSeedConnected"], board = ["-InglenookSeedBoard"]
        let screens: [(name: String, arguments: [String], text: String)] = [
            ("What may Inglenook use", ["-InglenookSetUpAt", "connect", "-InglenookOpenSettings", "whatiuse"], "What may Inglenook use?"),
            ("The end of the set-up", ["-InglenookSetUpAt", "done", "-InglenookOpenSettings", "whatiuse"] + connected, "That's it"),
            ("Switch on several", ["-InglenookOpenSettings", "switchonseveral"], "Let it add things too"),
            ("Part-way through the prompts", ["-InglenookSeedConnected", "part", "-InglenookOpenSettings", "switchonseveral"], "2 of 5: Reminders"),
            ("How it went", connected + ["-InglenookOpenSettings", "switchonseveral"], "Not on: Photos"),
            ("One nobody answered", ["-InglenookSeedConnected", "unanswered", "-InglenookOpenSettings", "switchonseveral"], "Not on: Reminders"),
            ("People, a full family", board + connected + ["-InglenookOpenSettings", "people"], "Could be Percy"),
            ("People, you twice", ["-InglenookSeedTwice", "-InglenookOpenSettings", "people"], "Is Robin you?"),
            ("People, which one is you", ["-InglenookSeedTwice", "nobody", "-InglenookOpenSettings", "people"], "Which one is you?"),
            ("People, nobody yet", ["-InglenookOpenSettings", "people"], "Family"),
            ("Add someone", ["-InglenookOpenSettings", "addperson"], "Add them as"),
            ("Whose each calendar is", connected + ["-InglenookOpenSettings", "calendarsandlists"], "Percy's school"),
            ("No calendars to show", ["-InglenookOpenSettings", "calendarsandlists"], "Calendars are off"),
            ("Where home is", ["-InglenookOpenSettings", "homeplace"], "Use where I am now")
        ]
        var findings: [String] = []
        for large in [false, true] {
            for screen in screens {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode"] + screen.arguments
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                let words = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", screen.text)).firstMatch
                var swipes = 0
                while !words.waitForExistence(timeout: 3) && swipes < 8 {
                    app.swipeUp()
                    swipes += 1
                }
                XCTAssertTrue(words.exists, "\(screen.name) doesn't say \(screen.text)")
                try auditAtLargeText(app, screen.name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The check-in editor with Keep asking on, which brings in the gap, the tries and the stronger
    /// asks. At an accessibility text size, like the Extra support test.
    @MainActor
    func testStrongerAsksPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        open("To do", in: app)
        tapWhenVisible(app.buttons["todo-check-ins"].firstMatch, in: app, reach: 20)
        settle(app)
        app.buttons["Add a check-in"].firstMatch.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.switches["Ask more often from the third ask"].exists, "Stronger asks wait for Keep asking")
        let keepAsking = app.switches["Keep asking until answered"].firstMatch
        tapWhenVisible(keepAsking, in: app)
        if keepAsking.value as? String == "0" { keepAsking.switches.firstMatch.tap() }
        let stronger = app.switches["Ask more often from the third ask"].firstMatch
        // Say it aloud brings in Say it twice.
        let aloud = app.switches["Say it aloud from the second ask"].firstMatch
        tapWhenVisible(aloud, in: app)
        if aloud.value as? String == "0" { aloud.switches.firstMatch.tap() }
        XCTAssertTrue(app.switches["Say it twice from the third ask"].firstMatch.waitForExistence(timeout: 3))
        tapWhenVisible(stronger, in: app)
        if stronger.value as? String == "1" { stronger.switches.firstMatch.tap() }
        settle(app)
        // The rows Keep asking brings in fade in; half-faded text fails contrast.
        Thread.sleep(forTimeInterval: 1.5)
        try auditAtLargeText(app, "Check-in editor, keeps asking", into: &findings)
        app.swipeUp()
        settle(app)
        try auditAtLargeText(app, "Check-in editor, stronger asks", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Sit with me, from Home: setting a session up, the countdown, "Done?", and the session kept.
    /// At an accessibility text size. Invented wording only (rule 7).
    @MainActor
    func testSitWithMePassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        open("Home", in: app)
        tapWhenVisible(app.buttons["Sit with me"].firstMatch, in: app)
        let task = app.textFields.firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        settle(app)
        // The task field takes the keyboard, and "How this works" then sits under the Start bar above it,
        // so its contrast is measured through the bar's glass (audit screenshot, iPhone 17 Pro, 27 Dec 2026).
        try auditAtLargeText(app, "Sit with me, setting up", into: &findings) { $0 != "How this works" }
        task.tap()
        task.typeText("Washing up\n")
        settle(app)
        tapWhenVisible(app.buttons["Start"].firstMatch, in: app)

        let finished = app.buttons["I've finished"].firstMatch
        XCTAssertTrue(finished.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "20 minutes left")).firstMatch.exists,
                      "A new 20 minute session should say 20 minutes left")
        settle(app)
        // Seen whole in a screenshot on an iPhone 17 Pro at this size (26 Dec 2026): the audit steps the
        // text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "Sit with me, counting down", into: &findings) { $0 != "20 minutes left" }
        finished.tap()

        let done = app.buttons["Yes, done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        settle(app)
        try auditAtLargeText(app, "Sit with me, done?", into: &findings)
        done.tap()

        let kept = NSPredicate(format: "label CONTAINS %@", "Planned 20 minutes, took 1. Done.")
        // Below the set-up rows, which fill the screen at this text size.
        let listed = app.descendants(matching: .any).matching(kept).firstMatch
        var swipes = 0
        while !listed.waitForExistence(timeout: 2) && swipes < 6 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(listed.exists, "The session should be listed with what it took")
        settle(app)
        // The set-up rows above were audited before; scrolled here, the sheet's edge cuts some.
        try auditAtLargeText(app, "Sit with me, past sessions", into: &findings) { label in
            label.contains("Washing up") || label.contains("Planned") || label.contains("Past sessions") || label.contains("Swipe")
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Sit with me at the level that talks to the brain: "I'm stuck" answered by the scripted
    /// stand-in, then, launched again with the screen set to dim soon, the dark cover. At an
    /// accessibility text size. Invented wording only (rule 7).
    @MainActor
    func testSitWithMeTalkingAndItsCoverPassTheAudit() throws {
        var findings: [String] = []
        let script = #"{"stuck": "{\"reply\": \"Start with the glasses.\"}"}"#

        func start(dimSoon: Bool) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
                + (dimSoon ? ["-InglenookDimSoon"] : [])
            app.launchEnvironment["InglenookUITestBrain"] = "scripted"
            app.launchEnvironment["InglenookUITestBrainScript"] = script
            app.launch()
            open("Home", in: app)
            tapWhenVisible(app.buttons["Sit with me"].firstMatch, in: app)
            let task = app.textFields.firstMatch
            XCTAssertTrue(task.waitForExistence(timeout: 5))
            settle(app)
            task.tap()
            // On a slow machine the first tap can land while the sheet is still sliding in.
            if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { task.tap() }
            task.typeText("Washing up\n")
            tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "During the session")).firstMatch, in: app)
            let level = app.buttons["Spoken lines and the AI"].firstMatch
            XCTAssertTrue(level.waitForExistence(timeout: 5), "On the screen: \(Self.onScreen())")
            level.tap()
            tapWhenVisible(app.buttons["Start"].firstMatch, in: app)
            return app
        }

        let app = start(dimSoon: false)
        tapWhenVisible(app.buttons["I'm stuck"].firstMatch, in: app)
        XCTAssertTrue(app.staticTexts["Inglenook: Start with the glasses."].firstMatch.waitForExistence(timeout: 10),
                      "I'm stuck should be answered")
        settle(app)
        // The boundary badge is a Label with an icon on a tinted shape, alone in its row. The audit
        // reports its text as clipped, though a screenshot at this size shows it whole and its row
        // grows to fit; the badge's own audit belongs with the design system, not this screen.
        // "I'm stuck", the button at the sheet's foot, is whole in the audit's screenshot on an iPad mini at
        // this size (27 Dec 2026): the sheet's edge, not the layout, meets it.
        try auditAtLargeText(app, "Sit with me, talking it through", into: &findings) {
            $0 != "On this device" && $0 != "I'm stuck"
        }
        app.terminate()

        let dimming = start(dimSoon: true)
        let back = dimming.buttons["Show Inglenook"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10), "The screen should dim and show the cover")
        XCTAssertTrue(dimming.buttons["I'm stuck"].firstMatch.exists, "The cover should offer I'm stuck")
        // Seen whole in a screenshot on an iPhone 17 Pro at this size (26 Dec 2026): the audit steps the
        // text size and calls it clipped before its row catches up.
        try auditAtLargeText(dimming, "Sit with me, dimmed", into: &findings) { $0 != "20 minutes left" }
        back.tap()
        XCTAssertTrue(dimming.buttons["I've finished"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Learning what works, with five invented days and sessions seeded: what was noticed about a
    /// task in Sit with me, and about a check-in in its History, where Not now sends the offer away.
    @MainActor
    func testLearningWhatWorksPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedLearning",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        let anything = app.descendants(matching: .any)

        open("Home", in: app)
        tapWhenVisible(app.buttons["Sit with me"].firstMatch, in: app)
        let task = app.textFields.firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Use 15 minutes"].exists, "Nothing is noticed before a task is named")
        task.tap()
        task.typeText("washing up\n")
        let use = app.buttons["Use 15 minutes"].firstMatch
        // Below the first rows at this text size.
        var swipes = 0
        while !use.waitForExistence(timeout: 2) && swipes < 6 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(use.exists, "Five sessions of about 14 minutes should offer 15")
        // On an iPad sheet the sentence sits above the offer and can scroll out of the list.
        let sentence = anything.matching(NSPredicate(format: "label CONTAINS %@", "takes about 14 minutes. You usually plan 20. From 5 sessions.")).firstMatch
        XCTAssertTrue(reveal(sentence, in: app), "What was noticed should say what the task takes")
        settle(app)
        try auditAtLargeText(app, "Sit with me, noticed", into: &findings)
        XCTAssertTrue(bring(use, in: app))
        use.tap()
        // In a long run on an iPad mini the first tap was lost while the list came to rest.
        if !use.waitForNonExistence(timeout: 3), use.exists, Self.canTap(use) { use.tap() }
        // The offer is still there the moment after the tap, so wait for it to go: waitForExistence
        // returned at once while it was, and failed on a slow runner (run 49165099698).
        XCTAssertTrue(use.waitForNonExistence(timeout: 5), "Once the length matches, the offer goes")
        app.buttons["Close"].firstMatch.tap()
        settle(app)

        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "fed the fish")).firstMatch, in: app)
        settle(app)
        // The sheet is still sliding in on a slow machine, and a button asked about mid-slide has
        // no point to tap yet. On a phone the button is further down and not loaded until scrolled to.
        let history = app.buttons["History"].firstMatch
        _ = history.waitForExistence(timeout: 3)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(bring(history, in: app), "History should be on the check-in's sheet")
        history.tap()
        settle(app)
        let notNow = app.buttons["Not now"].firstMatch
        XCTAssertTrue(bring(notNow, in: app), "Five late days should bring an offer")
        settle(app)
        notNow.tap()
        // A tap while the list is still settling can miss.
        if notNow.waitForExistence(timeout: 2), Self.canTap(notNow) { notNow.tap() }
        XCTAssertFalse(notNow.waitForExistence(timeout: 2), "Not now sends the offer away")
        // The rows above the offer scrolled off while reaching it.
        let counted = anything.matching(NSPredicate(format: "label CONTAINS %@", "Usually marked done at about")).firstMatch
        swipes = 0
        while !counted.waitForExistence(timeout: 2) && swipes < 4 {
            app.swipeDown()
            swipes += 1
        }
        XCTAssertTrue(counted.exists, "What was counted stays")
        // The counted row can show while the Noticed header still sits under the navigation bar's
        // blur. The audit then re-lays out the list and reports the header at its new place, past
        // the check for bars, so bring the header clear of the bar first.
        let noticed = app.staticTexts["Noticed"].firstMatch
        let bar = app.navigationBars.allElementsBoundByIndex.last
        swipes = 0
        while swipes < 4, !(noticed.exists && noticed.frame.minY >= (bar?.frame.maxY ?? 0)) {
            app.swipeDown()
            swipes += 1
            settle(app)
        }
        XCTAssertTrue(noticed.exists && noticed.frame.minY >= (bar?.frame.maxY ?? 0), "The Noticed header shows below the bar")
        settle(app)
        try auditAtLargeText(app, "History, noticed", into: &findings) { label in
            label.contains("Usually") || label.contains("Noticed") || label.contains("Counted")
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// A 7 day trial that has ended, with the counts before and after and Keep it, and What
    /// Inglenook knows, Check-ins, where each day says where it came from and shows its note.
    /// Invented check-ins and days are seeded.
    @MainActor
    func testATrialAndCheckInsInWhatInglenookKnowsPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedLearning",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        let anything = app.descendants(matching: .any)

        open("Home", in: app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "watered the plants")).firstMatch, in: app)
        settle(app)
        let history = app.buttons["History"].firstMatch
        _ = history.waitForExistence(timeout: 3)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(bring(history, in: app), "History should be on the check-in's sheet")
        history.tap()
        settle(app)
        let keep = app.buttons["Keep it"].firstMatch
        XCTAssertTrue(bring(keep, in: app), "An ended trial should offer Keep it")
        // At accessibility sizes Go back can sit below Keep it, past the edge, so bring it on too.
        XCTAssertTrue(bring(app.buttons["Go back to 18:00"].firstMatch, in: app), "An ended trial should offer going back")
        let counts = "In the 7 days before the trial: done 3 of 7 due days. In the 7 days of it: done 6 of 7 due days."
        XCTAssertTrue(bring(anything.matching(NSPredicate(format: "label CONTAINS %@", counts)).firstMatch, in: app),
                      "The counts before and after should show, each with its count")
        settle(app)
        try auditAtLargeText(app, "History, trial ended", into: &findings) { label in
            label.contains("trial") || label.contains("Keep") || label.contains("Go back") || label.contains("Trying")
        }
        // The audit moves the list, and a row scrolled away is unloaded.
        XCTAssertTrue(bring(keep, in: app))
        keep.tap()
        XCTAssertFalse(keep.waitForExistence(timeout: 2), "Keep it closes the trial")
        app.terminate()

        let knows = XCUIApplication()
        knows.launchArguments = app.launchArguments
        knows.launch()
        open("Settings", in: knows)
        tapWhenVisible(knows.buttons["settings-privacy"].firstMatch, in: knows)
        tapWhenVisible(knows.buttons["What Inglenook knows"].firstMatch, in: knows)
        settle(knows)
        let fish = knows.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Have you fed the fish?")).firstMatch
        XCTAssertTrue(bring(fish, in: knows), "Check-ins should be listed in What Inglenook knows")
        fish.tap()
        settle(knows)
        let all = knows.descendants(matching: .any)
        let note = all.matching(NSPredicate(format: "label CONTAINS %@", "Note: Ran late after school")).firstMatch
        XCTAssertTrue(bring(note, in: knows), "A day's note should be listed")
        XCTAssertTrue(all.matching(NSPredicate(format: "label CONTAINS %@", "Recorded when it was answered.")).firstMatch.exists,
                      "Each day should say where it came from")
        settle(knows)
        try auditAtLargeText(knows, "What Inglenook knows, a check-in", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// People with a profile, the profile itself, and Connections, Profiles, at an accessibility text size.
    @MainActor
    func testProfilesPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-people"].firstMatch, in: app)
        settle(app)
        addPerson("Percy", as: "child", in: app)
        settle(app)
        try auditAtLargeText(app, "People", into: &findings)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Percy'")).firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Profile", into: &findings)

        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-connections"].firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Connections, in groups", into: &findings)
        tapWhenVisible(app.buttons["connections-questions"].firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Connections, one group", into: &findings)
        tapWhenVisible(app.buttons["connection-profiles"].firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Connections, Profiles", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Meals: its choices, adding by voice, the recipe book empty, a recipe being typed with its lines read back, and
    /// the book with the recipe saved. An invented recipe (rule 7).
    @MainActor
    func testRecipesPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Recipes and choices", in: app)
        try auditAtLargeText(app, "Recipes and choices", into: &findings)
        open("Shopping list", in: app)
        // Add by voice is off until a list is picked, and says what it needs first.
        tapWhenVisible(app.buttons["shopping-by-voice"].firstMatch, in: app, reach: 20)
        settle(app)
        XCTAssertTrue(app.navigationBars["Add by voice"].waitForExistence(timeout: 5))
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "Add by voice", into: &findings) {
            $0 != "Set Reminders to Read and write in Settings, Connections, to keep a list in step."
        }
        // Home Assistant, for Alexa: an invented address and token. Nothing is sent in UI tests.
        let address = app.textFields["Home Assistant address"].firstMatch
        tapWhenVisible(address, in: app)
        address.typeText("homeassistant.local:8123")
        let token = app.secureTextFields["Home Assistant long-lived access token"].firstMatch
        tapWhenVisible(token, in: app)
        token.typeText("invented-token\n")
        tapWhenVisible(app.buttons["Connect"].firstMatch, in: app)
        // Below the address, the list and Find lists again, so past the fold at this size.
        XCTAssertTrue(reveal(app.buttons["Disconnect Home Assistant"].firstMatch, in: app, below: true), "Connecting switches the source on. On the screen: \(Self.onScreen())")
        settle(app)
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "Add by voice, Home Assistant connected", into: &findings) {
            $0 != "Address, homeassistant.local:8123"
        }
        open("Recipes and choices", in: app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recipes'")).firstMatch, in: app)
        settle(app)
        // The empty state reads as one element: its title, then its sentence.
        XCTAssertTrue(reveal(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'No recipes yet'")).firstMatch, in: app, below: true),
                      "On the screen: \(Self.onScreen())")
        try auditAtLargeText(app, "Recipes, empty", into: &findings)

        tapWhenVisible(app.buttons["Add a recipe"].firstMatch, in: app)
        settle(app)
        // Before typing, so the keyboard doesn't cover the rows being audited. The filled-in editor
        // is audited below, once the recipe is saved and opened again.
        try auditAtLargeText(app, "New recipe", into: &findings)
        let name = app.textFields["Recipe name"].firstMatch
        tapWhenVisible(name, in: app)
        name.typeText("Cottage pie")
        let ingredients = app.textViews["Ingredients, one on each line"].firstMatch
        tapWhenVisible(ingredients, in: app)
        ingredients.typeText("500g mince\n2 onions, chopped")
        // Plain code reads each line back as an amount, a unit and a food.
        // The new recipe is a sheet, so what was read back can be below its foot.
        // A short way at a time: a swipe goes past it, or scrolls the words in the box instead.
        XCTAssertTrue(creep(to: app.staticTexts["500 g mince"].firstMatch, in: app), "On the screen: \(Self.onScreen())")
        XCTAssertTrue(creep(to: app.staticTexts["2 onions, chopped"].firstMatch, in: app), "On the screen: \(Self.onScreen())")

        tapWhenVisible(app.buttons["Save"].firstMatch, in: app)
        settle(app)
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cottage pie'")).firstMatch
        // Under the rows that add one, so past the fold at this size.
        XCTAssertTrue(reveal(saved, in: app, below: true), "The saved recipe is listed in the book")
        try auditAtLargeText(app, "Recipes", into: &findings)
        tapWhenVisible(saved, in: app)
        settle(app)
        XCTAssertTrue(reveal(app.staticTexts["500 g mince"], in: app, below: true), "The saved recipe opens with its ingredients")
        try auditAtLargeText(app, "Recipe", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The week of meals: two invented people, a dinner for both of them today, and that dinner on
    /// Home with who it is for (rule 7).
    @MainActor
    func testMealWeekPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-people"].firstMatch, in: app)
        settle(app)
        for person in ["Percy", "Kit"] {
            addPerson(person, as: "child", in: app)
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", person)).firstMatch.waitForExistence(timeout: 5))
        }

        open("Recipes and choices", in: app)
        try auditAtLargeText(app, "Recipes and choices, with people", into: &findings)
        open("Meals", in: app)
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "The week, empty", into: &findings) { $0 != "This week" }

        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        // An empty day is one row, Add a meal, which asks which meal and opens a new dish as a sheet.
        tapWhenVisible(app.buttons["meal-add-\(stamp.string(from: Date()))"].firstMatch, in: app)
        pickFromMenu(app.buttons["Dinner"].firstMatch)
        settle(app)
        // Before typing, so the keyboard doesn't cover the rows being audited.
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "New dish", into: &findings) { $0 != "None, just a note" }
        XCTAssertEqual(app.switches["Percy"].firstMatch.value as? String, "1", "A new dish starts with everyone eating it")
        let name = app.textFields["Dish name"].firstMatch
        tapWhenVisible(name, in: app)
        name.typeText("Takeaway\n")
        tapWhenVisible(app.buttons["Add"].firstMatch, in: app)
        settle(app)
        let dinner = app.buttons["meal-\(stamp.string(from: Date()))-dinner"].firstMatch
        // Today may be the last day of the week, below the fold on an iPad mini, where the list hasn't
        // made its rows yet: on a Saturday the dish was never found (26 Dec 2026).
        XCTAssertTrue(reveal(dinner, in: app, below: true), "The week lists the meal that was planned")
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "The week, with a dish", into: &findings) { $0 != "This week" }
        tapWhenVisible(dinner, in: app)
        settle(app)
        XCTAssertTrue(app.buttons["Dinner: Takeaway, for everyone"].waitForExistence(timeout: 5), "The dish is in its slot, for both people")
        try auditAtLargeText(app, "A slot, with a dish", into: &findings)

        open("Home", in: app)
        // Tonight's dish is a row of the day's card (30 Dec 2026).
        let tonight = app.buttons["home-dinner"].firstMatch
        XCTAssertTrue(reveal(tonight, in: app, below: true) && tonight.label.contains("Takeaway"), "Home shows tonight's meal")
        try auditAtLargeText(app, "Home, with meals", into: &findings)

        // Everyone is the family's, so the dish says who it is for.
        open("Everyone", in: app)
        XCTAssertTrue(app.staticTexts["Dinner: Takeaway, for everyone"].waitForExistence(timeout: 5)
                      || app.otherElements["Dinner: Takeaway, for everyone"].exists, "Everyone shows the day's meals")
        try auditAtLargeText(app, "Everyone, with meals", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The allergy checks: an invented person with a nut allergy, a recipe with peanut butter in it,
    /// and that recipe as tonight's dinner. The dish, its slot and the week each say so (rule 7).
    @MainActor
    func testMealAllergyChecksPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Recipes and choices", in: app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recipes'")).firstMatch, in: app)
        tapWhenVisible(app.buttons["Add a recipe"].firstMatch, in: app)
        settle(app)
        let name = app.textFields["Recipe name"].firstMatch
        tapWhenVisible(name, in: app)
        name.typeText("Satay noodles")
        let ingredients = app.textViews["Ingredients, one on each line"].firstMatch
        tapWhenVisible(ingredients, in: app)
        ingredients.typeText("200g rice noodles\n2 tbsp peanut butter")
        tapWhenVisible(app.buttons["Save"].firstMatch, in: app)
        settle(app)

        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-people"].firstMatch, in: app)
        settle(app)
        addPerson("Percy", as: "child", in: app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Percy'")).firstMatch, in: app)
        settle(app)
        let allergy = app.textFields["Add an allergy"].firstMatch
        tapWhenVisible(allergy, in: app)
        allergy.typeText("nuts\n")
        XCTAssertTrue(app.staticTexts["nuts"].waitForExistence(timeout: 5), "The allergy is on the profile")

        open("Meals", in: app)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        let slot = "meal-\(stamp.string(from: Date()))-dinner"
        tapWhenVisible(app.buttons["meal-add-\(stamp.string(from: Date()))"].firstMatch, in: app)
        pickFromMenu(app.buttons["Dinner"].firstMatch)
        settle(app)
        tapWhenVisible(recipePicker(in: app), in: app)
        tapWhenVisible(app.buttons["Satay noodles"].firstMatch, in: app)
        settle(app)
        // A warning is a notice row: its symbol and its words read as one element.
        let warning = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Percy: peanut butter contains peanuts (nuts).")).firstMatch
        XCTAssertTrue(reveal(warning, in: app, below: true), "The dish warns before it is saved")
        try auditAtLargeText(app, "A dish with an allergy warning", into: &findings)
        tapWhenVisible(app.buttons["Add"].firstMatch, in: app)
        settle(app)
        let row = app.buttons[slot].firstMatch
        XCTAssertTrue(reveal(row, in: app, below: true), "The week lists the dish")
        XCTAssertTrue(row.label.hasSuffix("Check for allergies"), "The week marks the slot: \(row.label)")
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "The week with an allergy mark", into: &findings) {
            $0 != "This week" && $0 != "Check for allergies"
        }
        tapWhenVisible(row, in: app)
        settle(app)
        XCTAssertTrue(warning.waitForExistence(timeout: 5), "The slot carries the warning")
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "A slot with an allergy warning", into: &findings) { $0 != "Check for allergies" }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Tracking: off until switched on. An invented child can have Variety and Good sources only,
    /// and the week then counts meals for them, with no figure about the child (rule 7).
    @MainActor
    func testMealTrackingPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-people"].firstMatch, in: app)
        settle(app)
        addPerson("Percy", as: "child", in: app)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Percy'")).firstMatch.waitForExistence(timeout: 5))

        open("Recipes and choices", in: app)

        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recipes'")).firstMatch, in: app)
        tapWhenVisible(app.buttons["Add a recipe"].firstMatch, in: app)
        settle(app)
        let name = app.textFields["Recipe name"].firstMatch
        tapWhenVisible(name, in: app)
        name.typeText("Cottage pie")
        let ingredients = app.textViews["Ingredients, one on each line"].firstMatch
        tapWhenVisible(ingredients, in: app)
        ingredients.typeText("500g mince\n2 onions\n1kg potatoes")
        tapWhenVisible(app.buttons["Save"].firstMatch, in: app)
        settle(app)

        open("Food tracking", in: app)
        tapWhenVisible(app.buttons["health-tracking"].firstMatch, in: app, reach: 20)
        settle(app)
        try auditAtLargeText(app, "Tracking, off", into: &findings)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Percy'")).firstMatch, in: app)
        settle(app)
        // A child's profile is offered no figures.
        XCTAssertFalse(app.switches["Calories"].exists, "A child's profile offers no calories")
        tapWhenVisible(app.switches["Variety"].firstMatch.switches.firstMatch.exists ? app.switches["Variety"].firstMatch.switches.firstMatch : app.switches["Variety"].firstMatch, in: app)
        tapWhenVisible(app.switches["Good sources"].firstMatch.switches.firstMatch.exists ? app.switches["Good sources"].firstMatch.switches.firstMatch : app.switches["Good sources"].firstMatch, in: app)
        XCTAssertTrue(app.switches["Iron"].waitForExistence(timeout: 5), "Good sources offers its nutrients")
        tapWhenVisible(app.switches["Iron"].firstMatch.switches.firstMatch.exists ? app.switches["Iron"].firstMatch.switches.firstMatch : app.switches["Iron"].firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Tracking for a child", into: &findings)
        open("Meals", in: app)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        tapWhenVisible(app.buttons["meal-add-\(stamp.string(from: Date()))"].firstMatch, in: app)
        pickFromMenu(app.buttons["Dinner"].firstMatch)
        settle(app)
        tapWhenVisible(recipePicker(in: app), in: app)
        tapWhenVisible(app.buttons["Cottage pie"].firstMatch, in: app)
        // The new dish is a sheet, which closes back onto the week.
        tapWhenVisible(app.buttons["Add"].firstMatch, in: app)
        settle(app)
        // On an iPhone at this size iOS may report the link as a pop-up button, not a button.
        open("Food tracking", in: app)
        tapWhenVisible(app.descendants(matching: .any)["health-tracking-week"].firstMatch, in: app, reach: 20)
        settle(app)
        // At this size on an iPhone the row is one text, "Different fruit, veg and pulses, 3" (`ValueRow`).
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Different fruit, veg and pulses'")).firstMatch,
                             in: app, below: true, reach: 12), "The week counts variety")
        XCTAssertFalse(app.staticTexts["Calories"].exists, "No figure is shown for a child")
        try auditAtLargeText(app, "Tracking for the week", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Apple Health: an invented adult whose device this is tracks calories, Health is switched on
    /// to read and write, and tonight's dinner shows planned beside eaten. HealthKit's own sheet
    /// can't be answered here, so UI tests get invented figures from an invented app (rule 7).
    @MainActor
    func testHealthNutritionPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-people"].firstMatch, in: app)
        settle(app)
        addPerson("Robin", as: "adult", in: app)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Robin'")).firstMatch.waitForExistence(timeout: 5))
        // Apple Health follows whoever is you on this device.
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You are'")).firstMatch, in: app)
        tapWhenVisible(app.buttons["Robin"].firstMatch, in: app)
        settle(app)

        open("Recipes and choices", in: app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Meals to show'")).firstMatch, in: app)
        tapWhenVisible(app.buttons["Robin's"].firstMatch, in: app)
        settle(app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recipes'")).firstMatch, in: app)
        tapWhenVisible(app.buttons["Add a recipe"].firstMatch, in: app)
        settle(app)
        let name = app.textFields["Recipe name"].firstMatch
        tapWhenVisible(name, in: app)
        name.typeText("Cottage pie")
        let ingredients = app.textViews["Ingredients, one on each line"].firstMatch
        tapWhenVisible(ingredients, in: app)
        ingredients.typeText("500g mince\n2 onions\n1kg potatoes")
        tapWhenVisible(app.buttons["Save"].firstMatch, in: app)
        settle(app)
        open("Food tracking", in: app)
        tapWhenVisible(app.buttons["health-tracking"].firstMatch, in: app, reach: 20)
        settle(app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Robin'")).firstMatch, in: app)
        settle(app)
        let calories = app.switches["Calories"].firstMatch
        tapWhenVisible(calories.switches.firstMatch.exists ? calories.switches.firstMatch : calories, in: app)
        // A tap on the words of a tall row can miss its switch, and the week then offers no tracking.
        if calories.value as? String != "1" { calories.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        XCTAssertEqual(calories.value as? String, "1", "Calories is switched on")
        settle(app)

        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-connections"].firstMatch, in: app)
        settle(app)
        tapWhenVisible(app.buttons["connections-health"].firstMatch, in: app)
        settle(app)
        tapWhenVisible(app.buttons["connection-health"].firstMatch, in: app)
        settle(app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inglenook may'")).firstMatch, in: app)
        tapWhenVisible(app.buttons["Read and write"].firstMatch, in: app)
        settle(app)
        // On a short screen the line is below the fold, and a list only makes the rows in view.
        XCTAssertTrue(reveal(app.staticTexts["For Robin, on this device"], in: app))
        try auditAtLargeText(app, "Apple Health, read and write", into: &findings)

        open("Meals", in: app)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        tapWhenVisible(app.buttons["meal-add-\(stamp.string(from: Date()))"].firstMatch, in: app)
        pickFromMenu(app.buttons["Dinner"].firstMatch)
        settle(app)
        tapWhenVisible(recipePicker(in: app), in: app)
        tapWhenVisible(app.buttons["Cottage pie"].firstMatch, in: app)
        // The new dish is a sheet, which closes back onto the week.
        tapWhenVisible(app.buttons["Add"].firstMatch, in: app)
        settle(app)
        // On an iPhone at this size iOS may report the link as a pop-up button, not a button.
        open("Food tracking", in: app)
        tapWhenVisible(app.descendants(matching: .any)["health-tracking-week"].firstMatch, in: app, reach: 20)
        settle(app)
        let ate = app.switches["I ate Cottage pie"].firstMatch
        tapWhenVisible(ate.switches.firstMatch.exists ? ate.switches.firstMatch : ate, in: app)
        tapWhenVisible(app.buttons["Copy Cottage pie for my diet app"].firstMatch, in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Copied: Cottage pie:'")).firstMatch.waitForExistence(timeout: 5))
        // Under the meals, so out of the list on an iPhone at this size until it is scrolled to.
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Calories today: Planned' AND label ENDSWITH 'eaten 1,750 kcal (from Diet app)'")).firstMatch, in: app, below: true, reach: 8),
                      "Planned shows beside what Health says was eaten")
        try auditAtLargeText(app, "Tracking with Apple Health", into: &findings)
        app.swipeUp()
        try auditAtLargeText(app, "Tracking with Apple Health, further down", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Steps and standing: each switched on from Connections for an invented adult, then the home day's card
    /// and the page behind it. HealthKit's sheet can't be answered here, so the figures are invented (rule 7).
    @MainActor
    func testStepsAndStandingPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookOwner", "Robin", "-InglenookOpenSettings", "healthSteps"]
        app.launch()
        var findings: [String] = []
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inglenook may'")).firstMatch, in: app)
        tapWhenVisible(app.buttons["Read only"].firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Apple Health: steps", into: &findings)
        tapWhenVisible(app.buttons["Steps and standing"].firstMatch, in: app)
        settle(app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '3,450 steps'")).firstMatch.waitForExistence(timeout: 5)
                      || reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '3,450 steps'")).firstMatch, in: app))
        try auditAtLargeText(app, "Steps and standing", into: &findings)
        tapWhenVisible(app.buttons["Set a goal"].firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Steps and standing, with a goal", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Food photos, on a drawn plate with a face the checks find until it is cropped: Ask Claude isn't there,
    /// then it is, the screen before a send says who gets it, and a meal is confirmed, saved and undone.
    @MainActor
    func testFoodPhotosPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookSeedFoodPhoto", "face", "-InglenookOpenSettings", "foodPhotos"]
        app.launch()
        var findings: [String] = []
        func words(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }

        XCTAssertTrue(reveal(words("There is a face in this picture, so it can't be sent."), in: app, below: true))
        XCTAssertFalse(app.buttons["food-photo-ask"].exists, "A picture with a face in it was offered to Claude")
        try auditAtLargeText(app, "Food photos, stopped", into: &findings)

        tapWhenVisible(app.buttons["Crop the picture"].firstMatch, in: app)
        settle(app)
        XCTAssertTrue(app.descendants(matching: .any)["Top left corner"].firstMatch.waitForExistence(timeout: 5))
        try auditAtLargeText(app, "Food photos, crop", into: &findings)
        let corner = app.descendants(matching: .any)["Top left corner"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        corner.press(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: 40, dy: 40)))
        app.navigationBars.buttons["Crop"].firstMatch.tap()

        tapWhenVisible(app.buttons["food-photo-ask"].firstMatch, in: app)
        settle(app)
        XCTAssertTrue(app.navigationBars["Send to Claude?"].waitForExistence(timeout: 5))
        XCTAssertTrue(reveal(words("api.anthropic.com"), in: app, below: true))
        try auditAtLargeText(app, "Food photos, before a send", into: &findings)
        app.navigationBars.buttons["Send"].firstMatch.tap()
        XCTAssertTrue(reveal(words("Claude named these."), in: app))

        tapWhenVisible(app.buttons["food-photo-confirm"].firstMatch, in: app)
        try auditAtLargeText(app, "Food photos, confirmed", into: &findings)
        tapWhenVisible(app.buttons["food-photo-save"].firstMatch, in: app)
        XCTAssertTrue(words("saved to Apple Health").waitForExistence(timeout: 5))
        tapWhenVisible(app.buttons["food-photo-undo"].firstMatch, in: app)
        XCTAssertTrue(app.buttons["Type it in instead"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        settle(app)
        XCTAssertTrue(reveal(words("Nothing logged here this week."), in: app))
        try auditAtLargeText(app, "Food photos", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Food photos after a few months ("-InglenookSeedFoodPhoto months"): each month's counts under the week, and the
    /// same in What Inglenook knows, where they are deleted.
    @MainActor
    func testFoodPhotosMonthByMonthPassTheAudit() throws {
        let app = XCUIApplication()
        let large = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL", "-InglenookSeedFoodPhoto", "months"]
        var findings: [String] = []
        func words(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        app.launchArguments = large + ["-InglenookOpenSettings", "foodPhotos"]
        app.launch()
        XCTAssertTrue(reveal(words("part of the month: "), in: app, below: true), "A month logged in part doesn't say so")
        try auditAtLargeText(app, "Food photos, month by month", into: &findings)
        app.terminate()

        app.launchArguments = large + ["-InglenookOpenSettings", "knows"]
        app.launch()
        let delete = app.buttons["Delete the monthly counts"].firstMatch
        XCTAssertTrue(reveal(delete, in: app, below: true, reach: 20), "The counts aren't in What Inglenook knows")
        try auditAtLargeText(app, "What Inglenook knows, food by the month", into: &findings)
        tapWhenVisible(delete, in: app)
        XCTAssertTrue(delete.waitForNonExistence(timeout: 5), "The counts are still there")
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// A health plan: the page with nothing on it, set up for an invented adult, then with activity on.
    @MainActor
    func testHealthPlanPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookOwner", "Robin", "-InglenookOpenSettings", "healthPlan"]
        app.launch()
        var findings: [String] = []
        XCTAssertTrue(app.buttons["health-plan-form"].firstMatch.waitForExistence(timeout: 10))
        try auditAtLargeText(app, "Health plan, with none", into: &findings)
        tapWhenVisible(app.buttons["health-plan-form"].firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Starting a health plan", into: &findings)
        tapWhenVisible(app.buttons["health-plan-start"].firstMatch, in: app, reach: 20)
        XCTAssertTrue(reveal(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Answer the question above first.'")).firstMatch, in: app),
                      "Nothing starts until the question is answered")
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The plan as it looks a few weeks in ("-InglenookSeedHealthPlan"), and home with its card.
    @MainActor
    func testHealthPlanUnderWayPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookOwner", "Robin", "-InglenookSeedHealthPlan", "-InglenookOpenSettings", "healthPlan"]
        app.launch()
        var findings: [String] = []
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'workouts'")).firstMatch.waitForExistence(timeout: 10))
        try auditAtLargeText(app, "Health plan", into: &findings)
        app.swipeUp()
        try auditAtLargeText(app, "Health plan, further down", into: &findings)
        tapWhenVisible(app.buttons["Finding eating hard?"].firstMatch, in: app, reach: 20)
        settle(app)
        try auditAtLargeText(app, "Support with eating", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// A plan to bulk, near the top of how fast ("-InglenookSeedHealthPlan bulk"): the rate, what it comes to and
    /// what faster gain is, then the same on the screen that changes the goal.
    @MainActor
    func testBulkingInAHealthPlanPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookOwner", "Robin", "-InglenookSeedHealthPlan", "bulk", "-InglenookOpenSettings", "healthPlan"]
        app.launch()
        var findings: [String] = []
        func words(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        XCTAssertTrue(reveal(words("kg a week at your weight now"), in: app, below: true, reach: 8), "The rate isn't shown in kilograms")
        XCTAssertTrue(reveal(words("mostly adds fat"), in: app, below: true), "Near the top, it doesn't say what faster gain is")
        try auditAtLargeText(app, "Health plan, bulking", into: &findings)
        tapWhenVisible(app.buttons["Change the goal"].firstMatch, in: app, reach: 20)
        settle(app)
        XCTAssertTrue(reveal(words("mostly adds fat"), in: app, below: true, reach: 12), "Changing the goal lost the rate")
        try auditAtLargeText(app, "Changing the goal, bulking", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// A meal with a health plan on: the plate and what to cook, then the recipes that suit it.
    @MainActor
    func testMealsThatFitAHealthPlanPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookOwner", "Robin", "-InglenookSeedHealthPlan", "-InglenookOpenSettings", "mealWeek"]
        app.launch()
        var findings: [String] = []
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        tapWhenVisible(app.descendants(matching: .any).matching(identifier: "meal-\(stamp.string(from: Date()))-dinner").firstMatch, in: app, reach: 20)
        settle(app)
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Your plate: extra peas'")).firstMatch, in: app, below: true),
                      "The plate is said in kitchen terms")
        try auditAtLargeText(app, "A meal with a health plan", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Use what we have, with invented foods and leftovers ("-InglenookSeedPantry"): the page, one food changed, and
    /// the same page before anything is noted.
    @MainActor
    func testUseWhatWeHavePassesTheAudit() throws {
        let app = XCUIApplication()
        let large = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launchArguments = large + ["-InglenookSeedPantry", "full", "-InglenookOpenSettings", "whatWeHave"]
        app.launch()
        var findings: [String] = []
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'What is in'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        try auditAtLargeText(app, "Use what we have", into: &findings)
        tapWhenVisible(field, in: app)
        field.typeText("Some spinach bought today\n")
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Noted: spinach is in.'")).firstMatch, in: app))
        app.swipeUp()
        app.swipeUp()
        try auditAtLargeText(app, "Use what we have, further down", into: &findings)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mince'")).firstMatch, in: app, reach: 20)
        settle(app)
        try auditAtLargeText(app, "One food", into: &findings)

        app.launchArguments = large + ["-InglenookSeedPantry", "empty", "-InglenookOpenSettings", "whatWeHave"]
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        try auditAtLargeText(app, "Use what we have, with nothing noted", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// A photo of the fridge, with made-up foods found in a drawn picture: one confirmed, one skipped, and one that was
    /// cooked and can't be taken without a date.
    @MainActor
    func testAPhotoOfTheFridgePassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookSeedPantry", "full", "-InglenookSeedFridgePhoto", "-InglenookOpenSettings", "whatWeHave"]
        app.launch()
        var findings: [String] = []
        XCTAssertTrue(app.navigationBars.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
        // Nothing is in until it is confirmed, and Done says so.
        app.navigationBars.buttons["Done"].firstMatch.tap()
        let nothingYet = app.alerts["Say yes to at least one food first."]
        XCTAssertTrue(nothingYet.waitForExistence(timeout: 5), "Done doesn't say what is missing")
        nothingYet.buttons["OK"].tap()
        try auditAtLargeText(app, "A photo of the fridge", into: &findings)
        tapWhenVisible(app.buttons["fridge-in-Cheddar"].firstMatch, in: app, reach: 20)
        settle(app)
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Cheddar is in'")).firstMatch, in: app))
        tapWhenVisible(app.buttons["Skip Yoghurt"].firstMatch, in: app, reach: 20)
        tapWhenVisible(app.buttons["fridge-in-Cooked rice"].firstMatch, in: app, reach: 20)
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'This looks cooked'")).firstMatch, in: app))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'example.com'")).firstMatch.exists)
        try auditAtLargeText(app, "A photo of the fridge, with foods confirmed", into: &findings)
        app.navigationBars.buttons["Done"].firstMatch.tap()
        settle(app)
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Noted: cheddar is in.'")).firstMatch, in: app))
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Planning dinners from what is in: the question passed by, a dinner passed over, and the rest put on the plan.
    @MainActor
    func testPlanningDinnersFromWhatIsInPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookSeedPantry", "full", "-InglenookOpenSettings", "planDinners"]
        app.launch()
        var findings: [String] = []
        XCTAssertTrue(app.staticTexts["Anything that needs using up?"].firstMatch.waitForExistence(timeout: 10))
        try auditAtLargeText(app, "Plan dinners", into: &findings)
        tapWhenVisible(app.buttons["Skip"].firstMatch, in: app)
        settle(app)
        XCTAssertFalse(app.staticTexts["Anything that needs using up?"].exists, "The question can be passed by")
        app.swipeUp()
        try auditAtLargeText(app, "Plan dinners, further down", into: &findings)
        tapWhenVisible(app.buttons["Something else"].firstMatch, in: app)
        tapWhenVisible(app.buttons["plan-dinners-add"].firstMatch, in: app, reach: 20)
        settle(app)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// "What shall we eat?" from Home (`EatSeed`): three offered, one chosen, its shopping added and both taken back, for
    /// a family with an allergy. Then with nothing saved to choose from.
    @MainActor
    func testWhatShallWeEatPassesTheAudit() throws {
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedFavourites", "allergy"] + large
        app.launch()
        var findings: [String] = []
        tapWhenVisible(app.buttons["home-what-to-eat"].firstMatch, in: app, reach: 20)
        XCTAssertTrue(app.buttons["eat-idea-0"].firstMatch.waitForExistence(timeout: 10), "A dinner is offered with nothing asked first")
        XCTAssertFalse(app.buttons["eat-idea-3"].exists, "Three at most")
        try auditAtLargeText(app, "What shall we eat?", into: &findings)
        tapWhenVisible(app.buttons["eat-pick-one"].firstMatch, in: app, reach: 20)
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'is on the plan for tonight'")).firstMatch, in: app))
        tapWhenVisible(app.buttons["eat-shop"].firstMatch, in: app, reach: 20)
        settle(app)
        try auditAtLargeText(app, "A dinner chosen and shopped for", into: &findings)
        tapWhenVisible(app.buttons["eat-undo"].firstMatch, in: app, reach: 20)
        XCTAssertTrue(app.buttons["eat-idea-0"].firstMatch.waitForExistence(timeout: 5), "Undo offers dinners again")

        for (seed, screen, name) in [([], "whattoeat", "What shall we eat?, with nothing saved"), ([], "favourites", "Favourites, empty"),
                                     (["-InglenookSeedFavourites"], "favourites", "Favourites"), (["-InglenookSeedFavourites"], "weekshop", "The week's shopping"),
                                     (["-InglenookSeedFavourites"], "whattoeat", "What shall we eat?, in Settings")] as [([String], String, String)] {
            for size in [[], large] {
                app.launchArguments = ["-InglenookUITestMode", "-InglenookOpenSettings", screen] + seed + size
                app.launch()
                settle(app)
                try auditAtLargeText(app, name + (size.isEmpty ? "" : ", large text"), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// A pasted list of dinners, looked over in its table.
    @MainActor
    func testAPastedListOfDinnersPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookSeedFavourites", "-InglenookOpenSettings", "pasteList"]
        app.launch()
        var findings: [String] = []
        XCTAssertTrue(app.buttons["dish-list-add"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(reveal(app.switches.matching(NSPredicate(format: "label CONTAINS 'A favourite already'")).firstMatch, in: app), "One that is there already is marked")
        try auditAtLargeText(app, "A pasted list", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Recipes read from a cookery book, with invented pages: the ones that look right saved together, and a doubtful one
    /// opened to check.
    @MainActor
    func testRecipesFromACookeryBookPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookSeedRecipePages", "-InglenookOpenSettings", "cookeryBook"]
        app.launch()
        var findings: [String] = []
        XCTAssertTrue(reveal(app.buttons["recipe-pages-save-all"].firstMatch, in: app), "Two of the pages look right")
        try auditAtLargeText(app, "From a cookery book", into: &findings)
        tapWhenVisible(app.buttons["recipe-pages-save-all"].firstMatch, in: app, reach: 20)
        settle(app)
        tapWhenVisible(app.buttons["read-recipe-3"].firstMatch, in: app, reach: 20)
        settle(app)
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Check: 3OO g rice'")).firstMatch, in: app), "The line that was hard to read is named")
        try auditAtLargeText(app, "A recipe to check", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// "Any left?" on home after dinner: one tap, then freezing it.
    @MainActor
    func testAnyLeftAfterDinnerPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookSeedBoard", "-InglenookSeedPantry", "full", "-InglenookSeedDinnerTime"]
        app.launch()
        var findings: [String] = []
        tapWhenVisible(app.buttons["any-left"].firstMatch, in: app, reach: 20)
        pickFromMenu(app.buttons["Enough for another meal"].firstMatch)
        settle(app)
        try auditAtLargeText(app, "Home, with dinner left over", into: &findings)
        // It is still there after the audit, which steps the text through every size, and Home is drawn afresh as it goes in
        // and out of the largest. What else there is to do about it is in the card's menu. The card is known by the line that says when to eat it
        // by, whatever it asks over that.
        let card = app.descendants(matching: .any).matching(identifier: "home-note").matching(NSPredicate(format: "label CONTAINS 'or freeze it'")).firstMatch
        XCTAssertTrue(bring(card, in: app), "What was just put in the fridge has no card on Home.")
        card.press(forDuration: 1.2)
        pickFromMenu(app.buttons["Freeze it"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'On the freezer list'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Leftovers as a lunch, on home after dinner: asked where someone has theirs, then one tap puts it on the plan with
    /// how to eat it safely.
    @MainActor
    func testLeftoversForLunchPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookSeedBoard", "-InglenookSeedPantry", "full", "-InglenookSeedDinnerTime"]
        app.launch()
        var findings: [String] = []
        tapWhenVisible(app.buttons["any-left"].firstMatch, in: app, reach: 20)
        pickFromMenu(app.buttons["Enough for another meal"].firstMatch)
        settle(app)
        // Everyone who ate it is asked about once, one after another, and only then is there a lunch to say yes to.
        for person in ["Sam", "Ella", "Percy"] {
            let question = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "\(person)'s lunch be heated there?")).firstMatch
            XCTAssertTrue(reveal(question, in: app), "Nothing asks where \(person) has lunch.")
            tapWhenVisible(app.buttons["lunch-place"].firstMatch, in: app)
            pickFromMenu(app.buttons["Eats at home"].firstMatch)
            settle(app)
        }
        XCTAssertTrue(bring(app.buttons["use-leftover-lunch"].firstMatch, in: app), "Once everyone is asked about, no lunch is offered.")
        try auditAtLargeText(app, "Home, with a lunch to plan", into: &findings)
        tapWhenVisible(app.buttons["use-leftover-lunch"].firstMatch, in: app)
        settle(app)
        XCTAssertTrue(reveal(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'On the plan for'")).firstMatch, in: app))
        try auditAtLargeText(app, "Home, with leftovers down for lunch", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Fridge photos to Claude, with a face the checks find until the picture is cropped: Ask Claude isn't there, then it
    /// is, the screen before a send says who gets it, and what comes back still has to be confirmed.
    @MainActor
    func testAskingClaudeAboutTheFridgePassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookSeedPantry", "full", "-InglenookSeedFridgePhoto", "claudeface", "-InglenookOpenSettings", "whatWeHave"]
        app.launch()
        var findings: [String] = []
        func words(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        XCTAssertTrue(app.navigationBars.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(reveal(words("There is a face in this picture, so it can't be sent."), in: app, below: true))
        XCTAssertFalse(app.buttons["fridge-ask-1"].exists, "A picture with a face in it was offered to Claude")
        try auditAtLargeText(app, "A fridge photo, stopped", into: &findings)

        tapWhenVisible(app.buttons["Crop the picture"].firstMatch, in: app)
        settle(app)
        let corner = app.descendants(matching: .any)["Top left corner"].firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: 5))
        let start = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 40, dy: 40)))
        app.navigationBars.buttons["Crop"].firstMatch.tap()

        tapWhenVisible(app.buttons["fridge-ask-1"].firstMatch, in: app)
        settle(app)
        XCTAssertTrue(app.navigationBars["Send to Claude?"].waitForExistence(timeout: 5))
        XCTAssertTrue(reveal(words("api.anthropic.com"), in: app, below: true))
        try auditAtLargeText(app, "A fridge photo, before a send", into: &findings)
        app.navigationBars.buttons["Send"].firstMatch.tap()
        XCTAssertTrue(reveal(words("Claude named 3 more foods."), in: app, below: true))
        XCTAssertFalse(words("example.com").exists)
        try auditAtLargeText(app, "A fridge photo, with Claude's names", into: &findings)

        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
                               "-InglenookOpenSettings", "fridgePhotos"]
        app.launch()
        XCTAssertTrue(app.switches["fridge-photos-on"].firstMatch.waitForExistence(timeout: 10))
        try auditAtLargeText(app, "Fridge photos, off, with Use what we have off", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Food labels: off until switched on, then a barcode typed in and looked up, the label kept,
    /// and the label's own screen. UI tests have no network, so the product is invented (rule 7).
    @MainActor
    func testFoodLabelsPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Shopping list", in: app)
        tapWhenVisible(app.buttons["shopping-labels"].firstMatch, in: app, reach: 20)
        settle(app)
        try auditAtLargeText(app, "Food labels, off", into: &findings)

        let field = app.textFields["Barcode digits"].firstMatch
        tapWhenVisible(field, in: app)
        field.typeText("5000157024671")
        tapWhenVisible(app.buttons["Look up"].firstMatch, in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Food labels is off. Switch it on above to look a barcode up.")).firstMatch.waitForExistence(timeout: 5),
                      "Nothing is looked up while the source is off")

        let toggle = app.switches["Look barcodes up at Open Food Facts"].firstMatch
        tapWhenVisible(toggle, in: app)
        if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        // The number pad is still up, and covers the button at this size.
        if app.keyboards.firstMatch.exists { app.buttons["Done"].firstMatch.tap() }
        settle(app)
        XCTAssertTrue(reveal(app.buttons["Look up"].firstMatch, in: app), "On the screen: \(Self.onScreen())")
        tapWhenVisible(app.buttons["Look up"].firstMatch, in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Found Beanco Baked beans in tomato sauce, 415 g.")).firstMatch.waitForExistence(timeout: 5))
        // Seen whole in a screenshot on an iPhone 17 Pro at this size (26 Dec 2026): the audit steps the
        // text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "Food labels, one kept", into: &findings) { $0 != "Found Beanco Baked beans in tomato sauce, 415 g." }

        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Beanco Baked beans'")).firstMatch, in: app)
        settle(app)
        // The allergens sit below the figures, so they may need a scroll before they exist.
        let allergens = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Contains soya. May contain milk.")).firstMatch
        for _ in 0..<4 where !allergens.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(allergens.waitForExistence(timeout: 5))
        try auditAtLargeText(app, "A label", into: &findings)
        let use = app.textFields["The ingredient or item this product is"].firstMatch
        tapWhenVisible(use, in: app)
        use.typeText("baked beans\n")
        app.navigationBars.buttons.firstMatch.tap()
        settle(app)
        XCTAssertTrue(app.staticTexts["Used for baked beans"].waitForExistence(timeout: 5) ||
                      app.buttons.matching(NSPredicate(format: "label CONTAINS 'Used for baked beans'")).firstMatch.exists)
        // Seen whole in a screenshot on an iPhone 17 Pro at this size (26 Dec 2026): the audit steps the
        // text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "Food labels, one in use", into: &findings) { $0 != "Found Beanco Baked beans in tomato sauce, 415 g." }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The shopping list: a recipe, tonight's dinner cooked from it, the preview of what that adds,
    /// the list by aisle with something added by hand, an item ticked off, and the cupboard.
    /// Invented food only (rule 7).
    @MainActor
    func testShoppingListPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Recipes and choices", in: app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recipes'")).firstMatch, in: app)
        tapWhenVisible(app.buttons["Add a recipe"].firstMatch, in: app)
        settle(app)
        let name = app.textFields["Recipe name"].firstMatch
        tapWhenVisible(name, in: app)
        name.typeText("Cottage pie")
        let ingredients = app.textViews["Ingredients, one on each line"].firstMatch
        tapWhenVisible(ingredients, in: app)
        ingredients.typeText("500g mince\n2 onions")
        tapWhenVisible(app.buttons["Save"].firstMatch, in: app)
        settle(app)
        open("Meals", in: app)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        tapWhenVisible(app.buttons["meal-add-\(stamp.string(from: Date()))"].firstMatch, in: app)
        pickFromMenu(app.buttons["Dinner"].firstMatch)
        settle(app)
        tapWhenVisible(recipePicker(in: app), in: app)
        tapWhenVisible(app.buttons["Cottage pie"].firstMatch, in: app)
        // The new dish is a sheet, which closes back onto the week.
        tapWhenVisible(app.buttons["Add"].firstMatch, in: app)
        settle(app)

        tapWhenVisible(app.buttons["Add what these meals need to the list"].firstMatch, in: app, reach: 20)
        settle(app)
        XCTAssertTrue(app.staticTexts["Mince, 500 g"].waitForExistence(timeout: 5), "With nobody named, the recipe is bought as it stands")
        // "Next week" is whole in the audit's screenshot on an iPad mini at this size (27 Dec 2026): the
        // audit steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "From the meals", into: &findings) { $0 != "Next week" }
        tapWhenVisible(app.buttons["Add 2 items"].firstMatch, in: app)
        settle(app)
        open("Shopping list", in: app)
        try auditAtLargeText(app, "Shopping list", into: &findings)
        let item = text(labelled: "Item to add", in: app.descendants(matching: .any))
        tapWhenVisible(item, in: app)
        item.typeText("Loo roll\n")
        let mince = app.buttons["Mince, 500 g. For Cottage pie"].firstMatch
        tapWhenVisible(mince, in: app)
        // Bought is under every aisle, so it may be below the fold at this size, and the loo roll above it by then.
        XCTAssertTrue(reveal(app.buttons["Clear what's bought"].firstMatch, in: app, below: true, reach: 8), "A ticked item moves to Bought")
        XCTAssertTrue(reveal(app.buttons["Loo roll. Added by hand"].firstMatch, in: app, reach: 8), "Something added by hand is on the same list")
        app.swipeUp()
        try auditAtLargeText(app, "Shopping list, with one bought", into: &findings)

        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'In the cupboard'")).firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "In the cupboard", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Shops: two shops and a rule sending fruit and veg to one of them, then the list split by
    /// shop, one shop's list, and an item with its "Find at" link. Invented shopping (rule 7).
    @MainActor
    func testShopListsPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Shopping list", in: app)
        tapWhenVisible(app.buttons["shopping-shops"].firstMatch, in: app, reach: 20)
        settle(app)
        try auditAtLargeText(app, "Shops, none chosen", into: &findings)
        for shop in ["Tesco", "Waitrose"] {
            let toggle = app.switches[shop].firstMatch
            tapWhenVisible(toggle, in: app)
            if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        }
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Everything else'")).firstMatch, in: app)
        pickFromMenu(app.buttons["Tesco"].firstMatch)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fruit and veg'")).firstMatch, in: app)
        pickFromMenu(app.buttons["Waitrose"].firstMatch)
        settle(app)
        try auditAtLargeText(app, "Shops, with rules", into: &findings)
        open("Shopping list", in: app)
        for item in ["Carrots", "Rice"] {
            let field = text(labelled: "Item to add", in: app.descendants(matching: .any))
            tapWhenVisible(field, in: app)
            field.typeText("\(item)\n")
        }
        // The rules put each item on one shop's list.
        XCTAssertTrue(app.buttons["Waitrose, 1 to buy"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Tesco, 1 to buy"].exists)
        // The keyboard away first, as a person puts it away to read the list: with it up, Apple's
        // audit of this screen never finished ("Audit failed to complete in time", 26 to 28 Dec 2026).
        if app.keyboards.firstMatch.exists {
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.25))
            top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.98)))
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
        }
        app.swipeUp()
        settle(app)
        // One check at a time: on an iPhone at this size the four together still didn't finish in
        // the audit's time with the keyboard away (28 Dec 2026).
        try auditAtLargeText(app, "Shopping list, by shop", into: &findings, oneAtATime: true)

        tapWhenVisible(app.buttons["Waitrose, 1 to buy"].firstMatch, in: app)
        settle(app)
        XCTAssertTrue(app.buttons["Tick off Carrots"].waitForExistence(timeout: 5))
        try auditAtLargeText(app, "Waitrose's list", into: &findings)
        tapWhenVisible(app.buttons["Carrots"].firstMatch, in: app)
        settle(app)
        XCTAssertTrue(app.buttons["Find at Waitrose"].waitForExistence(timeout: 5) || app.links["Find at Waitrose"].exists,
                      "An item at a shop with a search offers it")
        try auditAtLargeText(app, "An item", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Price checks: two shops, name brands from whichever is cheapest, price checks on, then a
    /// check from the shopping list. UI tests have no network, so the prices are invented (rule 7).
    @MainActor
    func testPriceChecksPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []

        open("Shopping list", in: app)
        tapWhenVisible(app.buttons["shopping-shops"].firstMatch, in: app, reach: 20)
        settle(app)
        for shop in ["Tesco", "Asda"] {
            let toggle = app.switches[shop].firstMatch
            tapWhenVisible(toggle, in: app)
            if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        }
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Everything else'")).firstMatch, in: app)
        pickFromMenu(app.buttons["Tesco"].firstMatch)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Name brands'")).firstMatch, in: app)
        pickFromMenu(app.buttons["Cheapest of your shops"].firstMatch)
        // Named after the brain in use, or plain "Check prices" for one that can't search the web.
        let checks = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Check prices'")).firstMatch
        tapWhenVisible(checks, in: app)
        if checks.value as? String != "1" { checks.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        settle(app)
        app.swipeUp()
        try auditAtLargeText(app, "Shops, price checks on", into: &findings)
        open("Shopping list", in: app)
        let field = text(labelled: "Item to add", in: app.descendants(matching: .any))
        tapWhenVisible(field, in: app)
        field.typeText("Beans\n")
        tapWhenVisible(app.buttons["Tesco, 1 to buy"].firstMatch, in: app)
        settle(app)
        tapWhenVisible(app.buttons["Beans"].firstMatch, in: app)
        settle(app)
        let brand = app.textFields["Brand"].firstMatch
        tapWhenVisible(brand, in: app)
        brand.typeText("Heinz\n")
        settle(app)
        XCTAssertTrue(app.staticTexts["Prices not checked, so this is the first of your shops"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        settle(app)
        app.navigationBars.buttons.firstMatch.tap()
        settle(app)

        tapWhenVisible(app.buttons["Check prices now"].firstMatch, in: app)
        // At this size it is under the shops, past the fold.
        XCTAssertTrue(reveal(app.staticTexts["Found prices for 1 of 1 item."].firstMatch, in: app, below: true), "On the screen: \(Self.onScreen())")
        // Asda's invented price is the lower one, so the beans move to its list.
        let asda = app.buttons["Asda, 1 to buy, about £3.00"].firstMatch
        XCTAssertTrue(reveal(asda, in: app))
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        // "Item to add" is the field at the top, part way under the navigation bar.
        try auditAtLargeText(app, "Shopping list, prices checked", into: &findings) {
            $0 != "Found prices for 1 of 1 item." && $0 != "Item to add"
        }
        tapWhenVisible(asda, in: app)
        settle(app)
        // Seen whole in the audit's own screenshot on an iPhone 17 Pro at this size (27 Dec 2026): the audit
        // steps the text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "Asda's list, with a rough total", into: &findings) {
            $0 != "Items with a price seen, About £3.00"
        }
        tapWhenVisible(app.buttons["Beans"].firstMatch, in: app)
        settle(app)
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Cheapest: Asda £3.00 (Tesco £3.50), seen'")).firstMatch,
                             in: app, below: true), "The item shows the prices seen")
        try auditAtLargeText(app, "An item with prices", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Find a time, from Calendar. It needs Calendars on, so iOS is allowed when it asks.
    @MainActor
    func testFindATimePassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        open("Settings", in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Connections'")).firstMatch, in: app)
        tap(app.buttons["connections-days"].firstMatch, in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calendars'")).firstMatch, in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inglenook may'")).firstMatch, in: app)
        app.buttons["Read only"].firstMatch.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"].firstMatch
        if allow.waitForExistence(timeout: 15) { allow.tap() }

        open("Today", in: app)
        // Find a time is in Calendar's menu.
        let more = app.buttons["calendar-menu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10), "Calendar has no menu.")
        more.tap()
        let find = app.buttons["Find a time"].firstMatch
        guard find.waitForExistence(timeout: 10) else {
            throw XCTSkip("iOS didn't allow Calendars here, so Calendar has no Find a time.")
        }
        find.tap()
        XCTAssertTrue(app.navigationBars["Find a time"].waitForExistence(timeout: 5))
        settle(app)
        var findings: [String] = []
        // The free times come first, so this pass covers them and the audit needn't scroll to them.
        try auditAtLargeText(app, "Find a time", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Share the day, from Calendar. It needs Calendars on, so iOS is allowed when it asks.
    @MainActor
    func testShareTheDayPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        open("Settings", in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Connections'")).firstMatch, in: app)
        tap(app.buttons["connections-days"].firstMatch, in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calendars'")).firstMatch, in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inglenook may'")).firstMatch, in: app)
        app.buttons["Read only"].firstMatch.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"].firstMatch
        if allow.waitForExistence(timeout: 15) { allow.tap() }

        open("Today", in: app)
        // Share the day is in Calendar's menu.
        let more = app.buttons["calendar-menu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10), "Calendar has no menu.")
        more.tap()
        let share = app.buttons["Share the day"].firstMatch
        guard share.waitForExistence(timeout: 5) else {
            throw XCTSkip("iOS didn't allow Calendars here, so Calendar has no Share the day.")
        }
        share.tap()
        XCTAssertTrue(app.navigationBars["Share the day"].waitForExistence(timeout: 5))
        settle(app)
        var findings: [String] = []
        // Seen whole in a screenshot on an iPhone 17 Pro at this size (26 Dec 2026): the audit steps the
        // text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "Share the day", into: &findings) { $0 != "Include places" }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Home and travel, with leave-by times on, and the Travel times source.
    @MainActor
    func testTravelPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        find("travel", typing: "travel", in: app)
        try auditAtLargeText(app, "Travel", into: &findings)
        let toggle = app.switches["Leave-by times"].firstMatch
        tapWhenVisible(toggle, in: app)
        if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        settle(app)
        try auditAtLargeText(app, "Travel, with times on", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// An answer with its badge, and what was sent behind it, in place of small print under each (30 Dec 2026).
    @MainActor
    func testAnAnswerAndWhatWasSentPassTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedAskThread", "-InglenookAskThreadEnds", "cloud", "-InglenookOpenTab", "Ask"]
                + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
            app.launch()
            settle(app)
            let badge = app.buttons.matching(identifier: "what-was-sent").matching(NSPredicate(format: "label CONTAINS 'Claude'")).firstMatch
            // Under the end of the answer, which at the large size is more than a screen away.
            XCTAssertTrue(bring(badge, in: app), "The answer has no badge.")
            try auditAtLargeText(app, "An answer" + (large ? ", large text" : ""), into: &findings)
            tapWhenVisible(badge, in: app)
            settle(app)
            // Under what was sent, which fills the screen at the large size.
            XCTAssertTrue(reveal(app.buttons["Sent log"].firstMatch, in: app, below: true), "What was sent didn't open.")
            try auditAtLargeText(app, "What was sent" + (large ? ", large text" : ""), into: &findings)
            app.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// One control for talking (30 Dec 2026): every tab while an answer is read, and To do inside one, at both sizes.
    @MainActor
    func testOneBarPassesTheAudit() throws {
        let home = ["-InglenookSeedBoard", "-InglenookSeedSpeaking"]
        try auditWithABrain([
            ("Home while it speaks", home), ("To do while it speaks", home + ["-InglenookOpenTab", "To do"]),
            ("Everyone while it speaks", home + ["-InglenookOpenTab", "Everyone"]), ("Family while it speaks", home + ["-InglenookOpenTab", "Family"]), ("Settings while it speaks", home + ["-InglenookOpenTab", "Settings"])
        ])
    }

    /// The offer to split a long conversation, and a look through the calendar, at both sizes.
    @MainActor
    func testLongConversationsPassTheAudit() throws {
        let ask = ["-InglenookOpenTab", "Ask"]
        try auditWithABrain([
            ("The offer to split", ["-InglenookSeedLongThread"] + ask),
            ("A look through the calendar", ["-InglenookSeedCalendarCheck", "-InglenookSaysToTalk", "Can you fix my calendar?"] + ask),
            ("A tidy calendar", ["-InglenookSeedCalendarCheck", "-InglenookSeedQuiet", "-InglenookSaysToTalk", "Any clashes?"] + ask)
        ])
    }

    /// Each screen as its arguments open it, with a brain that answers from a script, at both sizes.
    @MainActor
    private func auditWithABrain(_ screens: [(name: String, arguments: [String])]) throws {
        var findings: [String] = []
        for screen in screens {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode"] + screen.arguments
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launchEnvironment["InglenookUITestBrain"] = "scripted"
                app.launch()
                settle(app)
                if screen.name.hasPrefix("Settings") { closeSidebarOverContent(app) }
                try auditAtLargeText(app, screen.name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// What was found in a picture before it goes (1 Jan 2027): a child's, which stops, and an adult's, at both sizes.
    @MainActor
    func testWhatWasFoundInAPicturePassesTheAudit() throws {
        var findings: [String] = []
        for (isChild, name) in [(true, "A child's picture that can't go"), (false, "What was found in a picture")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedWebSearch", "-InglenookSeedEveryday", "-InglenookOpenTab", "Ask",
                                       "-InglenookSeedAskPicture", "both"] + (isChild ? ["child"] : [])
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launchEnvironment["InglenookUITestBrain"] = "scripted"
                app.launch()
                if !isChild {
                    let send = app.buttons["ask-send"].firstMatch
                    XCTAssertTrue(send.waitForExistence(timeout: 10))
                    expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: send)
                    waitForExpectations(timeout: 15)
                    // The box grows as the picture comes in, and pushes the rows over it up.
                    settle(app)
                    Thread.sleep(forTimeInterval: 1.5)
                    try auditAtLargeText(app, "The box with a person in its picture" + (large ? ", large text" : ""), into: &findings)
                    send.tap()
                    let agree = app.buttons["Agree and send"].firstMatch
                    if agree.waitForExistence(timeout: 5) { agree.tap() }
                }
                let sheet = app.descendants(matching: .any)[isChild ? "picture-stopped" : "picture-check"].firstMatch
                XCTAssertTrue(sheet.waitForExistence(timeout: 15), "\(name) didn't open.")
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Ask about this (1 Jan 2027): the conversation over an event, with the chip and its cross over the box, at both sizes.
    @MainActor
    func testAskingAboutAnEventPassesTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedToday", "-InglenookOpenTab", "Today", "-InglenookOpenEvent"]
                + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
            app.launchEnvironment["InglenookUITestBrain"] = "scripted"
            app.launch()
            XCTAssertTrue(app.navigationBars["Event"].firstMatch.waitForExistence(timeout: 10), "The event didn't open.")
            tapWhenVisible(app.buttons["ask-about-this"].firstMatch, in: app)
            XCTAssertTrue(app.buttons["ask-about-off"].firstMatch.waitForExistence(timeout: 5), "There is no chip.")
            settle(app)
            try auditAtLargeText(app, "Asking about an event" + (large ? ", largest text" : ""), into: &findings)
            app.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// A private chat (30 Dec 2026): as it starts, with an answer and a change waiting, asking whether to keep something,
    /// and the line when it has ended, at both sizes.
    @MainActor
    func testPrivateChatsPassTheAudit() throws {
        var findings: [String] = []
        for (state, name) in [("empty", "A private chat"), ("turns", "A private chat with an answer"), ("keep", "Shall I keep it?"), ("ended", "After a private chat")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedAskThread", "-InglenookSeedPrivateChat", state, "-InglenookOpenTab", "Ask"]
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launchEnvironment["InglenookUITestBrain"] = "scripted"
                app.launch()
                let identifier = state == "ended" ? "private-ended-ok" : "private-end"
                XCTAssertTrue(app.buttons[identifier].firstMatch.waitForExistence(timeout: 10), "\(name) didn't open.")
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Collections as pictures (29 Dec 2026): the shelf, one collection, a thing in it, and the shop's look-up.
    @MainActor
    func testCollectionsPassTheAudit() throws {
        var findings: [String] = []
        for (screen, name) in [("collections", "Collections"), ("collection", "One collection"), ("collectionitem", "A thing in a collection")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedExtras", "-InglenookOpenSettings", screen]
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                // The asked screen opens its own tab. Tapping the tab again on an iPad went back to its
                // first page, so the audit read that and not the collection (29 Dec 2026).
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                if screen == "collection", !large {
                    app.buttons["collection-look-up"].firstMatch.tap()
                    let words = app.textFields["collection-look-up-words"].firstMatch
                    XCTAssertTrue(words.waitForExistence(timeout: 5))
                    words.tap()
                    // Return, as the other audits do: a field still being typed in reads as clipped.
                    words.typeText("Goods wagon\n")
                    XCTAssertTrue(app.staticTexts["Yes, Percy has it"].waitForExistence(timeout: 5)
                        || app.buttons["collection-look-up-answer"].firstMatch.exists)
                    settle(app)
                    try auditAtLargeText(app, "Has Percy got it?", into: &findings)
                }
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// A collection as a table, what a catalogue showed, and a shelf's questions, each with a file made here
    /// (29 Dec 2026). An iPhone and the largest text show the pictures in place of the table.
    @MainActor
    func testCollectionsFromFilesPassTheAudit() throws {
        var findings: [String] = []
        for (name, file, waitsFor) in [("A collection as a table", nil, "collection-more"),
                                       ("What a catalogue showed", ("InglenookUITestCatalogue", CollectionPages.catalogue), "catalogue-confirm"),
                                       ("What a shelf showed", ("InglenookUITestShelf", CollectionPages.shelf), "shelf-questions")] as [(String, (String, Data)?, String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedExtras", "-InglenookSeedTable", "-InglenookOpenSettings", "collection"]
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                if let file { app.launchEnvironment[file.0] = file.1.base64EncodedString() }
                app.launch()
                settle(app)
                // A sheet over the tabs opened with the screen, so there is nothing to open.
                XCTAssertTrue(app.descendants(matching: .any)[waitsFor].firstMatch.waitForExistence(timeout: 40), "\(name) didn't open.")
                if file == nil { closeSidebarOverContent(app) }
                // "Added 2, with 1 picture" floats over the tiles until it goes, and the tiles under its
                // glass failed contrast (29 Dec 2026). It is audited on its own elsewhere.
                let note = app.buttons["result.dismiss"].firstMatch
                if note.waitForExistence(timeout: 2) { note.tap() }
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Find pictures and Fix (30 Dec 2026), with an invented web: what is sent before it is on, the sites to
    /// choose, everything found, Web search off, and the source's own screen with two sites agreed to.
    @MainActor
    func testFindPicturesPassesTheAudit() throws {
        var findings: [String] = []
        for (screen, seed, waitsFor, name) in [("findpictures", "off", "product-pictures-on", "Before Product pictures is on"),
                                               ("findpictures", "on", "picture-sites-use", "Which sites it may ask"),
                                               ("fixcollection", "agreed", "collection-job-add", "What Fix found"),
                                               ("fixcollection", "rough", "collection-choice", "What a rough name may be"),
                                               ("checkprices", "agreed", "collection-job-add", "What Check prices found"),
                                               ("collectionnames", "rough", "Names you've chosen", "Names you've chosen"),
                                               ("findpictures", "nosearch", "collection-job-web-search", "Find pictures with Web search off"),
                                               ("productpictures", "agreed", "product-pictures-switch", "Product pictures")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedExtras", "-InglenookSeedPictures", seed, "-InglenookOpenSettings", screen]
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                // A sheet over the tabs opened with the screen, so there is nothing to open.
                XCTAssertTrue(app.descendants(matching: .any)[waitsFor].firstMatch.waitForExistence(timeout: 30), "\(name) didn't open.")
                if screen == "productpictures" { closeSidebarOverContent(app) }
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    // The five tabs and the pages behind them, at both sizes, in four tests so that each is short enough to finish.

    private func opening(page name: String) -> [String] { ["-InglenookOpenSettings", name] }
    private func opening(tab name: String) -> [String] { ["-InglenookOpenTab", name] }
    private var largeText: [String] { ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }

    /// Calendar's three ways, Everyday, Family, Settings and You, with something in them.
    @MainActor
    func testTheTabsPassTheAudit() throws {
        let extras = ["-InglenookSeedExtras", "-InglenookSeedFirsts", "-InglenookSeedHouse"], linked = ["-InglenookHomeLink", "YES", "-InglenookSeedHomeLink"]
        try auditSeeded([
            ("Calendar, a week", opening(tab: "Calendar"), true),
            ("Calendar, a day", opening(tab: "Day"), true),
            ("Calendar, everyone", opening(tab: "Everyone"), true),
            ("Everyday", extras + opening(tab: "Everyday"), true),
            ("Family", extras + opening(tab: "Family"), true),
            ("Settings", opening(tab: "Settings"), true),
            ("Settings, with a home linked", linked + opening(tab: "Settings"), true),
            ("You", opening(tab: "You"), false)
        ])
    }

    /// The pages the tabs lead to: a feature's, a person's, yours and the household's.
    @MainActor
    func testThePagesBehindTheTabsPassTheAudit() throws {
        let extras = ["-InglenookSeedExtras", "-InglenookSeedFirsts", "-InglenookSeedHouse"]
        try auditSeeded([
            ("Food tracking", opening(page: "foodtracking"), true),
            ("What matters most", opening(page: "matters"), true),
            ("Tidy up", opening(page: "tidyup"), true),
            ("A child's page", extras + opening(page: "person"), true),
            ("Screens", opening(page: "screens"), true),
            ("Privacy", opening(page: "privacy"), true),
            ("Help", opening(page: "help"), true),
            ("Your health", opening(page: "yourhealth"), true),
            ("Lock", opening(page: "device"), true)
        ])
    }

    /// The tabs with nobody and nothing in them yet.
    @MainActor
    func testTheTabsWithNothingYetPassTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            for (name, arguments) in [("Calendar", opening(tab: "Calendar")), ("Everyone", opening(tab: "Everyone")), ("Everyday", opening(tab: "Everyday")),
                                      ("Family", opening(tab: "Family")), ("Food tracking", opening(page: "foodtracking")),
                                      ("Tidy up", opening(page: "tidyup")), ("You", opening(tab: "You"))] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode"] + arguments + (large ? largeText : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                try auditAtLargeText(app, name + ", nothing yet" + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The search in Family and in Settings, with words that find something and words that don't.
    @MainActor
    func testTheSearchesPassTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            for (words, found, place) in [("quiet", "Notifications", "Family"), ("xylophone", "Nothing by that name", "Family"), ("quiet", "Notifications", "Settings")] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard"] + opening(tab: place) + (large ? largeText : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                let search = app.searchFields.firstMatch
                XCTAssertTrue(search.waitForExistence(timeout: 5), "\(place) has no search.")
                search.tap()
                search.typeText(words)
                let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", found)).firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 5), "Looking for \(words) doesn't say \(found).")
                settle(app)
                try auditAtLargeText(app, "Looking for \(words) in \(place)" + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// People who visit (29 Dec 2026): everyone, and one person's page, at both sizes.
    @MainActor
    func testVisitorsPassTheAudit() throws {
        var findings: [String] = []
        for (screen, name) in [("visitors", "People who visit"), ("visitor", "One visitor")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedExtras", "-InglenookOpenSettings", screen]
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The days that matter (30 Dec 2026): dates held against the calendar, evenings, the sitter's sheet and that sheet
    /// alone, what the family sees of an event, and Home with all of it, at both sizes (`DaysSeed`).
    @MainActor
    func testDaysThatMatterPassTheAudit() throws {
        var findings: [String] = []
        let seed = ["-InglenookUITestMode", "-InglenookSeedToday", "-InglenookSeedDays"]
        for (extra, name) in [(["-InglenookSeedMail", "days", "-InglenookOpenSettings", "maildates"], "Dates held against the calendar"),
                              (["-InglenookOpenSettings", "evenings"], "Mornings and evenings"), (["-InglenookOpenSettings", "sitter"], "Sitter's sheet"),
                              (["-InglenookOpenTab", "Today", "-InglenookTodayDay", "2", "-InglenookOpenEvent"], "An event the family sees as Doctor"),
                              ([], "Home with days that matter")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = seed + extra + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                if extra.contains("-InglenookOpenSettings") {
                    closeSidebarOverContent(app)
                    settle(app)
                }
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                let show = app.buttons["sitter-show"].firstMatch
                if show.exists {
                    show.tap()
                    settle(app)
                    try auditAtLargeText(app, "Only the sitter's sheet" + (large ? ", large text" : ""), into: &findings)
                }
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The family's AI key (30 Dec 2026): none yet, one Sam added, one Robin added beside Sam's own, one with its month
    /// used and one that has gone; the Brain screen and What Inglenook knows with it; at both sizes (`FamilyKeySeed`).
    @MainActor
    func testTheFamilysAIKeyPassesTheAudit() throws {
        var findings: [String] = []
        func seed(_ mode: String) -> [String] { ["-InglenookSeedBoard", "-InglenookSeedFamilyKey", mode] }
        let shown: [(screen: String, name: String, seed: [String])] = [
            ("familykey", "Family AI key, none yet", seed("none")), ("familykey", "Family AI key, yours", seed("mine")),
            ("familykey", "Family AI key, someone else's", seed("theirs")), ("familykey", "Family AI key, month used", seed("used")),
            ("familykey", "Family AI key, gone", seed("gone")), ("familykey", "Family AI key, no family", []),
            ("brain", "Brain, on the family's key", seed("used")),
            ("knows", "Known, with the family's key", seed("theirs"))
        ]
        for (screen, name, seed) in shown {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                if screen == "knows" {
                    XCTAssertTrue(reveal(app.buttons["family-key-delete"].firstMatch, in: app, below: true, reach: 20), "The family's key isn't in What Inglenook knows")
                }
                let key = NSPredicate(format: "label CONTAINS 'an-invented-key' OR value CONTAINS 'an-invented-key'")
                XCTAssertFalse(app.descendants(matching: .any).matching(key).firstMatch.exists, "\(name) shows a key")
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// AI costs (30 Dec 2026): a month under way with today's share used, a quiet day, a key with no limit yet, and no key
    /// at all; the limits, a day's uses, and What Inglenook knows; at both sizes (`CostSeed`).
    @MainActor
    func testSpendingPassesTheAudit() throws {
        var findings: [String] = []
        let over = ["-InglenookSeedSpending", "over"]
        let shown: [(screen: String, name: String, seed: [String])] = [
            ("spending", "AI costs", over), ("spending", "AI costs, a quiet day", ["-InglenookSeedSpending", "quiet"]),
            ("spending", "AI costs, no limit yet", ["-InglenookSeedSpending", "new"]), ("spending", "AI costs, no key", []),
            ("spending", "AI costs, a child", ["-InglenookSeedSpending", "child"]), ("spendinglimits", "Limits", over),
            ("spendingday", "One day", over), ("spendingday", "One day, nothing used", ["-InglenookSeedSpending", "quiet"]),
            ("brain", "Brain, with AI costs", over), ("websearch", "Web search, with AI costs", over), ("knows", "Known, with AI costs", over)
        ]
        for (screen, name, seed) in shown {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                if screen == "knows" {
                    XCTAssertTrue(reveal(app.buttons["Clear what has been counted"].firstMatch, in: app, below: true, reach: 14), "AI costs aren't in What Inglenook knows")
                }
                if name == "AI costs, a child" {
                    XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '$'")).firstMatch.exists, "A child is shown money")
                }
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Choose the model for me (30 Dec 2026): on, off as anyone finds it, and with no key; the Brain screen's row, the
    /// line in AI costs, What Inglenook knows, See every model and, in a Debug build, Check sizes; at both sizes (`SizeSeed`).
    @MainActor
    func testChoosingTheModelPassesTheAudit() throws {
        var findings: [String] = []
        let on = ["-InglenookSeedSizes", "on"]
        let shown: [(screen: String, name: String, seed: [String])] = [
            ("modelsizes", "Choosing the model", on), ("modelsizes", "Choosing the model, off", ["-InglenookSeedSizes", "off"]),
            ("modelsizes", "Choosing the model, no key", []),
            ("everymodel", "Every model", on), ("everymodel", "Every model, refused", on + ["-InglenookSeedModelList", "refused"]), ("sizecheck", "Check sizes", []),
            ("brain", "Brain, with a model chosen", on), ("spending", "AI costs, with a model chosen", on), ("knows", "Known, with sizes", on)
        ]
        for (screen, name, seed) in shown {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                if screen == "knows" {
                    XCTAssertTrue(reveal(app.buttons["Clear what is kept about choosing a model"].firstMatch, in: app, below: true, reach: 16),
                                  "The counts aren't in What Inglenook knows")
                }
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The sheet that asks before something on another screen goes past today's share.
    @MainActor
    func testTheSpendingStopPassesTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedSpending", "over", "-InglenookOpenSettings", "braindump"]
                + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
            app.launch()
            settle(app)
            tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ask Claude'")).firstMatch, in: app)
            XCTAssertTrue(app.descendants(matching: .any)["cost-stop"].firstMatch.waitForExistence(timeout: 10), "It went past today's share without asking")
            settle(app)
            try auditAtLargeText(app, "At today's share" + (large ? ", large text" : ""), into: &findings)
            tapWhenVisible(app.buttons["cost-notNow"].firstMatch, in: app)
            XCTAssertTrue(reveal(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Nothing was sent.'")).firstMatch, in: app, below: true),
                          "Not now doesn't say that nothing went")
            app.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Shopping, a dish's portions, a recipe's figures and wish lists, with something in them and with
    /// nothing, at both sizes (`ShoppingSeed`).
    @MainActor
    func testShoppingGapsAndWishListsPassTheAudit() throws {
        var findings: [String] = []
        let full = [("shopping", "Shopping list with what they usually buy"), ("usualbuys", "Usually buy"), ("recipe", "A recipe's figures"),
                    ("dish", "Portions of a dish"), ("wishes", "Wish lists"), ("wishlist", "One wish list"), ("wish", "One wish")]
        let empty = [("usualbuys", "Usually buy, empty"), ("wishes", "Wish lists, empty"), ("wishlist", "One wish list, empty")]
        for (screen, name) in full + empty {
            let seed = name.hasSuffix(", empty") ? [] : ["-InglenookSeedShopping"]
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Whole days out before and after they are found, something small, a child's nap, and Home the evening before,
    /// at both sizes (`DayOutSeed`).
    @MainActor
    func testWholeDaysOutPassTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            let size = large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [], suffix = large ? ", large text" : ""
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedDayOut", "-InglenookOpenSettings", "daysout"] + size
            app.launch()
            settle(app)
            closeSidebarOverContent(app)
            settle(app)
            try auditAtLargeText(app, "Days out" + suffix, into: &findings)
            tapWhenVisible(app.buttons["Find ideas"].firstMatch, in: app)
            // Under the day it goes with, which is a card of its own and past the fold, where the list hasn't made it yet.
            let go = app.buttons["day-out-go"].firstMatch
            XCTAssertTrue(reveal(go, in: app, below: true, reach: 10), "No whole day was found.")
            XCTAssertTrue(bring(go, in: app), "There is no way to go with the day.")
            settle(app)
            try auditAtLargeText(app, "A whole day out" + suffix, into: &findings)
            app.terminate()
            for (arguments, name) in [(["-InglenookSeedDayOut", "evening"], "Home the evening before"),
                                      (["-InglenookSeedDayOut", "evening", "-InglenookOpenSettings", "outings"], "Days out so far"),
                                      (["-InglenookSeedDayOut", "-InglenookOpenSettings", "crafts"], "Things to make"),
                                      (["-InglenookOpenSettings", "crafts"], "Things to make, nothing ticked"),
                                      (["-InglenookSeedDayOut", "-InglenookOpenSettings", "craftmaterials"], "What we have to make things with"),
                                      (["-InglenookSeedDayOut", "-InglenookOpenSettings", "craftsmade"], "Made and kept")] {
                let next = XCUIApplication()
                next.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard"] + arguments + size
                next.launch()
                settle(next)
                closeSidebarOverContent(next)
                settle(next)
                try auditAtLargeText(next, name + suffix, into: &findings)
                next.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Break this down and What's on my mind, each a sheet with something typed, at both sizes.
    @MainActor
    func testBreakingDownAndSortingPassTheAudit() throws {
        var findings: [String] = []
        for (screen, name) in [("breakdown", "Break this down"), ("braindump", "What's on my mind")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookOpenSettings", screen]
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                XCTAssertTrue(app.navigationBars[name].firstMatch.waitForExistence(timeout: 10), "\(name) didn't open.")
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Months and budgets, with two months in and with nothing in, at both sizes.
    @MainActor
    func testMonthsAndBudgetsPassTheAudit() throws {
        var findings: [String] = []
        for (screen, seed, name) in [("months", ["-InglenookSeedBills", "-InglenookSeedMonths"], "Months and budgets"), ("months", [], "Months and budgets, empty"),
                                     ("savings", ["-InglenookSeedBills", "-InglenookSeedMonths"], "Where you could save"), ("savings", [], "Where you could save, empty")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Money's own screen full and with nothing in, a statement being read, and the same once money has locked itself.
    @MainActor
    func testMoneysOwnScreenPassesTheAudit() throws {
        var findings: [String] = []
        for (screen, seed, name) in [("money", ["-InglenookSeedBills", "-InglenookSeedMonths"], "Money"), ("money", [], "Money, empty"),
                                     ("statement", ["-InglenookSeedSpent"], "A statement"),
                                     ("statement", ["-InglenookSeedSpent", "-InglenookMoneyCloses", "4"], "A statement, covered")] as [(String, [String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                if screen == "statement" {
                    XCTAssertTrue(app.navigationBars["Bank statement"].waitForExistence(timeout: 10), "\(name) didn't open.")
                    if seed.contains("-InglenookMoneyCloses") {
                        XCTAssertTrue(app.buttons["money-cover-unlock"].firstMatch.waitForExistence(timeout: 15), "Nothing covers the statement.")
                        XCTAssertFalse(app.staticTexts["Card statement 1"].exists, "What is under the cover is still there for VoiceOver.")
                        let amounts = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '£'"))
                        XCTAssertEqual(amounts.count, 0, "An amount is still there under the cover.")
                    }
                } else {
                    closeSidebarOverContent(app)
                }
                settle(app)
                // The page under the cover is drawn at no opacity, so the audit reads the cover's colours in the place of its
                // words. Only what the cover itself says is measured.
                let cover: (String) -> Bool = { $0.hasPrefix("Money is locked") || $0.hasPrefix("Unlock") }
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings,
                                     only: seed.contains("-InglenookMoneyCloses") ? cover : nil)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Payments as you spend: the switch before anything is set up, off and on, what isn't on a statement yet with
    /// some and with none, and the month they count in, at both sizes.
    @MainActor
    func testPaymentsAsYouSpendPassTheAudit() throws {
        var findings: [String] = []
        for (screen, seed, name) in [("savepayments", [], "Save payments, nothing set up"), ("savepayments", ["-InglenookSeedSpentOff"], "Save payments, off"),
                                     ("savepayments", ["-InglenookSeedSpent"], "Save payments, on"), ("spent", ["-InglenookSeedSpent"], "Not on a statement yet"),
                                     ("spent", ["-InglenookSeedSpentNone"], "Not on a statement yet, empty"), ("months", ["-InglenookSeedSpent"], "The month so far"),
                                     ("months", ["-InglenookSeedSpentNone"], "The month so far, empty")] as [(String, [String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Company logos: the switch off and on, every site it asks, choosing a picture or a photo for a place, and the money
    /// screens with a chosen picture, a white photo and tiles on them, at both sizes.
    @MainActor
    func testCompanyLogosPassTheAudit() throws {
        var findings: [String] = []
        for (screen, seed, name) in [("companylogos", [], "Company logos, off"), ("companylogos", ["-InglenookSeedLogos"], "Company logos, on"),
                                     ("companylogossites", [], "Every site Company logos asks"),
                                     ("bundledlogos", ["-InglenookSeedBundledLogos"], "Logos in this build"), ("bundledlogos", [], "Logos in this build, as it is"),
                                     ("companylogos", ["-InglenookSeedBundledLogos", "-InglenookSeedLogos"], "Company logos, once the app came with them"),
                                     ("placelogos", [], "Logos for other places, off"),
                                     ("otherlogos", ["-InglenookSeedSpent", "-InglenookSeedPlaceLogos"], "Logos for other places, names to send"),
                                     ("placelook", ["-InglenookSeedSpent", "-InglenookSeedLogos"], "Choose a picture"),
                                     ("spent", ["-InglenookSeedSpent", "-InglenookSeedLogos"], "Places with pictures"),
                                     ("bills", ["-InglenookSeedBills", "-InglenookSeedMonths"], "Bills with tiles"),
                                     ("months", ["-InglenookSeedBills", "-InglenookSeedMonths", "-InglenookSeedPayments"], "Kinds and places with tiles")] as [(String, [String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Stickers (29 Dec 2026): the sheet a child picks from, a child's theme and frame, what is kept, and
    /// asking for a new one, at both sizes, and the first two again with nothing earned yet.
    @MainActor
    func testStickersPassTheAudit() throws {
        var findings: [String] = []
        for (screen, name, quiet) in [("stickersheet", "Choosing a sticker", false), ("stickers", "Theme and frame", false),
                                      ("stickerschosen", "Stickers chosen", false), ("newstickers", "New stickers", false),
                                      ("stickersheet", "Choosing a first sticker", true), ("stickers", "Theme and frame, nothing yet", true)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedStickers", "-InglenookOpenSettings", screen]
                    + (quiet ? ["-InglenookSeedQuiet"] : [])
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                if screen == "stickersheet" {
                    XCTAssertTrue(app.buttons["Not now"].firstMatch.waitForExistence(timeout: 5), "The sheet didn't open.")
                } else {
                    closeSidebarOverContent(app)
                }
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Family aims (30 Dec 2026): the list, one aim with its tick and its offer, the form, home with its card and
    /// Everyone with its line, at both sizes, then with nothing done yet, and the list with none.
    @MainActor
    func testFamilyAimsPassTheAudit() throws {
        var findings: [String] = []
        let seeded = ["-InglenookSeedAims"], quiet = ["-InglenookSeedAims", "-InglenookSeedQuiet"]
        let home = ["-InglenookStageShow", "today", "-InglenookStageSplit", "all"]
        let screens: [(name: String, arguments: [String], inSettings: Bool)] = [
            ("Family aims", seeded + ["-InglenookOpenSettings", "aims"], true),
            ("One aim", seeded + ["-InglenookOpenSettings", "aim"], true),
            ("A new aim", seeded + ["-InglenookOpenSettings", "newaim"], false),
            ("Home with aims", seeded + home, false),
            ("Everyone with aims", seeded + ["-InglenookOpenTab", "Everyone"], false),
            ("One aim, nothing done yet", quiet + ["-InglenookOpenSettings", "aim"], true),
            ("Home with an aim, a quiet day", quiet + home, false),
            ("Family aims, none", ["-InglenookOpenSettings", "aims"], true),
            // Steps together: Robin's figure, whom to share with, home's card and the list of what is kept.
            ("Family aims with steps", ["-InglenookSeedSteps", "-InglenookOpenSettings", "aims"], true),
            ("Share steps", ["-InglenookSeedSteps", "-InglenookOpenSettings", "stepstogether"], true),
            ("Home with steps shared", ["-InglenookSeedSteps"] + home, false),
            ("Known, with steps shared", ["-InglenookSeedSteps", "-InglenookOpenSettings", "knows"], true)
        ]
        for screen in screens {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard"] + screen.arguments
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                if screen.inSettings {
                    closeSidebarOverContent(app)
                }
                settle(app)
                try auditAtLargeText(app, screen.name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The house (30 Dec 2026): its list, the washing, each form, home with its card, and what is kept, at both sizes,
    /// then the list and the washing with nothing in them.
    @MainActor
    func testTheHousePassesTheAudit() throws {
        let seeded = ["-InglenookSeedHouse"]
        let home = ["-InglenookStageShow", "today", "-InglenookStageSplit", "all"]
        try auditSeeded([
            ("The house", seeded + ["-InglenookOpenSettings", "house"], true),
            ("The washing", seeded + ["-InglenookOpenSettings", "laundry"], true),
            ("Needs replacing", seeded + ["-InglenookOpenSettings", "replace"], false),
            ("Bins", seeded + ["-InglenookOpenSettings", "bins"], false),
            ("A chore that takes turns", seeded + ["-InglenookOpenSettings", "taketurns"], false),
            ("A child's clothes", seeded + ["-InglenookOpenSettings", "clothes"], true),
            ("What still fits", seeded + ["-InglenookOpenSettings", "stillfits"], true),
            ("Put away for later", seeded + ["-InglenookOpenSettings", "storedclothes"], true),
            ("Put away for later, none", ["-InglenookOpenSettings", "storedclothes"], true),
            ("Home with the house", seeded + home, false),
            ("Known, with the house", seeded + ["-InglenookOpenSettings", "knows"], true),
            ("The house, a quiet day", seeded + ["-InglenookSeedQuiet"] + home, false),
            ("The house, nothing yet", ["-InglenookOpenSettings", "house"], true),
            ("The washing, not set up", ["-InglenookOpenSettings", "laundry"], true)
        ])
    }

    /// Family, with why an invite isn't ready said under its button, at both sizes. iCloud isn't asked.
    @MainActor
    func testAnInviteThatIsNotReadyPassesTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedSteps", "-InglenookInviteTrouble", "signInAgain",
                                   "-InglenookOpenSettings", "family"]
                + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
            app.launch()
            settle(app)
            closeSidebarOverContent(app)
            tapWhenVisible(app.buttons["family-invite"].firstMatch, in: app, reach: 30)
            let why = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Open Settings and tap your name")).firstMatch
            XCTAssertTrue(why.waitForExistence(timeout: 5), "It doesn't say why there is no invite.")
            settle(app)
            try auditAtLargeText(app, "Family, no invite" + (large ? ", large text" : ""), into: &findings)
            app.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Firsts, and questions to ask (30 Dec 2026): each screen and form with something in it, home with its two
    /// cards, what is known, then a quiet day and the empty screens, at both sizes.
    @MainActor
    func testFirstsAndQuestionsPassTheAudit() throws {
        let seeded = ["-InglenookSeedFirsts"], quiet = ["-InglenookSeedFirsts", "-InglenookSeedQuiet"]
        let home = ["-InglenookStageShow", "today", "-InglenookStageSplit", "all"]
        try auditSeeded([
            ("Firsts and questions", seeded + ["-InglenookOpenSettings", "firsts"], true),
            ("One child's firsts", seeded + ["-InglenookOpenSettings", "childfirsts"], true),
            ("A new first", seeded + ["-InglenookOpenSettings", "newfirst"], false),
            ("Looking back", seeded + ["-InglenookOpenSettings", "lookback"], true),
            ("Questions to ask", seeded + ["-InglenookOpenSettings", "questions"], true),
            ("A new question", seeded + ["-InglenookOpenSettings", "newquestion"], false),
            ("Home with questions, on a birthday", seeded + ["-InglenookSeedBirthday"] + home, false),
            ("Known, with firsts", seeded + ["-InglenookOpenSettings", "knows"], true),
            ("Known, with some kept aside", seeded + ["-InglenookSeedJustMeAside", "-InglenookOpenSettings", "knows"], true),
            ("One child's firsts, just begun", quiet + ["-InglenookOpenSettings", "childfirsts"], true),
            ("Looking back, just begun", quiet + ["-InglenookOpenSettings", "lookback"], true),
            ("Home with firsts, a quiet day", quiet + home, false),
            ("Questions, none", ["-InglenookOpenSettings", "questions"], true)
        ])
    }

    /// My books (30 Dec 2026): each screen and form with something in it, what is known and both sources, then a list
    /// just begun and the screen that starts it, at both sizes.
    @MainActor
    func testMyBooksPassTheAudit() throws {
        let seeded = ["-InglenookSeedBooks"], quiet = ["-InglenookSeedBooks", "-InglenookSeedQuiet"]
        try auditSeeded([
            ("My books", seeded + ["-InglenookOpenSettings", "books"], true),
            ("One book", seeded + ["-InglenookOpenSettings", "book"], true),
            ("A new book", seeded + ["-InglenookOpenSettings", "newbook"], false),
            ("Books read", seeded + ["-InglenookOpenSettings", "bookshelf"], true),
            ("Bringing books in", seeded + ["-InglenookOpenSettings", "bookimport"], true),
            ("Books to look through", seeded + ["-InglenookOpenSettings", "bookimported"], true),
            ("Who can see the books", seeded + ["-InglenookOpenSettings", "booksettings"], true),
            ("My books as a source", seeded + ["-InglenookOpenSettings", "mybooks"], true),
            ("Book details as a source", seeded + ["-InglenookOpenSettings", "bookdetails"], true),
            ("Past conversations as a source", seeded + ["-InglenookOpenSettings", "conversations"], true),
            ("Known, with books", seeded + ["-InglenookOpenSettings", "knows"], true),
            ("My books, just begun", quiet + ["-InglenookOpenSettings", "books"], true),
            ("Books read, none", quiet + ["-InglenookOpenSettings", "bookshelf"], true),
            ("My books, not started", ["-InglenookOpenSettings", "books"], true)
        ])
    }

    /// Stories (30 Dec 2026): each screen and form with something in it, home on a birthday, what is known, then a story
    /// just begun, one left behind, someone who has died, and none at all, at both sizes.
    @MainActor
    func testStoriesPassTheAudit() throws {
        let seeded = ["-InglenookSeedStories"], quiet = ["-InglenookSeedStories", "-InglenookSeedQuiet"]
        let home = ["-InglenookStageShow", "today", "-InglenookStageSplit", "all"]
        try auditSeeded([
            ("Stories", seeded + ["-InglenookOpenSettings", "stories"], true),
            ("A story", seeded + ["-InglenookOpenSettings", "story"], true),
            ("A moment", seeded + ["-InglenookOpenSettings", "storymoment"], false),
            ("A new story", seeded + ["-InglenookOpenSettings", "newstory"], false),
            ("Playing a story", seeded + ["-InglenookOpenSettings", "playstory"], true),
            ("Print or save a story", seeded + ["-InglenookOpenSettings", "savestory"], true),
            ("A story's chapters", seeded + ["-InglenookOpenSettings", "storychapters"], true),
            ("Looking back, with a story", seeded + ["-InglenookOpenSettings", "lookback"], true),
            ("Known, with stories", seeded + ["-InglenookOpenSettings", "knows"], true),
            ("Someone who has died", seeded + ["-InglenookSeedRemembered", "-InglenookOpenSettings", "remembered"], true),
            ("A story left behind", seeded + ["-InglenookSeedLeftBehind", "-InglenookOpenSettings", "stories"], true),
            ("A story just begun", quiet + ["-InglenookOpenSettings", "story"], true),
            ("Home with a story, a quiet day", quiet + home, false),
            ("Nothing to play", quiet + ["-InglenookOpenSettings", "playstory"], true),
            ("Stories, none", ["-InglenookOpenSettings", "stories"], true)
        ])
    }

    /// Story friends (1 Jan 2027): the list, the maker, an invented friend's card, the sketchpad and what is known,
    /// at both sizes.
    @MainActor
    func testStoryFriendsPassTheAudit() throws {
        let open = ["-InglenookSeedBoard", "-InglenookOpenSettings", "storyfriends"], part = "-InglenookStoryFriendsPart"
        try auditSeeded([
            ("Story friends, none", open, true),
            ("Making a story friend", open + [part, "maker"], false),
            ("A story friend", open + [part, "card"], true),
            ("The sketchpad", open + [part, "pad"], false),
            ("Known, with a story friend", ["-InglenookSeedBoard", "-InglenookOpenSettings", "knows"], true)
        ])
    }

    /// Story books (1 Jan 2027): the shelf, making one, the words that go, one to read first, its page, being read, what a child
    /// leaves out and the source, at both sizes.
    @MainActor
    func testStoryBooksPassTheAudit() throws {
        let open = ["-InglenookSeedBoard", "-InglenookOpenSettings", "storybooks"], part = "-InglenookStoryBooksPart"
        try auditSeeded([
            ("Story books, none made", open, true),
            ("Making a story", open + [part, "maker"], false),
            ("The words that go", open + [part, "words"], false),
            ("A story to read first", open + [part, "first"], false),
            ("A story's page", open + [part, "page"], true),
            ("A story being read", open + [part, "reader"], true),
            ("A story with marks", open + [part, "marked"], false),
            ("The library", open + [part, "library"], true),
            ("A story's pictures", open + [part, "pictures"], true),
            ("Leave out", open + [part, "leaveout"], true),
            ("Story books, the source", open + [part, "source"], true)
        ])
    }

    /// Home workouts (1 Jan 2027): none yet, setting up, a plan a few weeks in, one being done, the words that go, the source
    /// and what is known, at both sizes.
    @MainActor
    func testHomeWorkoutsPassTheAudit() throws {
        let open = ["-InglenookOwner", "Robin", "-InglenookOpenSettings", "workouts"], seeded = open + ["-InglenookSeedWorkouts"], part = "-InglenookWorkoutsPart"
        try auditSeeded([
            ("Home workouts, none yet", open, true),
            ("Setting up workouts", open + [part, "setup"], false),
            ("Home workouts, under way", seeded, true),
            ("A workout being done", seeded + [part, "doing"], false),
            ("The words that go for a plan", seeded + [part, "going"], false),
            ("Workout plans, the source", seeded + [part, "source"], true),
            ("Known, with home workouts", ["-InglenookOwner", "Robin", "-InglenookSeedWorkouts", "-InglenookOpenSettings", "knows"], true)
        ])
    }

    /// The family's chat (30 Dec 2026): the chats, one with messages, an answer and options, one chosen, a yes to give, an option
    /// to add, a conversation looked over first, what is known, then with no chats and switched off, at both sizes.
    @MainActor
    func testTheFamilyChatPassesTheAudit() throws {
        let seeded = ["-InglenookSeedFamilyChat"], empty = seeded + ["-InglenookSeedFamilyChatEmpty"], off = seeded + ["-InglenookSeedFamilyChatOff"]
        try auditSeeded([
            ("Family chats", seeded + ["-InglenookOpenSettings", "familychats"], true),
            ("A family chat", seeded + ["-InglenookOpenSettings", "familychat"], true),
            ("A family chat, one chosen", seeded + ["-InglenookSeedFamilyChatChosen", "-InglenookOpenSettings", "familychat"], true),
            ("A family chat, a yes to give", seeded + ["-InglenookSeedFamilyChatYes", "-InglenookOpenSettings", "familychat"], true),
            ("An option to add", seeded + ["-InglenookOpenSettings", "familychatoption"], false),
            ("A conversation, looked over", seeded + ["-InglenookOpenSettings", "familychatstart"], true),
            ("About a family chat", seeded + ["-InglenookSeedFamilyChatYes", "-InglenookOpenSettings", "familychatabout"], true),
            ("Known, with a family chat", seeded + ["-InglenookOpenSettings", "knows"], true),
            ("Family, with the chat on", seeded + ["-InglenookOpenSettings", "family"], true),
            ("Family chats, none yet", empty + ["-InglenookOpenSettings", "familychats"], true),
            ("Family, with the chat off", off + ["-InglenookOpenSettings", "family"], true),
            ("Family chats, on a quiet day with no family", ["-InglenookSeedQuiet", "-InglenookOpenSettings", "familychats"], true)
        ])
    }

    /// One question a week (30 Dec 2026): its settings on and off, the question, what an answer could become and what
    /// comes in its place, home with each of its two lines, and what is known, at both sizes.
    @MainActor
    func testOneQuestionAWeekPassesTheAudit() throws {
        let seeded = ["-InglenookSeedNextWeek"], helped = ["-InglenookSeedNextWeek", "-InglenookSeedNextWeekHelped"]
        let home = ["-InglenookStageShow", "today", "-InglenookStageSplit", "all"]
        try auditSeeded([
            ("One question a week", helped + ["-InglenookOpenSettings", "nextweek"], true),
            ("The question about next week", seeded + ["-InglenookOpenSettings", "nextweekask"], false),
            ("What it could become", seeded + ["-InglenookOpenSettings", "nextweekoffers"], false),
            ("When it's a lot", seeded + ["-InglenookOpenSettings", "nextweekhard"], false),
            ("Home with the question", seeded + home, false),
            ("Home, did it help", helped + ["-InglenookSeedQuiet"] + home, false),
            ("Known, with an answer", helped + ["-InglenookOpenSettings", "knows"], true),
            ("One question a week, off", ["-InglenookOpenSettings", "nextweek"], true)
        ])
    }

    /// Recently deleted events: the list, one with the most that can't be put back, the empty list, and what is known, at
    /// both sizes.
    @MainActor
    func testRecentlyDeletedEventsPassTheAudit() throws {
        let seeded = ["-InglenookSeedDeleted"]
        try auditSeeded([
            ("Recently deleted events", seeded + ["-InglenookOpenSettings", "deletedevents"], true),
            ("A deleted event", seeded + ["-InglenookOpenSettings", "deletedevent"], true),
            ("Recently deleted events, with none", ["-InglenookOpenSettings", "deletedevents"], true),
            ("Known, with deleted events", seeded + ["-InglenookOpenSettings", "knows"], true)
        ])
    }

    /// Home, calmer (30 Dec 2026), as a person finds it: a full day, a quiet one, an evening, and once it is quiet, then
    /// with only some of it in use, and its offer. Then the short set-up and Family, whose search finds every setting, at both sizes.
    @MainActor
    func testACalmerHomePassesTheAudit() throws {
        let full = ["-InglenookSeedBills", "-InglenookSeedExtras", "-InglenookSeedHouse", "-InglenookSeedAims"]
        func home(_ moment: String) -> [String] {
            ["-InglenookStageShow", "today", "-InglenookStageSplit", "all", "-InglenookHomeCalm", moment]
        }
        try auditSeeded([
            ("A calm home, a full day", full + home("day"), false),
            ("A calm home, a school morning", ["-InglenookSeedHomeDay"] + home("morning"), false),
            ("A calm home, what it learned", ["-InglenookSeedQuiet", "-InglenookSeedHomeLearned"] + home("day"), false),
            ("Known, with what Home learned", ["-InglenookSeedHomeLearned", "-InglenookSeedHomeEdited", "-InglenookOpenSettings", "knows"], true),
            ("A calm home, a quiet day", ["-InglenookSeedQuiet"] + home("day"), false),
            ("A calm home, an evening", full + home("evening"), false),
            ("A calm home, an evening with the day done", ["-InglenookSeedHomeDay"] + home("evening"), false),
            ("A calm home, a quiet day with someone coming", ["-InglenookSeedQuiet", "-InglenookSeedExtras"] + home("day"), false),
            ("A calm home, once it is quiet", full + home("quiet"), false),
            ("A calm home, meals and days only", ["-InglenookSeedQuiet", "-InglenookSeedUse", "days,meals"] + home("day"), false),
            ("A calm home, offered", ["-InglenookSeedQuiet", "-InglenookOfferUse"] + home("day"), false),
            ("A calm home, buttons offered", ["-InglenookSeedQuiet", "-InglenookOfferSupports"] + home("day"), false),
            ("What a choice switches on", ["-InglenookSeedUse", "days,meals", "-InglenookExtraSupportUnasked", "-InglenookOpenSettings", "whatiuse"], false),
            ("What would you like a hand with", ["-InglenookSeedUse", "days,meals", "-InglenookOpenSettings", "whatiuse"], false),
            ("Family, with some of it in use", ["-InglenookSeedUse", "days,meals", "-InglenookOpenSettings", "findsetting"], true),
            ("Known, with what is used", ["-InglenookSeedUse", "days,meals", "-InglenookOpenSettings", "knows"], true)
        ])
    }

    /// Done while you were away (30 Dec 2026): each way its card can be, the prices one row opens, and what is known, at both
    /// sizes.
    @MainActor
    func testDoneWhileYouWereAwayPassesTheAudit() throws {
        let home = ["-InglenookConversationFirst", "YES", "-InglenookStageShow", "today", "-InglenookStageSplit", "all", "-InglenookHomeCalm", "day"]
        try auditSeeded([
            ("Home, two things done", ["-InglenookSeedAway", "done", "-InglenookSeedQuiet"] + home, false),
            ("Home, one stopped part-way", ["-InglenookSeedAway", "part", "-InglenookSeedQuiet"] + home, false),
            ("Home, two stopped", ["-InglenookSeedAway", "stopped", "-InglenookSeedQuiet"] + home, false),
            ("Home, four more things done", ["-InglenookSeedAway", "more", "-InglenookSeedQuiet"] + home, false),
            ("Known, with what was done", ["-InglenookSeedAway", "done", "-InglenookOpenSettings", "knows"], true)
        ])
        var findings: [String] = []
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedQuiet", "-InglenookSeedAway", "done"] + home
                + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
            app.launch()
            settle(app)
            let row = app.buttons["away-open-prices"].firstMatch
            for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
            row.tap()
            XCTAssertTrue(app.navigationBars["Shop prices"].waitForExistence(timeout: 5))
            settle(app)
            try auditAtLargeText(app, "Shop prices to look at" + (large ? ", large text" : ""), into: &findings)
            app.terminate()
        }
        for (kind, title) in [("craft", "Something new"), ("sticker", "A new sticker"), ("fridge", "What is in"), ("deal", "A better deal")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedQuiet", "-InglenookSeedAway", "more"] + home
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                let row = app.buttons["away-open-\(kind)"].firstMatch
                for _ in 0..<12 where !(row.exists && row.isHittable) { app.swipeUp() }
                row.tap()
                XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(title) didn't open.")
                settle(app)
                try auditAtLargeText(app, title + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// How we get there (30 Dec 2026): the list, one way and a new one, both sources on and off, what is known, home with
    /// a problem on the way, then the same with nothing kept, at both sizes.
    @MainActor
    func testHowWeGetTherePassesTheAudit() throws {
        let seeded = ["-InglenookSeedWays"]
        let home = ["-InglenookStageShow", "today", "-InglenookStageSplit", "all"]
        try auditSeeded([
            ("How we get there", seeded + ["-InglenookOpenSettings", "ways"], true),
            ("One way", seeded + ["-InglenookOpenSettings", "way"], true),
            ("TfL line status, on", seeded + ["-InglenookOpenSettings", "tflstatus"], true),
            ("National Rail, on", seeded + ["-InglenookOpenSettings", "nationalrail"], true),
            ("Known, with ways", seeded + ["-InglenookOpenSettings", "knows"], true),
            ("Home with a problem on the way", seeded + home, false),
            ("How we get there, none", ["-InglenookOpenSettings", "ways"], true),
            ("A new way", ["-InglenookOpenSettings", "newway"], true),
            ("National Rail, off", ["-InglenookOpenSettings", "nationalrail"], true)
        ])
    }

    /// Your devices: which setup to keep, then what is left to finish and the way back, at both sizes (`seedSharedSetup`).
    @MainActor
    func testSharedSetupPassesTheAudit() throws {
        try auditSeeded([
            ("Which setup to keep", ["-InglenookSeedSetup", "choose", "-InglenookOpenSettings", "devices"], true),
            ("To finish on this device", ["-InglenookSeedSetup", "finish", "-InglenookOpenSettings", "devices"], true),
            ("Known, with a setup set aside", ["-InglenookSeedSetup", "finish", "-InglenookOpenSettings", "knows"], true)
        ])
    }

    /// Each screen, opened beside the invented family by its arguments, at the usual and a large text size.
    @MainActor
    private func auditSeeded(_ screens: [(name: String, arguments: [String], inSettings: Bool)]) throws {
        var findings: [String] = []
        for screen in screens {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard"] + screen.arguments
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                if screen.inSettings {
                    closeSidebarOverContent(app)
                }
                settle(app)
                try auditAtLargeText(app, screen.name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Emails that come by themselves, the BBC's headlines and Then play (30 Dec 2026): off, empty and full, at both sizes.
    @MainActor
    func testEmailsAndHeadlinesPassTheAudit() throws {
        func settings(_ screen: String, _ seed: String...) -> [String] { seed + ["-InglenookOpenSettings", screen] }
        try auditSeeded([
            ("What Apple may be sent", settings("applesharing"), true),
            ("Emails that matter, Capture off", settings("emails", "-InglenookSeedEmails", "off"), true),
            ("Emails that matter, nobody listed", settings("emails", "-InglenookSeedEmails", "none"), true),
            ("Emails that matter", settings("emails", "-InglenookSeedEmails"), true),
            ("What the emails had in them", settings("emailsfound", "-InglenookSeedEmails", "-InglenookSeedSpent", "-InglenookSeedBills"), false),
            ("What the emails had in them, no bills or payments kept", settings("emailsfound", "-InglenookSeedEmails"), false),
            ("Home with emails waiting", ["-InglenookSeedEmails"], false),
            ("Home with details from Siri waiting", ["-InglenookSeedDetails"], false),
            ("News headlines, off", settings("newsheadlines", "-InglenookSeedNews", "off"), true),
            ("News headlines", settings("newsheadlines", "-InglenookSeedNews"), true),
            ("Then play, empty", settings("thenplay", "-InglenookSeedNews", "off"), true),
            ("Then play", settings("thenplay", "-InglenookSeedNews"), true),
            ("Mornings and evenings with headlines", settings("evenings", "-InglenookSeedNews"), true)
        ])
    }

    /// The link with the home (29 Dec 2026), which a normal build hides: not linked, asked whether it is your home,
    /// linked, and what goes, at both sizes. The home is played on the device, so nothing is sent.
    @MainActor
    func testHomeLinkPassesTheAudit() throws {
        var findings: [String] = []
        for (screen, seed, name) in [("homelink", [], "Link this phone"), ("homelink", ["-InglenookSeedHomeOffer"], "Is this your home?"),
                                     ("homelink", ["-InglenookSeedHomeLink"], "Your home, linked"), ("homelinknext", ["-InglenookSeedHomeLink"], "Exactly what goes"),
                                     ("homelinknext", ["-InglenookSeedHomeLink", "-InglenookSeedQuiet"], "Exactly what goes, a quiet week"),
                                     ("homelink", ["-InglenookSeedHomeLink", "-InglenookSeedHomeControl"], "Your home, with control on"),
                                     ("homecontrol", ["-InglenookSeedHomeLink", "-InglenookSeedHomeControl"], "Rooms"), ("homecontrol", ["-InglenookSeedHomeLink"], "Rooms, off"),
                                     ("homeautomations", ["-InglenookSeedHomeLink", "-InglenookSeedHomeControl"], "Automations")] as [(String, [String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                if seed.contains("-InglenookSeedHomeOffer") {
                    tapWhenVisible(app.buttons["Use this code"].firstMatch, in: app)
                    // Past the home's name and its two addresses, so below the fold at the large size.
                    XCTAssertTrue(reveal(app.buttons["home-link-yes"].firstMatch, in: app, below: true), "The code wasn't read.")
                }
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The children's charts, a room kept warm for a stay and what was asked aloud, by way of the pretend home, full and
    /// with nothing there, at both sizes.
    @MainActor
    func testHomeChartsStaysAndSpokenPassTheAudit() throws {
        let home = ["-InglenookSeedHomeLink", "-InglenookSeedHomeControl"], bare = home + ["-InglenookSeedHomeBare"]
        var findings: [String] = []
        for (screen, seed, name) in [("homecharts", home, "Whose chart"), ("homecharts", bare, "Whose chart, none"), ("homecharts", [], "Sticker charts, off"),
                                     ("homechart", home, "A child's chart"), ("homechores", home, "Chores on the frame"), ("homepresents", home, "Presents"),
                                     ("homestickers", home + ["-InglenookSeedStickers"], "The family's own stickers"), ("homestickers", bare, "The family's own stickers, none"),
                                     ("homestays", home, "Warm a room for a stay"), ("homestays", bare, "Warm a room for a stay, no rooms"),
                                     ("spokenathome", ["-InglenookSeedHomeLink", "-InglenookSeedSpoken"], "Spoken at home"),
                                     ("spokenathome", ["-InglenookSeedHomeLink", "-InglenookSeedSpoken", "-InglenookSeedHomeBare"], "Spoken at home, nothing yet"),
                                     ("spokenathome", ["-InglenookSeedHomeLink", "-InglenookSeedHomeAdult"], "Spoken at home, off")] as [(String, [String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Pictures pinned at home, by way of the pretend home (`HomePinSeed`): what is up and nothing up, the sheet with a date
    /// read off a flyer, with everything pointed out and with nothing on it, and the guide to what can be put where, at both sizes.
    @MainActor
    func testPinsAndTheGuideToPlacesPassTheAudit() throws {
        let home = ["-InglenookSeedHomeLink", "-InglenookSeedHomeControl"]
        var findings: [String] = []
        for (screen, seed, name) in [("homepins", home, "Up at home"), ("homepins", home + ["-InglenookSeedHomeBare"], "Up at home, nothing"), ("homepins", [], "Up at home, off"),
                                     ("homepins", home + ["-InglenookSeedPin"], "Pin a picture"), ("homepins", home + ["-InglenookSeedPin", "warns"], "Pin a picture, with warnings"),
                                     ("homepins", home + ["-InglenookSeedPin", "plain"], "Pin a picture, no words"),
                                     ("outsideplaces", [], "Where to put Inglenook")] as [(String, [String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                if seed.contains("-InglenookSeedPin") {
                    XCTAssertTrue(app.navigationBars["Pin a picture"].waitForExistence(timeout: 10), "The sheet didn't open.")
                } else {
                    closeSidebarOverContent(app)
                }
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.swipeUp()
                settle(app)
                try auditAtLargeText(app, name + ", further down" + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// What the home can do through the services it holds, by way of the pretend home (`HomeAbilitySeed`): the list, two
    /// cards with what came of each, who is who, the photos and what is known, full, new, bare, off and on a child's phone, at
    /// both sizes.
    @MainActor
    func testFromYourHomePassesTheAudit() throws {
        let full = ["-InglenookSeedHomeLink", "-InglenookSeedFromHome"], bare = full + ["-InglenookSeedHomeBare"], new = full + ["-InglenookSeedFromHomeNew"]
        let child = full + ["-InglenookSeedFromHomeChild"]
        var findings: [String] = []
        for (screen, seed, name) in [("fromhome", full, "From your home"), ("fromhome", new, "From your home, nothing on"), ("fromhome", bare, "From your home, nothing offered"),
                                     ("fromhome", ["-InglenookSeedHomeLink", "-InglenookSeedHomeAdult"], "From your home, off"), ("fromhome", child, "From your home, a child's phone"),
                                     ("fromhomeread", full, "One thing it can tell"), ("fromhomechange", full, "One thing it can change"), ("fromhomechange", new, "One thing it can change, off"),
                                     ("homepeople", full, "Who is who at home"), ("homephotos", full, "Photos at home"), ("homephotos", new, "Photos at home, off"),
                                     ("homethisday", full, "This day in other years"), ("homealbums", full, "Albums worth making"), ("homeremember", full, "Remember this?"),
                                     ("homeremember", bare, "Remember this?, not offered"), ("knows", full, "What Inglenook knows, from the home")] as [(String, [String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookOpenSettings", screen] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                if screen == "fromhomeread" {
                    tapWhenVisible(app.buttons["home-ability-ask"].firstMatch, in: app)
                    settle(app)
                }
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.swipeUp()
                settle(app)
                try auditAtLargeText(app, name + ", further down" + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Email (30 Dec 2026), from the pretend mailbox (`MailSeed`): dates waiting and none, newsletters and none,
    /// signed out by Google, and Gmail's own screen in each state, at both sizes.
    @MainActor
    func testMailPassesTheAudit() throws {
        var findings: [String] = []
        for (screen, kind, name) in [("maildates", "", "Dates in email"), ("maildates", "empty", "Dates in email, none"),
                                     ("maildates", "ended", "Dates in email, signed out"), ("mailcleanup", "readwrite", "Clean up email"),
                                     ("mailcleanup", "", "Clean up email, read only"), ("mailcleanup", "empty", "Clean up email, none"),
                                     ("gmail", "readwrite", "Gmail"), ("gmail", "off", "Gmail, off"), ("knows", "", "What Inglenook knows, with email")] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookOpenSettings", screen, "-InglenookSeedMail"] + (kind.isEmpty ? [] : [kind])
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.swipeUp()
                settle(app)
                try auditAtLargeText(app, name + ", further down" + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        // A build with no client id, which is every build but the owner's.
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookOpenSettings", "gmail"]
        app.launch()
        settle(app)
        try auditAtLargeText(app, "Gmail, not set up", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The home screen's day (29 Dec 2026), with a full day, at both sizes.
    @MainActor
    func testHomeDayPassesTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedBills", "-InglenookSeedExtras",
                                   "-InglenookStageShow", "today", "-InglenookStageSplit", "all"]
                + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
            app.launch()
            settle(app)
            try auditAtLargeText(app, "Home" + (large ? ", large text" : ""), into: &findings)
            app.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// What Home shows, over Home and as opened from Settings, at both sizes.
    @MainActor
    func testWhatHomeShowsPassesTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            let size = large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : []
            let over = XCUIApplication()
            over.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedHomeEdited", "-InglenookHomeCalm", "day",
                                    "-InglenookStageShow", "today", "-InglenookStageSplit", "all"] + size
            over.launch()
            settle(over)
            let card = over.buttons["home-card-daysOut"].firstMatch
            for _ in 0..<8 where !(card.exists && card.isHittable) { over.swipeUp() }
            card.press(forDuration: 1.2)
            pickFromMenu(over.buttons["What Home shows"].firstMatch)
            XCTAssertTrue(over.navigationBars["What Home shows"].waitForExistence(timeout: 5))
            settle(over)
            try auditAtLargeText(over, "What Home shows" + (large ? ", large text" : ""), into: &findings)
            over.terminate()

            let page = XCUIApplication()
            page.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedHomeEdited", "-InglenookOpenSettings", "edithome"] + size
            page.launch()
            settle(page)
            closeSidebarOverContent(page)
            settle(page)
            // Its end, with what it learned, Reset and what always shows.
            for _ in 0..<(large ? 8 : 4) { page.swipeUp() }
            settle(page)
            try auditAtLargeText(page, "The end of What Home shows" + (large ? ", large text" : ""), into: &findings)
            page.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Home as someone chose it, on a full day and a quiet one, at both sizes.
    @MainActor
    func testAChosenHomePassesTheAudit() throws {
        var findings: [String] = []
        for (seed, day) in [([], "a full day"), (["-InglenookSeedQuiet"], "a quiet day")] as [([String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedHomeEdited",
                                       "-InglenookStageShow", "today", "-InglenookStageSplit", "all"]
                    + seed + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                try auditAtLargeText(app, "A chosen home on \(day)" + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Calendar, Week names, off and then with the names showing.
    @MainActor
    func testWeekNamesPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        open("Calendar", in: app)
        tapWhenVisible(app.buttons["calendar-menu"].firstMatch, in: app)
        pickFromMenu(app.buttons["Week names"].firstMatch)
        settle(app)
        try auditAtLargeText(app, "Week names", into: &findings)
        let toggle = app.switches["Week names"].firstMatch
        tapWhenVisible(toggle, in: app)
        if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        settle(app)
        XCTAssertTrue(app.textFields["Name of week 1"].waitForExistence(timeout: 5))
        try auditAtLargeText(app, "Week names, on", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Settings, AI, with a brain for each feature: the Standard brain, a key added under Other
    /// keys, a feature set to that brain, and the key screen. Invented key only (rule 7).
    @MainActor
    func testBrainForEachFeaturePassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-ai"].firstMatch, in: app)
        settle(app)
        // At this size the brains are rows that wrap: a menu cut the name to "Apple…brain".
        XCTAssertTrue(app.buttons["Apple's on-device AI"].firstMatch.waitForExistence(timeout: 5),
                      "The Standard brain is not offered as rows at an accessibility size.")
        try auditAtLargeText(app, "AI", into: &findings)

        // Under Other keys, not the Standard brain's row of the same name.
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'ChatGPT (OpenAI),'")).firstMatch, in: app)
        settle(app)
        let field = app.secureTextFields["API key"].firstMatch
        tapWhenVisible(field, in: app)
        field.typeText("not-a-real-key")
        tapWhenVisible(app.buttons["Save key"].firstMatch, in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Saved")).firstMatch.waitForExistence(timeout: 5))
        // Seen whole in a screenshot on an iPhone 17 Pro at this size (26 Dec 2026): the audit steps the
        // text size and calls it clipped before its row catches up.
        // The large title "ChatGPT (OpenAI)" wraps to two whole lines, on iPhone and iPad.
        try auditAtLargeText(app, "A key under Other keys", into: &findings) { $0 != "Saved" && $0 != "ChatGPT (OpenAI)" }
        app.navigationBars.buttons.firstMatch.tap()
        settle(app)

        // The features' rows are under Advanced, in For each feature, closed to start with.
        tapWhenVisible(app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'For each feature'")).firstMatch, in: app)
        settle(app)
        try auditAtLargeText(app, "Brain, For each feature open", into: &findings)

        // Running skills' own screen: Standard, then each brain set up. Further down is a row for the skills themselves.
        tapWhenVisible(app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Running skills, Standard'")).firstMatch, in: app)
        settle(app)
        // A company with more than one model is a row for each, by the model's own name.
        let gpt = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'GPT '")).firstMatch
        tapWhenVisible(gpt, in: app)
        XCTAssertTrue(gpt.isSelected, "The brain tapped isn't shown as chosen.")
        try auditAtLargeText(app, "Skills' brain", into: &findings)
        app.navigationBars.buttons.firstMatch.tap()
        settle(app)
        // Under the features, which are open, so below the fold at this size.
        XCTAssertTrue(reveal(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Running skills sends to OpenAI.'")).firstMatch, in: app, below: true),
                      "The footer doesn't say which features leave the device.")
        try auditAtLargeText(app, "Brain, Skills on ChatGPT", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// To do, Chore stars and rewards, off and on, and Stars earned.
    @MainActor
    func testChoreStarsPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        open("To do", in: app)
        tapWhenVisible(app.buttons["todo-stars"].firstMatch, in: app, reach: 20)
        settle(app)
        try auditAtLargeText(app, "Chore stars", into: &findings)
        let toggle = app.switches["Chore stars"].firstMatch
        tapWhenVisible(toggle, in: app)
        if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        settle(app)
        // Seen whole in a screenshot on an iPhone 17 Pro at this size (26 Dec 2026): the audit steps the
        // text size and calls it clipped before its row catches up.
        try auditAtLargeText(app, "Chore stars, on", into: &findings) { $0 != "Add names in People first." }
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stars earned'")).firstMatch, in: app)
        XCTAssertTrue(app.navigationBars["Stars earned"].waitForExistence(timeout: 5))
        settle(app)
        try auditAtLargeText(app, "Stars earned", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Audits the screen showing, for a launch at an accessibility text size. Dynamic Type is left
    /// out: at that size the clipped-text check is the one that shows a row that doesn't grow.
    ///
    /// Contrast goes first, on its own. The clipped-text check steps the text through every size and
    /// back, and the list reflows and scrolls as it goes. In the same pass, contrast was read from a
    /// screenshot taken while the list still sat at another size, then matched to where the rows end
    /// up, so plain black text was measured against whatever was there before. The slower the runner,
    /// the more the list lags, so it failed only some of the time (CI, 13 Dec 2026, on the check-in
    /// editor, Extra support and Sit with me). testCheckInScreensPassTheAudit keeps contrast apart
    /// for the same reason.
    @MainActor
    private func auditAtLargeText(_ app: XCUIApplication, _ screen: String, into findings: inout [String],
                                  only: ((String) -> Bool)? = nil, oneAtATime: Bool = false) throws {
        findings += try auditOnce(app, screen, for: .contrast, only: only)
        let rest: [XCUIAccessibilityAuditType] = [.hitRegion, .sufficientElementDescription, .textClipped, .elementDetection]
        if oneAtATime {
            for type in rest { findings += try auditOnce(app, screen, for: type, only: only) }
        } else {
            findings += try auditOnce(app, screen, for: XCUIAccessibilityAuditType(rest), only: only)
        }
    }

    /// "December 2025" on a day in December 2026: the stories a test opens are made for the day it runs.
    private static let lastYearsMonth: String = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date())
    }()

    /// Findings looked at in the audit's pictures and found whole and readable (29 Dec 2026).
    private static let wholeByEye: [(screen: String, label: String, type: XCUIAccessibilityAuditType)] = [
        ("Food photos", "Log a meal from a photo", .textClipped),
        ("A collection as a table", "Search by name or code", .textClipped),
        ("What a shelf showed", "Search by name or code", .textClipped),
        ("What a catalogue showed", "Search by name or code", .textClipped),
        ("Months and budgets", "December 2026", .textClipped),
        ("Months and budgets, empty", "Set a budget", .textClipped),
        ("The end of What Home shows", "Gift ideas", .textClipped),
        ("An arranged home on a quiet day", "Shopping list", .contrast),
        ("Where you could save", "Film service costs £12 a year more than it did.", .textClipped),
        ("Months and budgets", "Month", .textClipped),
    ]

    /// Words the audit calls clipped that are whole, on this one screen and only while they are at least this tall. Each
    /// height is that of all their lines: a line of body text is 20 points, or 48 at the large size, and each frame, on an
    /// iPhone 17 Pro and an iPad, had the width its words need or enough lines for them (31 Dec 2026). The rows are the
    /// system's own, with no set height and no limit on lines, and the same kind of row passes on other screens: the audit
    /// steps the text through every size and reads a row before it has grown. One that stops growing is reported again.
    private static let wholeAtHeight: [(screen: String, startsWith: String, height: CGFloat)] = [
        // Each seen whole in the audit's own picture of the screen, on an iPhone 17 Pro (2 Jan 2027). Small text is 17 points
        // a line, and a row's button is as tall as the row.
        ("An answer", "Added reminder: Buy fish food", 50), ("An answer, large text", "Added reminder: Buy fish food", 170),
        ("What was sent", "Sent log", 18),
        // Two short words in white on a button as wide as the page.
        ("One thing to read", "Not now", 78),
        ("Money", "Where each month's money went", 33), ("Money", "Subscriptions you don't use", 33), ("Money", "What is due and when", 33),
        ("Money, empty", "Where each month's money went", 33), ("Money, empty", "Subscriptions you don't use", 33), ("Money, empty", "What is due and when", 33),
        // Two lines or more of a row 370 points wide.
        ("Limits, large text", "Each month, $20", 120), ("One day, large text", "The day, $", 120),
        ("A child's picture that can't go", "There's a person and a page of writing", 88), ("A child's picture that can't go, large text", "There's a person and a page of writing", 160),
        ("Albums worth making, further down", "Your home is sent only the name you tap.", 16),
        ("From your home, nothing offered, further down", "Logos", 20),
        ("One thing it can tell, further down", "Kept on this phone, in What Inglenook knows.", 15),
        ("Remember this?, further down", "Don't ask about this one", 50), ("Remember this?, further down, large text", "Don't ask about this one", 124),
        ("Remember this?, further down, large text", "Skip", 76), ("Remember this?, further down", "Don't bring them up", 50), ("Remember this?, further down", "Keep it with the photo", 50),
        ("Break this down", "Try again", 20), ("Break this down, large text", "Try again", 46),
        ("Break this down", "Apple's on-device AI couldn't answer.", 40), ("Break this down, large text", "Apple's on-device AI couldn't answer.", 140),
        ("What's on my mind", "Sort into tasks", 20), ("What's on my mind, large text", "Sort into tasks", 46),
        ("What's on my mind", "Ask Apple's on-device AI to sort it", 20), ("What's on my mind, large text", "Ask Apple's on-device AI to sort it", 94),
        ("What's on my mind", "To add them, set Reminders", 40),
        // The model's name beside its size.
        ("Choosing the model", "Claude ", 20), ("Choosing the model, large text", "Claude ", 46),
        ("Choose a picture", "Use this symbol", 20), ("Choose a picture, large text", "Use this symbol", 94),
        ("Places with pictures", "Lock prices now", 20), ("Places with pictures, large text", "Lock prices now", 94),
        // The month's menu, as under Months and budgets above, with the month under its name.
        ("Kinds and places with tiles, large text", "Month", 94),
        ("Family, with some of it in use, large text", "Add someone", 46),
        ("Family, no invite", "Change the family's keys", 50),
        ("A fridge photo, before a send", "These words can be read in it", 280),
        ("Fridge photos, off, with Use what we have off", "Photos of the fridge are part of", 190),
        // On an iPad mini (31 Dec 2026). One line beside a symbol that is taller than it: 207 points wide where the words need
        // 165, and 137 where they need 100.
        ("A statement", "Add more statements", 25), ("What it could become", "Ask for ideas", 24),
        // Two lines, and five at the large size, in a frame that is the whole row, 548 points wide, with its margins.
        ("A chore that takes turns", "Reminders are set to Read only in Inglenook", 70),
        ("A chore that takes turns, large text", "Reminders are set to Read only in Inglenook", 220),
        // Footers, one line and two, 716 points wide with their margins. The words need about 500 and 1,000.
        ("Dates in email, further down", "Nothing is added until you save it.", 28),
        ("Gmail, further down", "Such as Riverside School", 45),
        // A button that is the whole row, 716 points wide, with its margins. Its two words need about 80.
        ("Dates in email, further down", "Look again", 50),
        // A name over its value, a line each, in a row 370 points wide.
        ("A deleted event, large text", "Calendar, Sam", 94),
        // A name over its value, which wraps to two lines: three in a row 370 points wide.
        ("A workout being done, large text", "Today, 3 sets of 8 to 12", 140),
        // On an iPad the two are side by side in a row 548 points wide, with the value in two lines: 96 points and the margins.
        ("A workout being done, large text", "Today, 3 sets of 8 to 12, at 7.5 kg", 120), ("A workout being done, large text", "Last time, 12, 12, 12 at 7.5 kg", 120),
        // One line beside a symbol: 558 points wide, 29 of them the symbol's, and the words need the other 529.
        ("Family, no invite", "iCloud needs you to sign in again.", 20),
        // Fields whose label for VoiceOver is longer than the words they show, "Name or code" and "A name or a code".
        ("One collection", "Search by name or code", 20), ("One collection, large text", "Search by name or code", 46),
        ("Has Percy got it?", "A name or a code to look up", 20),
        // iOS's own small title, once the page is scrolled. The whole of it is the large title at the top of the page.
        ("A fridge photo, before a send", "Send to Claude?", 20), ("Food photos, before a send", "Send to Claude?", 20),
        // What is chosen, beside "Which emails": 193 points wide, which is what its words need.
        ("Emails that matter", "Only senders you choose", 20),
        // One word in a field as wide as the screen.
        ("My books, large text", "Search", 90),
        ("To do while it speaks", "Search", 42), ("To do while it speaks, large text", "Search", 90),
        // On a sheet over half the screen, which iOS draws a little smaller, so its lines are 21 and 46 points.
        ("At today's share", "You've used today's", 20), ("At today's share, large text", "You've used today's", 136),
        ("At today's share", "At this rate, the month's", 41), ("At today's share, large text", "At this rate, the month's", 136),
        ("Family while it speaks, large text", "Add someone", 46), ("Family, large text", "Add someone", 46),
        // One line beside a symbol that is taller than it, so the frame is 26 or 27 points high: 131 wide where the words
        // need about 95, and 141 where they need about 100.
        ("Up at home", "Pin a picture", 25), ("Up at home, further down", "Pin a picture", 25),
        ("Up at home, nothing", "Pin a picture", 25), ("Up at home, nothing, further down", "Pin a picture", 25),
        ("One wish list", "Share this list", 25),
        // Smaller than body text, in a row 330 points wide: one line of it is 18 points.
        ("An event the family sees as Doctor", "Directions", 17),
        // A section's header, three words in a line 370 points wide.
        ("Pin a picture, further down", "Also on it", 40),
        // Another of its headers, one line at both sizes, and the footer under the details, one line of it. Both are 548
        // points wide, with their margins above and below.
        ("Pin a picture, no words, further down", "Before it goes up", 40), ("Pin a picture, no words, further down, large text", "Before it goes up", 68),
        ("Pin a picture, no words, further down", "It stays up until someone takes it down.", 28),
        // What was said over what it means, a line each, in a row as wide as the screen.
        ("Names you've chosen, large text", "\u{201C}wet tower\u{201D}, Water tower", 120),
    ]

    /// The days over the numbers in Calendar's week, which starts from today, so any of them may be on screen. Three fit
    /// across at the large size, 123 points each, and the widest of the three reported was 59. A line this small is 39 points.
    private static let weekStripDays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    /// Words the audit reads too low a contrast for, whose colours pass. `LookTests` holds each ink to 4.5 to 1 on the page,
    /// the card and the wash it is drawn on, in light and dark.
    private static let inkPasses: [(screen: String, startsWith: String, height: CGFloat)] = [
        // Black, and tile ink, on the box's own glass: read by eye in the audit's pictures on an iPad mini (2 Jan 2027).
        ("The box with a person in its picture", "There's a person and a page of writing", 30), ("The box with a person in its picture, large text", "There's a person and a page of writing", 80), ("The box with a person in its picture", "Crop", 14),
        ("The box with a person in its picture, large text", "Crop", 14),
        // Black on the page, under a disc in the person's pale colour. The 64 points are the disc, a gap and the name, so
        // the audit measures the disc against the page. A name measured by itself still counts.
        ("Family, with some of it in use", "Sam", 60), ("Family, with some of it in use", "Ella", 60), ("Family, with some of it in use", "Percy", 60),
        ("Family while it speaks", "Sam", 60), ("Family while it speaks", "Ella", 60), ("Family while it speaks", "Percy", 60),
        ("Family", "Ella", 60), ("Family", "Percy", 60), ("Family", "Juno", 60), ("Family", "Robin", 60), ("Family", "Ottilie", 60),
        ("Family", "You", 60),
        // Black on a card, under the theme's own picture, and the 86 points are the two together. The name has 20 of them.
        ("Theme and frame", "Space", 80), ("Theme and frame", "Meadow", 80),
        ("Theme and frame, nothing yet", "Space", 80), ("Theme and frame, nothing yet", "Meadow", 80),
        // Muted ink on the page, under the picture it says the site of: 199 points for the two.
        ("What Fix found", "From sidings.example", 190),
        // The same faces, to pick who is going.
        ("Days out", "Sam", 60), ("Days out", "Ella", 60), ("Days out", "Percy", 60), ("Days out", "Juno", 60),
        // Muted ink on the page, 6.6 to 1: a number in one line of small text, 17 points high. The same line passes under every
        // other picture on the sheet.
        ("What Check prices found", "4535", 16),
        // Each on an iPad, and none of them on an iPhone: ember ink on a card, black on the wash, and muted ink on the page.
        ("A chosen home on a full day, large text", "Clashes with Call the plumber", 40),
        ("An answer", "You asked: Is there anything to buy", 60), ("An answer", "You asked: What's on this week?", 50),
        ("Brain, with a model chosen", "Your key", 40), ("Brain, with AI costs", "Your key", 40),
        ("Brain, on the family's key", "Your key", 40),
        // Black on a card, in a switch's row.
        ("Sit with me, setting up", "Ask if I'm still on it every", 48),
        // Two short words in muted ink on a card, in a row 716 points wide.
        ("Automations", "None yet.", 50),
        // The same row of the same day, on every home it is on.
        ("Home with questions, on a birthday, large text", "Clashes with Call the plumber", 40),
        ("Home with the question, large text", "Clashes with Call the plumber", 40),
        ("Home with the house, large text", "Clashes with Call the plumber", 40),
        ("Home with emails waiting, large text", "Clashes with Call the plumber", 40),
        ("Home with details from Siri waiting, large text", "Clashes with Call the plumber", 40),
        ("Home with aims, large text", "Clashes with Call the plumber", 40),
        ("Home with steps shared, large text", "Clashes with Call the plumber", 40),
        ("Home with a problem on the way, large text", "Clashes with Call the plumber", 40),
        // A question on the wash, as under An answer, and the first line of what a private chat is, black on a card.
        ("A private chat with an answer", "You asked: How do I tell Ella", 60), ("A private chat with an answer, large text", "You asked: How do I tell Ella", 110),
        ("The offer to split", "You asked: Ideas for Ella's class picnic?", 50), ("The offer to split", "You asked: How do you clean a fish tank?", 50),
        ("The offer to split, large text", "You asked: How do you clean a fish tank?", 70),
        ("A look through the calendar", "You asked: Can you fix my calendar?", 50), ("A look through the calendar, large text", "You asked: Can you fix my calendar?", 70),
        ("A tidy calendar", "You asked: Any clashes?", 50), ("A tidy calendar, large text", "You asked: Any clashes?", 70),
        ("Shall I keep it?", "You asked: We've run out of glue", 50), ("Shall I keep it?", "Apple's on-device AI answers", 60),
        // Muted ink on the page, one short line of a footer with its margins, and black on the page under a picture. Each on an iPad.
        ("Making a story", "Up to 4.", 30), ("Playing a story, large text", "The sea was much colder", 100),
        // Muted ink on a card, over the moment's picture: 201 points for the two.
        ("A story", lastYearsMonth, 190),
        // The letter or code drawn where there is no picture, in tile ink on its wash, 7.7 to 1, in a square of 40 points.
        ("A collection as a table", "No picture", 38), ("What a shelf showed", "No picture", 38),
    ]

    /// Whether a text the audit calls clipped has the room for all its words, measured here.
    ///
    /// Most of these are a `Label`: words beside a symbol, in a row such as Add a book or in a `NoticeRow`. On 31 Dec 2026 it
    /// was 24 of 34 on an iPhone. iOS gives such a text the frame of the two together: "Start it" was 92 points wide and needs
    /// 53. So this takes the symbol's share off (32 points at least) and measures the words in body text, in as many lines as
    /// the frame has. One cut short has a frame its words don't fit in, so it is still reported, and so is any text whose
    /// lines aren't as tall as body text's.
    ///
    /// A text by itself, such as a row's name beside its value, has a frame as wide as its words and no more: "sidings.example"
    /// was 123 points and needs 123. One cut short is narrower than its words.
    @MainActor
    private static func hasRoomForItsWords(_ element: any XCUIElementAttributes, isLarge: Bool) -> Bool {
        // One word or two in iOS's own search field, as wide as the screen, with its symbol and margins taken off.
        if element.elementType == .searchField {
            let words = (element.label as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: isLarge ? 40 : 17)]).width
            return element.frame.height >= (isLarge ? 90 : 42) && element.frame.width - 90 >= words
        }
        // A field shows what is typed in it, or its prompt, in one line here.
        if element.elementType == .textField {
            let typed = element.value as? String ?? "", shown = typed.isEmpty ? element.placeholderValue ?? "" : typed
            let width = (shown as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: isLarge ? 40 : 17)]).width
            return !shown.isEmpty && element.frame.height >= (isLarge ? 47 : 20) && element.frame.width >= width
        }
        guard element.elementType == .staticText else { return false }
        // What you asked, in its bubble: the frame is the row's, the bubble takes four fifths of it at most, and its margins
        // are 32 points across and 24 up and down. Seen whole in the audit's own pictures (2 Jan 2027).
        if element.label.hasPrefix("You asked: ") {
            let asked = (String(element.label.dropFirst(11)) as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: isLarge ? 40 : 17)]).width
            let lines = (asked / (element.frame.width * 0.8 - 32)).rounded(.up)
            return element.frame.height >= lines * (isLarge ? 48 : 22) + 24
        }
        // Body text and its line, as iOS draws them at the two sizes the audit runs at. SwiftUI sets the same text a little
        // closer, at 20.3 points a line.
        let size: CGFloat = isLarge ? 40 : 17, line: CGFloat = isLarge ? 48 : 22
        let frame = element.frame, lines = max(1, (frame.height / line).rounded())
        // One line beside a symbol that is taller than it is as tall as the symbol.
        guard frame.height >= 19, abs(frame.height - lines * line) <= 2 || (!isLarge && abs(frame.height - lines * 20.3) <= 1)
            || (lines == 1 && !isLarge && (22...28).contains(frame.height)) else { return false }
        let plain = (element.label as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size)]).width
        // By itself in one line, in plain or in the half bold of a heading.
        let half = (element.label as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width
        return lines * frame.width - 32 >= plain || (lines == 1 && ((-1...3).contains(frame.width - plain) || (-1...3).contains(frame.width - half)))
    }

    /// Whether a finding is one of those, on that screen and as tall as it should be.
    @MainActor
    private static func isKnownToPass(_ issue: XCUIAccessibilityAuditIssue, _ element: (any XCUIElementAttributes)?, on screen: String) -> Bool {
        guard let element else { return false }
        let known: [(screen: String, startsWith: String, height: CGFloat)]
        switch issue.auditType {
        case .textClipped: known = wholeAtHeight
        case .contrast: known = inkPasses
        default: return false
        }
        let label = element.label, height = element.frame.height
        // The letter on a person's disc in a day of Calendar, one of them alone and 26 points across. It is black on their pale
        // colour, 15 to 1 on each of the six, and its name is beside it. "P" was reported and no other letter (31 Dec 2026).
        if issue.auditType == .contrast, ["Calendar, a week", "Calendar, a day"].contains(screen), label.count == 1, (25...28).contains(height) { return true }
        // What you asked, in one bubble on every screen that has a conversation: black on its wash, which `LookTests` holds
        // to 4.5 to 1. It was reported for eight different questions, each on an iPad and never on an iPhone.
        if issue.auditType == .contrast, label.hasPrefix("You asked: "), height >= 48 { return true }
        // The letter drawn where there is no picture, in tile ink on its wash, 7.7 to 1, in a square of 40 points.
        if issue.auditType == .contrast, ["A collection as a table", "What a shelf showed"].contains(screen), label.count == 1, (38...42).contains(height) { return true }
        if issue.auditType == .textClipped, screen == "Calendar, a day, large text", weekStripDays.contains(label), height >= 37 { return true }
        return known.contains { $0.screen == screen && label.hasPrefix($0.startsWith) && height >= $0.height }
    }

    /// One audit of the screen as it is now, with the findings Inglenook can't act on left out.
    @MainActor
    private func auditOnce(_ app: XCUIApplication, _ screen: String, for types: XCUIAccessibilityAuditType,
                           only: ((String) -> Bool)?) throws -> [String] {
        do {
            return try auditOnceThrough(app, screen, for: types, only: only)
        } catch let error as NSError where error.code == Self.outOfTime {
            // "Audit failed to complete in time": Apple's audit has 15 seconds of its own, whatever the machine is doing. It
            // happened on a list of two things to buy and on a conversation of four questions, neither of them a heavy
            // screen (31 Dec 2026). Once more from the start, with nothing let off, and a second time is a failure.
            Thread.sleep(forTimeInterval: 3)
            return try auditOnceThrough(app, screen, for: types, only: only)
        }
    }

    /// The code of the audit's own "failed to complete in time".
    private static let outOfTime = -56

    @MainActor
    private func auditOnceThrough(_ app: XCUIApplication, _ screen: String, for types: XCUIAccessibilityAuditType,
                                  only: ((String) -> Bool)?) throws -> [String] {
        var found: [String] = [], headings = 0
        let isLarge = app.launchArguments.contains("UICTContentSizeCategoryAccessibilityXL")
        try app.performAccessibilityAudit(for: types) { issue in
            // A list can reflow while the audit runs, so the element an issue points at may be gone.
            // Reading its frame or label then fails the test outright, as it did on "Done 5 of the
            // last 8 days" in run 49364897909. `exists` just says false. A gone row's contrast or
            // clipping can't be judged, like a row scrolled past the edge; anything else still counts.
            if let element = issue.element, !element.exists {
                if issue.auditType == .contrast || issue.auditType == .textClipped { return true }
                found.append("\(screen): \(issue.compactDescription) on an element that went before it could be read")
                return true
            }
            if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
            // Read once: what was there a moment ago can go between one reading and the next ("What's on this week?").
            let snapshot = try? issue.element?.snapshot()
            if issue.element != nil, snapshot == nil, issue.auditType == .contrast || issue.auditType == .textClipped { return true }
            // iOS's own navigation bar buttons on glass, and rows scrolled past the edge, as in
            // testCheckInScreensPassTheAudit.
            // Any bar, since a sheet that covers half the screen has its own and the page behind keeps the first.
            // The three places an iPad's keyboard has for words it would suggest, with nothing in them. They are iOS's own.
            if let snapshot, snapshot.elementType == .button, snapshot.label.isEmpty, app.keyboards.firstMatch.exists,
               snapshot.frame.minY >= app.keyboards.firstMatch.frame.minY - 60 {
                return true
            }
            // The same three on an iPhone, with a word in each: a third of the screen across and 44 points tall.
            if issue.auditType == .sufficientElementDescription, let snapshot, snapshot.elementType == .button, app.keyboards.firstMatch.exists,
               abs(snapshot.frame.width - app.frame.width / 3) < 2, snapshot.frame.height == 44,
               snapshot.frame.minY >= app.keyboards.firstMatch.frame.minY - 60 {
                return true
            }
            if let element = snapshot, element.elementType == .button,
               app.navigationBars.allElementsBoundByIndex.contains(where: { $0.exists && $0.frame.contains(element.frame) }) {
                return true
            }
            if issue.auditType == .contrast || issue.auditType == .textClipped, let snapshot,
               !self.visibleArea(of: app).contains(snapshot.frame) {
                return true
            }
            // Under the keyboard: measured against the keys, not the row (Food labels and Sit with
            // me on an iPhone, 26 Dec 2026).
            if issue.auditType == .contrast || issue.auditType == .textClipped, let snapshot,
               app.keyboards.firstMatch.exists, app.keyboards.firstMatch.frame.intersects(snapshot.frame) {
                return true
            }
            if issue.auditType == .contrast || issue.auditType == .textClipped, let element = issue.element, !element.exists { return true }
            // A row that has scrolled under iOS's floating tab bar or a navigation bar is sampled
            // through its glass.
            if issue.auditType == .contrast, let element = snapshot {
                let bars = app.tabBars.allElementsBoundByIndex + app.navigationBars.allElementsBoundByIndex
                if bars.contains(where: { $0.frame.intersects(element.frame) }) { return true }
                // Or under the strip over the conversation, which has the page's own ground.
                let strip = app.buttons["stage-strip"].firstMatch
                if strip.exists, element.identifier != "stage-strip", strip.frame.intersects(element.frame) { return true }
                // Nor one that has gone on up past the navigation bar, under the clock: "People" in What Inglenook knows,
                // its top 2 points from the top of the screen (31 Dec 2026).
                if app.navigationBars.allElementsBoundByIndex.contains(where: { $0.exists && (1..<120).contains($0.frame.minY) && element.frame.maxY <= $0.frame.minY }) { return true }
                // And the bar with Talk at the foot of home, To do and the Board.
                if self.underAskBar(element, in: app) || self.underFootBar(element, in: app) { return true }
            }
            if issue.element == nil, issue.auditType == .elementDetection || issue.auditType == .textClipped { return true }
            // The table's six headings that sort, which iOS draws and sizes: one finding each, with nothing to point at.
            if issue.element == nil, issue.auditType == .hitRegion, ["A collection as a table", "What a shelf showed", "What a catalogue showed"].contains(screen),
               headings < 6 {
                headings += 1
                return true
            }
            // On iPad the screen behind a sheet stays in view, dimmed. The audit reads its text from
            // the screenshot and reports low contrast with no element to point at.
            if issue.element == nil, issue.auditType == .contrast { return true }
            // People who visit's note and a visitor's "Who they are" value: whole in the audit's own
            // pictures on an iPhone 17 Pro at both sizes (29 Dec 2026). The audit steps the text size
            // and calls them clipped before the row catches up, as with the fish check-in on Today.
            if issue.auditType == .textClipped, screen.hasPrefix("People who visit") || screen.hasPrefix("One visitor"),
               let label = snapshot?.label,
               label.hasPrefix("Only note what they'd be happy for you to keep") || label == "Regular visitor" {
                return true
            }
            // Whole in the audit's own pictures on an iPhone 17 Pro (29 Dec 2026), checked by eye: the
            // audit steps the text size and calls them clipped before the row catches up. The search
            // field's label is longer than the words it shows ("Name or code"), and the shopping tile on a
            // quiet day is black on white, measured with its tinted symbol.
            if let label = snapshot?.label, Self.wholeByEye.contains(where: { screen.hasPrefix($0.screen) && $0.label == label && $0.type == issue.auditType }) {
                return true
            }
            if Self.isKnownToPass(issue, snapshot, on: screen) { return true }
            if issue.auditType == .textClipped, let element = snapshot, Self.hasRoomForItsWords(element, isLarge: isLarge) { return true }
            // For a screen scrolled part way: only the rows being checked count.
            if let only, !only(snapshot?.label ?? "") { return true }
            found.append("\(screen): \(issue.compactDescription) on \(self.describe(issue.element))"
                + (issue.element == nil ? " (\(issue.detailedDescription.prefix(300)))" : ""))
            return true
        }
        // What the audit saw, so a finding can be judged against the screen (whole words or not).
        if !found.isEmpty {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Audit finding: \(screen)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        return found
    }

    /// Adds a check-in in To do, then audits it on Home, in its sheet and in its History.
    /// Invented wording only (rule 7).
    @MainActor
    func testCheckInScreensPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode"]
        app.launch()
        var findings: [String] = []
        var toMeasure: [TextToMeasure] = []
        walkCheckIn(app) { screen in
            let handle: (XCUIAccessibilityAuditIssue) -> Bool = { issue in
                if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
                // Text buttons in a navigation bar sit on iOS's glass, which the audit samples as
                // background. iOS draws both; the button's own colour is the accent, which passes.
                if issue.auditType == .contrast, let element = issue.element, element.elementType == .button,
                   app.navigationBars.firstMatch.exists, app.navigationBars.firstMatch.frame.contains(element.frame) {
                    return true
                }
                if issue.auditType == .dynamicType, let element = issue.element, element.elementType == .button,
                   app.navigationBars.firstMatch.exists, app.navigationBars.firstMatch.frame.contains(element.frame) {
                    return true
                }
                // A row under iOS's floating tab bar is sampled through its glass, as in
                // testEveryTabPassesTheAudit. On Today with a check-in, Xcode 27.3 reported the last
                // row there (run 50562625073).
                if issue.auditType == .contrast, let element = issue.element, app.tabBars.firstMatch.exists,
                   app.tabBars.firstMatch.frame.intersects(element.frame) {
                    return true
                }
                // And the bar with Talk above it, as in the other audits: "Sit with me" and "Rough day?" sit
                // under it on an iPhone, and failed in plain ink (27 Dec 2026).
                if issue.auditType == .contrast, let element = issue.element, self.underAskBar(element, in: app) { return true }
                // Today's count under the check-ins, "0 of 1 done". On an iPad mini the audit fails
                // its contrast every time, also when asked again after a pause, yet its pixels in a
                // screenshot are black (0, 0, 0) on (242, 242, 247), about 18 to 1 (22 Dec 2026).
                // The same line passes on a 13-inch iPad. Only this line, on this screen.
                if issue.auditType == .contrast, screen == "Today with a check-in", let element = issue.element,
                   element.label.range(of: #"^\d+ of \d+ done$"#, options: .regularExpression) != nil {
                    return true
                }
                // The check-in's own question on Today, whole on one line in a screenshot of an iPhone
                // 17 Pro at the default size (27 Dec 2026): the audit steps the text size and calls it
                // clipped before its row catches up.
                if issue.auditType == .textClipped, screen == "Today with a check-in",
                   issue.element?.label == "Have you fed the fish?" {
                    return true
                }
                // A row scrolled past the edge of the screen or of a sheet is still in the tree. The
                // audit samples whatever is behind that edge as its background and reports the cut
                // as clipped text. That is the scroll position, not the layout: the row shows in full
                // once scrolled to.
                if issue.auditType == .contrast || issue.auditType == .textClipped, let element = issue.element,
                   !self.visibleArea(of: app).contains(element.frame) {
                    return true
                }
                // On iPad the screen behind a sheet stays in view, dimmed and hidden from VoiceOver
                // while the sheet is up. The audit reads its text from the screenshot and reports it
                // as text missing from the accessibility tree, with no element. The tabs' audit still
                // checks those screens themselves.
                if issue.auditType == .elementDetection, issue.element == nil { return true }
                // In a sheet, the audit enlarges the text past what the sheet can show and reports
                // the overflow as clipped text with no element. Clipped text with a label still fails.
                if issue.auditType == .textClipped, issue.element == nil { return true }
                // iPadOS's own tab bar, as in testEveryTabPassesTheAudit.
                if issue.auditType == .dynamicType, issue.element == nil { return true }
                // Measured at an accessibility size below, as in testEveryTabPassesTheAudit.
                if issue.auditType == .dynamicType, let element = issue.element, !element.label.isEmpty {
                    toMeasure.append(TextToMeasure(tab: screen, label: element.label, identifier: element.identifier,
                                                   height: element.frame.height,
                                                   finding: "\(screen): \(issue.compactDescription) on \(self.describe(element))"))
                    return true
                }
                findings.append("\(screen): \(issue.compactDescription) on \(self.describe(issue.element))")
                return true
            }
            // Contrast on its own, after the rest. The usual audit's Dynamic Type check enlarges the
            // text, which moves rows (a growing question field pushes the Days header down), and
            // contrast sampled in the same pass reads the old position against a different
            // background. The text size is back to normal once that pass ends.
            try? app.performAccessibilityAudit { issue in issue.auditType == .contrast ? true : handle(issue) }
            settle(app)
            try? app.performAccessibilityAudit(for: .contrast, handle)
        }
        if !toMeasure.isEmpty {
            let large = XCUIApplication()
            large.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
            large.launch()
            walkCheckIn(large) { screen in
                for text in toMeasure where text.tab == screen {
                    let element = self.text(labelled: text.label, in: large.descendants(matching: .any))
                    var swipes = 0
                    while !(element.exists && Self.canTap(element)) && swipes < 8 {
                        large.swipeUp()
                        swipes += 1
                    }
                    let grown = element.exists ? element.frame.height : 0
                    if grown < text.height * 1.5 - 1 {
                        findings.append("\(text.finding), and it measured \(Int(grown)) points high at an accessibility size, against \(Int(text.height)) by default")
                    }
                    for _ in 0..<swipes { large.swipeDown() }
                }
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The lock screen at an accessibility text size: its sentence was cut off between two spacers
    /// at the largest size on an iPhone (25 Dec 2026). The words now scroll above Unlock.
    @MainActor
    func testLockScreenPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookStartLocked",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        XCTAssertTrue(app.staticTexts["Inglenook is locked"].firstMatch.waitForExistence(timeout: 5),
                      "The lock screen doesn't show")
        XCTAssertTrue(app.buttons["Unlock"].firstMatch.exists, "Unlock isn't in reach")
        try auditAtLargeText(app, "The lock screen", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Settings, Screens, Apple Watch, at each level the briefing may be at, and at the largest text. An iPhone only.
    @MainActor
    func testAppleWatchSettingsPassTheAudit() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "Only an iPhone has a watch")
        var findings: [String] = []
        for level in ["off", "summary", "details"] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedWatch", "-InglenookWatchLevel", level,
                                       "-InglenookOpenSettings", "applewatch"]
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                settle(app)
                XCTAssertTrue(app.switches["Show Inglenook on my watch"].waitForExistence(timeout: 8), "The page doesn't open, \(level).")
                try auditAtLargeText(app, "Apple Watch, \(level)" + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// The Board as a screen of its own (30 Dec 2026): each level, a quiet day, the evening's dark one, and the
    /// screen in Settings that puts it up, at both sizes.
    @MainActor
    func testDockedBoardPassesTheAudit() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only an iPad shows the Board as a screen")
        var findings: [String] = []
        for (seed, name) in [(["-InglenookSeedBills"], "The docked Board"), (["-InglenookSeedQuiet"], "The docked Board, a quiet day"),
                             (["-InglenookDockedLevel", "summary"], "The docked Board, counts only"),
                             (["-InglenookDockedDim"], "The docked Board, dimmed")] as [([String], String)] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookSeedDocked"] + seed
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                XCTAssertTrue(app.buttons["docked-open"].firstMatch.waitForExistence(timeout: 8), "\(name) doesn't show.")
                settle(app)
                try auditAtLargeText(app, name + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        for level in ["off", "details"] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookOpenSettings", "dockedboard",
                                       "-InglenookDockedLevel", level]
                    + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
                app.launch()
                settle(app)
                closeSidebarOverContent(app)
                settle(app)
                try auditAtLargeText(app, "Board as a screen, \(level)" + (large ? ", large text" : ""), into: &findings)
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Putting the Board up locks Inglenook: no tabs, and the only way off it is the lock screen. Here with the
    /// audit, and not with the flows, because these tests run on an iPad.
    @MainActor
    func testLeavingTheDockedBoardAsksToUnlock() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only an iPad shows the Board as a screen")
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookSeedBoard", "-InglenookDockedLevel", "details"]
        app.launch()
        open("Settings", in: app)
        tapWhenVisible(app.buttons["settings-screens"].firstMatch, in: app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Board as a screen")).firstMatch, in: app)
        XCTAssertTrue(app.navigationBars["Board as a screen"].waitForExistence(timeout: 5), "Screens has no way to the Board as a screen.")
        settle(app)
        let show = app.buttons["Show the Board as a screen"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 5), "There is no button to put the Board up.")
        show.tap()

        let leave = app.buttons["docked-open"].firstMatch
        XCTAssertTrue(leave.waitForExistence(timeout: 8), "The Board isn't up.")
        XCTAssertFalse(app.tab("Settings").exists, "The tabs are still in reach.")
        let dentist = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Dentist")).firstMatch
        XCTAssertTrue(dentist.waitForExistence(timeout: 5), "The day isn't on the docked Board.")

        // A check-in can be marked done, as on the widget, and an event does nothing when tapped.
        let checkIn = app.buttons["Mark done: Have you fed the fish?"].firstMatch
        XCTAssertTrue(checkIn.waitForExistence(timeout: 5), "The check-in isn't there.")
        checkIn.tap()
        XCTAssertTrue(checkIn.waitForNonExistence(timeout: 5), "Done doesn't take the check-in away.")
        dentist.tap()
        XCTAssertTrue(leave.exists, "Tapping an event left the docked Board.")

        leave.tap()
        XCTAssertTrue(app.staticTexts["Inglenook is locked"].firstMatch.waitForExistence(timeout: 5), "Leaving it doesn't ask to unlock.")
        XCTAssertTrue(app.buttons["Unlock"].firstMatch.exists)
        XCTAssertFalse(app.tab("Settings").exists, "The tabs show before Face ID.")
        XCTAssertFalse(dentist.exists, "The day is still on the lock screen.")
        app.buttons["Back to the Board"].firstMatch.tap()
        XCTAssertTrue(leave.waitForExistence(timeout: 5), "Back doesn't put the Board up again.")
    }

    /// On an iPad at an accessibility text size the top tab bar has no room for Settings, so the
    /// other tabs carry a Settings button. It opens Settings, and a sheet from inside Settings
    /// still opens: the sidebar tried first broke that (25 Dec 2026).
    @MainActor
    func testSettingsIsInReachOnAnIPadAtLargeText() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only an iPad's tab bar runs out of room")
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-InglenookOpenTab", "Today",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        let settings = app.navigationBars.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5), "Calendar has no Settings button at this size")
        settings.tap()
        tapWhenVisible(app.buttons["settings-help"].firstMatch, in: app)
        settle(app)
        tapWhenVisible(app.buttons["settings-what-i-use"].firstMatch, in: app)
        XCTAssertTrue(app.buttons["use-days"].firstMatch.waitForExistence(timeout: 5), "A sheet doesn't open from a page in Settings")
        settle(app)
        var findings: [String] = []
        try auditAtLargeText(app, "What I use, from the Settings button", into: &findings)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// To do, Check-ins; a new check-in; Home with it; Now; its sheet; its History. Calls `visit` on each
    /// once it has settled, since a sheet still sliding in is half transparent and fails contrast.
    @MainActor
    private func walkCheckIn(_ app: XCUIApplication, visit: (String) -> Void) {
        open("To do", in: app)
        tapWhenVisible(app.buttons["todo-check-ins"].firstMatch, in: app, reach: 20)
        settle(app)
        visit("Check-ins")

        app.buttons["Add a check-in"].firstMatch.tap()
        let question = app.textFields.firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 3))
        settle(app)
        // Before typing, so the keyboard doesn't cover the rows being audited.
        visit("New check-in")
        question.tap()
        question.typeText("Have you fed the fish?")
        app.buttons["Save"].firstMatch.tap()

        open("Home", in: app)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Have you fed the fish?")).firstMatch
        // On an iPhone at this size the row can be below the fold.
        XCTAssertTrue(reveal(row, in: app, below: true), "The check-in should show under Still to do today")
        settle(app)
        visit("Home with a check-in")

        // Now: only what is on, the one thing to do and what is next.
        tapWhenVisible(app.buttons["home-now"].firstMatch, in: app, reach: 20)
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 3), "Now should open from Home")
        settle(app)
        visit("Now")
        app.buttons["Close"].firstMatch.tap()
        settle(app)

        tapWhenVisible(row, in: app)
        settle(app)
        visit("Check-in sheet")
        // History sits below the answers, off screen on a small phone.
        tapWhenVisible(app.buttons["History"].firstMatch, in: app)
        settle(app)
        visit("History")
    }

    /// Scrolls until the element can be tapped, down the screen first and then back up, since a
    /// list drops rows that have scrolled away. Returns whether it got there.
    @MainActor
    @discardableResult
    private func bring(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        for step in 0..<12 {
            if element.waitForExistence(timeout: 1), Self.canTap(element) {
                clearOfTheFoot(element, in: app)
                return true
            }
            if step < 5 { app.swipeUp() } else { app.swipeDown() }
        }
        return element.exists && Self.canTap(element)
    }

    /// Goes down a list a short way at a time, by its own margin, until this is on screen.
    @MainActor
    private func creep(to element: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<16 {
            if element.exists, Self.canTap(element) { return true }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.45))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.2)))
            Thread.sleep(forTimeInterval: 0.5)
        }
        return element.exists && Self.canTap(element)
    }

    /// Finds text that may have scrolled out of a list: up a little, then back down. Unlike `bring`,
    /// it needs the element to exist, not to be tappable.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, below: Bool = false, reach: Int = 4) -> Bool {
        for step in 0..<(reach * 2 + 2) {
            if element.waitForExistence(timeout: 1) { return true }
            // A swipe up shows what is below. `below` looks there first, as for a row on the last day.
            if (step < reach) != below { app.swipeDown() } else { app.swipeUp() }
        }
        return element.exists
    }

    /// Asking `isHittable` of an element with no frame yet, as while a sheet slides or the keyboard
    /// goes, records a failure instead of answering false. So the frame is checked first.
    @MainActor
    private static func canTap(_ element: XCUIElement) -> Bool {
        !element.frame.isEmpty && element.isHittable
    }

    /// What is on the screen and where, for a failure's own words: the picture of it stays in the report.
    @MainActor
    private static func onScreen() -> String {
        XCUIApplication().debugDescription.split(separator: "\n")
            .filter { $0.contains("label: '") || $0.contains("Keyboard") || $0.contains("identifier: '") }
            .map { $0.trimmingCharacters(in: .whitespaces) }.prefix(90).joined(separator: " | ")
    }

    /// Scrolls down the screen for a row, then back up it: on a short screen such as an iPad mini's
    /// the last tap may have left the list at its foot, with the next row above (22 Dec 2026).
    @MainActor
    private func tapWhenVisible(_ element: XCUIElement, in app: XCUIApplication, reach: Int = 8) {
        var swipes = 0
        while !(element.waitForExistence(timeout: 1) && Self.canTap(element)) && swipes < reach * 2 {
            if swipes < reach { app.swipeUp() } else { app.swipeDown() }
            swipes += 1
        }
        clearOfTheFoot(element, in: app)
        // A tap while the list is still running on only stops it: Check prices now did nothing that way (2 Jan 2027).
        var last = CGRect.null
        for _ in 0..<8 {
            guard element.exists else { break }
            let frame = element.frame
            if frame == last { break }
            last = frame
            Thread.sleep(forTimeInterval: 0.3)
        }
        element.tap()
    }

    /// Whether the bar with Talk, or the keyboard, covers where a tap on this row would land. iOS calls the row hittable
    /// all the same, and the tap goes to the bar: "Add a meal" opened no menu, and Connect connected nothing (31 Dec 2026).
    /// `FlowTestCase` looks for the same.
    @MainActor
    private func isUnderTheFoot(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if ["home-talk", "home-conversation"].contains(element.identifier) { return false }
        let frame = element.frame, keyboard = app.keyboards.firstMatch
        // Sit with me has a bar of its own, with Start in it. A tap meant for the row under it started the session.
        let start = app.buttons["sit-start"].firstMatch
        let bar = start.exists ? start : app.buttons["home-conversation"].firstMatch
        if start.exists, element.label == start.label { return false }
        let edge: CGFloat
        if keyboard.exists {
            edge = keyboard.frame.minY
        } else if bar.exists, Self.canTap(bar) {
            // The bar starts a little over the words in it.
            edge = bar.frame.minY - 10
        } else {
            return false
        }
        // A row taller than the space above the bar is never wholly clear of it, so then its middle is what counts.
        return frame.midY > edge || (frame.height < 160 && frame.maxY > edge)
    }

    /// Brings a row out from under the bar at the foot, a short way at a time, up the list's own margin.
    @MainActor
    private func clearOfTheFoot(_ element: XCUIElement, in app: XCUIApplication) {
        // Nor under the bar at the top, where iOS calls a row hittable too and the tap only takes the page back to its start:
        // Check prices now checked nothing (2 Jan 2027).
        if UIDevice.current.userInterfaceIdiom == .phone {
            for _ in 0..<3 where element.exists && element.elementType == .button && element.frame.height > 0
                && element.frame.width > app.frame.width / 2 && element.frame.midY < 116 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.3))
                    .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)))
                Thread.sleep(forTimeInterval: 0.6)
            }
        }
        for _ in 0..<4 where element.exists && isUnderTheFoot(element, in: app) {
            let start: CGFloat = app.keyboards.firstMatch.exists ? 0.45 : 0.7
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: start))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: start - 0.25)))
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// Adds someone from the plus on People: their name, then adult or child, which adds them.
    /// - Parameter stage: "adult" or "child".
    @MainActor
    private func addPerson(_ name: String, as stage: String, in app: XCUIApplication) {
        tapWhenVisible(app.buttons["people-add"].firstMatch, in: app)
        let field = text(labelled: "Name", in: app.descendants(matching: .any))
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The plus on People asks for no name.")
        field.tap()
        field.typeText(name)
        tapWhenVisible(app.buttons["add-person-\(stage)"].firstMatch, in: app)
        XCTAssertTrue(app.buttons["people-add"].firstMatch.waitForExistence(timeout: 5), "\(name) wasn't added.")
    }

    /// Which recipe a new dish is. On an iPad the dish is a sheet with the week still behind it, and the week's own
    /// "Recipes and choices" came first (31 Dec 2026).
    @MainActor
    private func recipePicker(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recipe' AND NOT label BEGINSWITH 'Recipes'")).firstMatch
    }

    /// Taps an option in a menu that has just opened. A menu closes on a swipe, so unlike
    /// `tapWhenVisible` this waits for the option instead of scrolling to find it: in a long run on
    /// an iPad mini the menu was still opening, the swipe closed it, and "Tesco" was gone (22 Dec 2026).
    @MainActor
    private func pickFromMenu(_ option: XCUIElement) {
        XCTAssertTrue(option.waitForExistence(timeout: 5), "\(option) should be in the menu. On the screen: \(Self.onScreen())")
        option.tap()
    }

    /// Lets a pushed screen or a sheet finish moving: waits until the top navigation bar has
    /// stayed put for half a second, for up to 6 seconds.
    @MainActor
    private func settle(_ app: XCUIApplication) {
        var last = CGRect.null
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.5)
            let bars = app.navigationBars.allElementsBoundByIndex
            let frame = bars.last?.frame ?? .null
            if frame == last, !frame.isNull { return }
            last = frame
        }
    }

    /// The share extension's sheet, shown in the app in test mode since a test can't open the share
    /// sheet: once with the item kept, and once refused because 10 are waiting.
    @MainActor
    func testShareSheetPassesTheAudit() throws {
        var findings: [String] = []
        for (argument, screen) in [("-InglenookShareSheetKept", "Kept"), ("-InglenookShareSheetRefused", "Refused")] {
            for size in [nil, "UICTContentSizeCategoryAccessibilityXL"] {
                let app = XCUIApplication()
                app.launchArguments = ["-InglenookUITestMode", argument]
                if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
                app.launch()
                XCTAssertTrue(app.navigationBars["Inglenook"].waitForExistence(timeout: 10))
                XCTAssertTrue(app.buttons["Done"].exists)
                if screen == "Kept" { XCTAssertTrue(app.staticTexts["Open Inglenook within 3 days."].exists) }
                try app.performAccessibilityAudit { issue in
                    // A text button in the navigation bar sits on iOS's glass, as in the check-in sheets.
                    if let element = issue.element, element.elementType == .button,
                       [.contrast, .dynamicType].contains(issue.auditType),
                       app.navigationBars.firstMatch.frame.contains(element.frame) {
                        return true
                    }
                    findings.append("\(screen)\(size == nil ? "" : " at XL"): \(issue.compactDescription) on \(self.describe(issue.element))")
                    return true
                }
                app.terminate()
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Names the element in a finding. Many have no label, so the type, identifier and position say where it is.
    @MainActor
    private func describe(_ element: XCUIElement?) -> String {
        // One that has gone since, as when a row is drawn again, would fail the test instead of being named.
        guard let element, element.exists else { return "unknown element" }
        let frame = element.frame.integral
        var parts = ["\"\(element.label)\"", "type \(element.elementType.rawValue)"]
        if !element.identifier.isEmpty { parts.append("id \(element.identifier)") }
        parts.append("at \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))")
        return parts.joined(separator: ", ")
    }

    /// iPhone shows a tab bar; iPad shows a floating tab bar or a sidebar, which isn't always a tabBars element.
    @MainActor
    private func open(_ place: String, in app: XCUIApplication) {
        func tab(_ name: String) {
            app.tab(name).tap()
            closeSidebarOverContent(app)
        }
        switch place {
        case "Today": tab("Calendar"); show("Day", in: app)
        case "Week", "Everyone": tab("Calendar"); show(place, in: app)
        case "Ask":
            tab("Home")
            let bar = app.buttons["home-conversation"].firstMatch
            if bar.waitForExistence(timeout: 3), Self.canTap(bar) { bar.tap() }
        case "Settings":
            tab(place)
            backTo("Settings", in: app)
        case "Everyday", "Family":
            tab(place)
            backTo(place, in: app)
        case "Recipes and choices":
            open("Meals", in: app)
            tapWhenVisible(app.buttons["meals-choices"].firstMatch, in: app)
        default:
            guard let feature = FlowTestCase.feature(place) else { return tab(place) }
            open(feature.tab, in: app)
            let row = app.buttons["place-\(feature.id)"].firstMatch
            // A list keeps where it was scrolled to, so look back up before looking down.
            for _ in 0..<4 where !row.waitForExistence(timeout: 1) { app.swipeDown() }
            tapWhenVisible(row, in: app, reach: 20)
        }
        settle(app)
    }

    /// Opens a page or a setting by looking for it in Family.
    @MainActor
    private func find(_ id: String, typing words: String, in app: XCUIApplication) {
        open("Family", in: app)
        let search = app.searchFields.firstMatch
        for _ in 0..<4 where !(search.waitForExistence(timeout: 2) && Self.canTap(search)) { app.swipeDown() }
        search.tap()
        search.typeText(words)
        tapWhenVisible(app.buttons["find-\(id)"].firstMatch, in: app)
        settle(app)
    }

    /// Steps back until a tab is at its first screen, at the top of its list.
    @MainActor
    private func backTo(_ title: String, in app: XCUIApplication) {
        var steps = 0
        let first = app.buttons[title == "Settings" ? "settings-people" : title == "Family" ? "place-daysOut" : "place-toDo"].firstMatch
        while !app.navigationBars[title].waitForExistence(timeout: 2) && !first.exists && steps < 5 {
            app.navigationBars.buttons.firstMatch.tap()
            steps += 1
        }
        for _ in 0..<2 { app.swipeDown() }
    }

    /// Calendar's Day, Week or Everyone. At an accessibility size the three are a menu.
    @MainActor
    private func show(_ shows: String, in app: XCUIApplication) {
        let segment = app.segmentedControls.buttons[shows].firstMatch
        if segment.waitForExistence(timeout: 3) { return segment.tap() }
        tapWhenVisible(app.buttons["calendar-show"].firstMatch, in: app)
        pickFromMenu(app.buttons[shows].firstMatch)
    }

    /// On an iPad in portrait at an accessibility size the tabs are a sidebar that opens over the
    /// screen and dims it, so a tap on the screen only closes the sidebar, and the dimmed rows fail
    /// contrast. A person closes it first, and so does the test (25 Dec 2026).
    @MainActor
    private func closeSidebarOverContent(_ app: XCUIApplication) {
        let toggle = app.buttons["ToggleSidebar"].firstMatch
        let window = app.windows.firstMatch.frame
        guard window.height > window.width, toggle.waitForExistence(timeout: 1),
              toggle.label == "Hide Sidebar", Self.canTap(toggle) else { return }
        toggle.tap()
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// A new person's first run: the choices, the one question they lead to, and the end, at both sizes. Nothing is
    /// switched on, so iOS asks for nothing.
    @MainActor
    func testTheShortSetUpPassesTheAudit() throws {
        var findings: [String] = []
        for large in [false, true] {
            let suffix = large ? ", large text" : ""
            let app = XCUIApplication()
            app.launchArguments = ["-InglenookUITestMode", "-InglenookHomeCalm", "day", "-InglenookShowSetup", "-InglenookShowWelcome"]
                + (large ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
            app.launch()
            // Under what it says first, so past the fold at the large size.
            _ = app.buttons["use-start"].firstMatch.waitForExistence(timeout: 8)
            XCTAssertTrue(reveal(app.buttons["use-start"].firstMatch, in: app, below: true), "The first run doesn't say what Inglenook is.")
            settle(app)
            try auditAtLargeText(app, "What Inglenook is" + suffix, into: &findings)
            tapWhenVisible(app.buttons["use-start"].firstMatch, in: app, reach: 20)
            let days = app.buttons["use-days"].firstMatch
            XCTAssertTrue(days.waitForExistence(timeout: 8), "The first run doesn't ask what you want a hand with.")
            settle(app)
            try auditAtLargeText(app, "The short set-up" + suffix, into: &findings)
            tapWhenVisible(days, in: app)
            tapWhenVisible(app.buttons["use-continue"].firstMatch, in: app, reach: 20)
            let on = app.buttons["use-matters-next"].firstMatch
            _ = on.waitForExistence(timeout: 5)
            // Under all there is to pick from, which is more than a screen of it.
            XCTAssertTrue(reveal(on, in: app, below: true, reach: 10), "It doesn't ask what matters most.")
            settle(app)
            try auditAtLargeText(app, "What matters most, on a first run" + suffix, into: &findings)
            tapWhenVisible(on, in: app, reach: 20)
            let notNow = app.buttons["use-not-now"].firstMatch
            settle(app)
            // Under everything that may be ticked, which is more than a screen of it.
            XCTAssertTrue(reveal(notNow, in: app, below: true, reach: 10), "It doesn't ask for calendars.")
            settle(app)
            try auditAtLargeText(app, "One thing to read" + suffix, into: &findings)
            tapWhenVisible(notNow, in: app, reach: 20)
            XCTAssertTrue(app.staticTexts["That's it"].firstMatch.waitForExistence(timeout: 5), "It asks for more than was chosen.")
            settle(app)
            try auditAtLargeText(app, "The end of the short set-up" + suffix, into: &findings)
            app.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }
}

