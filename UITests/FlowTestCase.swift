import XCTest

/// What the flow tests share: launching the app in test mode, keeping screenshots, and the steps
/// most flows repeat, such as turning a source on or adding an event by hand.
///
/// The app starts unlocked with a throwaway key, a fresh vault and no disk writes, so every source
/// starts off. Events and reminders go into the simulator's own Calendar and Reminders, and each
/// flow deletes what it added. Names are invented (AGENTS.md rule 7).
class FlowTestCase: XCTestCase {
    /// What stands in for Apple's on-device model, so a flow runs the same on any simulator.
    enum Brain: String {
        /// As on a phone that can't run the model: Ask shows Quick add.
        case none
        /// Answers from the script the flow passes in. See `UITestBrain` in the app.
        case scripted
    }

    private(set) var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    /// What was on screen goes in the log, for someone who can't open the report.
    override func record(_ issue: XCTIssue) {
        ScreenInWords.log(after: issue)
        super.record(issue)
    }

    // MARK: Launching

    /// - Parameters:
    ///   - script: words to look for in a question, each with the reply the brain gives:
    ///     the same JSON shape a real brain returns. `{{id:Title}}` becomes that item's id from the
    ///     context the brain was shown.
    ///   - files: what the app opens in place of a system picker, by name, in base 64.
    ///   - resetting: permissions iOS forgets first, so it asks again whatever an earlier run said.
    @MainActor
    func launch(brain: Brain = .none, script: [String: [String: Any]] = [:], arguments: [String] = [], files: [String: String] = [:],
                resetting: [XCUIProtectedResource] = []) throws {
        app = XCUIApplication()
        for resource in resetting { app.resetAuthorizationStatus(for: resource) }
        // Undo is offered for a few seconds, which is less than a busy Mac can take to look for it once.
        app.launchArguments = ["-InglenookUITestMode"] + arguments + ["-InglenookUndoFor", "20"]
        // A text size for a flow's pictures, such as "UICTContentSizeCategoryAccessibilityXXXL",
        // passed to xcodebuild as TEST_RUNNER_INGLENOOK_TEXT_SIZE. The simulator's own setting
        // doesn't reach a run on a simulator picked by name when two share it (28 Dec 2026).
        if let size = ProcessInfo.processInfo.environment["INGLENOOK_TEXT_SIZE"], !size.isEmpty {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        // "dark" for a flow's pictures, passed as TEST_RUNNER_INGLENOOK_APPEARANCE for the same
        // reason, and put back to light when the test ends.
        if ProcessInfo.processInfo.environment["INGLENOOK_APPEARANCE"] == "dark" {
            XCUIDevice.shared.appearance = .dark
            addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        }
        // The app and the test must agree on what day it is, where CI has chosen a time zone.
        if let zone = ProcessInfo.processInfo.environment["TZ"] { app.launchEnvironment["TZ"] = zone }
        app.launchEnvironment["InglenookUITestBrain"] = brain.rawValue
        for (name, file) in files { app.launchEnvironment[name] = file }
        if !script.isEmpty {
            let replies = try script.mapValues { reply in
                String(decoding: try JSONSerialization.data(withJSONObject: reply), as: UTF8.self)
            }
            app.launchEnvironment["InglenookUITestBrainScript"] =
                String(decoding: try JSONSerialization.data(withJSONObject: replies), as: UTF8.self)
        }
        app.launch()
    }

    /// Says something to the app by name alone, with nothing in it, such as that it is time for money to lock.
    func tellApp(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }

    /// Keeps a picture of the screen in the test report, whether the test passes or fails.
    @MainActor
    func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A title no earlier run left behind.
    func unique(_ words: String) -> String {
        "\(words) \(Int.random(in: 1000...9999))"
    }

    /// Runs Apple's accessibility audit on the screen as it is, and fails on any finding whose element's
    /// label contains one of `words`. The rest of each screen has its own audit in AccessibilityAuditTests;
    /// Dynamic Type is measured there at an accessibility size, so it is left out here.
    @MainActor
    func auditElements(labelled words: [String], on screen: String, contrastMeasuredOn measured: [String] = [],
                       file: StaticString = #filePath, line: UInt = #line) throws {
        var findings: [String] = []
        let tabBar = app.tabBars.firstMatch
        let navigationBar = app.navigationBars.firstMatch
        // The scroll edge fades the list for about 80 points above the floating tab bar (seen on an
        // iPhone 17 Pro: a black title 50 points above it failed).
        let tabGlass = tabBar.exists ? tabBar.frame.insetBy(dx: 0, dy: -80) : .null
        let topBar = navigationBar.exists ? navigationBar.frame : .null
        // Contrast is judged only on what is wholly between the bars, clear of both.
        let window = app.windows.firstMatch.frame
        // Calendar's Day, Week and Everyone stands on its own ground under the bar, with 8 points below it, and what
        // has scrolled under that can't be seen. One behind a sheet covers nothing in the sheet.
        let picker = app.descendants(matching: .any)["calendar-show"].firstMatch
        let pickerFoot = picker.exists && picker.isHittable ? picker.frame.maxY + 8 : window.minY
        let top = max(topBar.isNull ? window.minY : topBar.maxY, pickerFoot)
        let bottom = tabGlass.isNull ? window.maxY : tabGlass.minY
        let clear = CGRect(x: window.minX, y: top, width: window.width, height: max(0, bottom - top))
        // The box you type in floats over the conversation, taller than the edge above, and has an audit of its own.
        // Not one behind a sheet, which covers nothing in the sheet.
        let send = app.buttons["ask-send"].firstMatch
        let box = send.exists && send.isHittable ? app.otherElements["ask-box"].firstMatch.frame.insetBy(dx: 0, dy: -8) : .null
        let judge: (XCUIAccessibilityAuditIssue) -> Bool = { issue in
            // A row that went as the list settled can't be read, and asking for its place fails the test.
            guard let element = issue.element, element.exists else { return true }
            // Sampled through a bar's glass or the scroll edge's blur: where the list is scrolled,
            // not the row's colours.
            if issue.auditType == .contrast, !clear.contains(element.frame) || element.frame.intersects(box) { return true }
            // Text whose colour was measured by hand, which the audit misjudges when it runs to
            // several lines.
            if issue.auditType == .contrast, measured.contains(where: { element.label.hasPrefix($0) }) { return true }
            // The audit steps the text through every size and can read it before it has grown, so its words are measured.
            if issue.auditType == .textClipped, element.elementType == .staticText, Self.holdsItsWords(element) { return true }
            if words.contains(where: { element.label.contains($0) }) {
                findings.append("\(issue.compactDescription) on \(element.label) at \(element.frame)")
            }
            return true
        }
        // Colours first and apart. Dynamic Type enlarges the text to look at it, which moves the rows, and a colour
        // read in the same pass is read against what was there before.
        try app.performAccessibilityAudit(for: .contrast, judge)
        try app.performAccessibilityAudit(for: XCUIAccessibilityAuditType.all.subtracting([.contrast, .dynamicType]), judge)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings on \(screen):\n" + findings.joined(separator: "\n"),
                      file: file, line: line)
    }

    /// Whether a text's frame is tall enough for all its words in body text, at the usual size, wrapped to its width.
    @MainActor
    private static func holdsItsWords(_ element: XCUIElement) -> Bool {
        let frame = element.frame
        let needs = (element.label as NSString).boundingRect(with: CGSize(width: frame.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
                                                             attributes: [.font: UIFont.systemFont(ofSize: 17)], context: nil)
        return frame.height + 2 >= needs.height
    }

    // MARK: Finding and tapping

    /// The features in Everyday and in Family, by name, with the end of each tile's identifier.
    static let everydayPlaces = ["To do": "toDo", "Shopping list": "shopping", "Meals": "meals", "Recipes": "recipes", "The house": "house",
                                 "Bills and renewals": "bills", "Money": "money", "Tidy up": "tidyUp", "Home workouts": "workouts",
                                 "Health plan": "healthPlan", "Steps and standing": "steps", "Food tracking": "food"]
    static let familyPlaces = ["Days out": "daysOut", "Things to make": "crafts", "Chore stars": "stars", "Family aims": "aims", "Memories": "stories",
                               "Bedtime stories": "storyFriends", "Gift ideas": "gifts", "Collections": "collections",
                               "Firsts and questions": "firsts", "My books": "books"]

    /// The tab a feature is on, and the end of its identifier. Nil for anything else.
    static func feature(_ name: String) -> (tab: String, id: String)? {
        everydayPlaces[name].map { ("Everyday", $0) } ?? familyPlaces[name].map { ("Family", $0) }
    }

    /// Goes to a place by name, the way a person does: one of the five tabs, a feature, You, the conversation
    /// ("Ask"), or one of Calendar's three: the day ("Today"), the week ("Week") and everyone ("Everyone").
    @MainActor
    func open(_ place: String, file: StaticString = #filePath, line: UInt = #line) {
        switch place {
        case "Today": openCalendar("Day", file: file, line: line)
        case "Week", "Everyone": openCalendar(place, file: file, line: line)
        case "Ask": openConversation(file: file, line: line)
        case "You": openYou(file: file, line: line)
        default:
            guard let feature = Self.feature(place) else { return openTab(place, file: file, line: line) }
            openFront(feature.tab, file: file, line: line)
            reach(app.buttons["place-\(feature.id)"].firstMatch, file: file, line: line)
        }
    }

    /// Calendar, on Day, Week or Everyone. At the largest text sizes the three are a menu.
    @MainActor
    func openCalendar(_ shows: String, file: StaticString = #filePath, line: UInt = #line) {
        openTab("Calendar", file: file, line: line)
        // Week names, from Calendar's menu, opens over it.
        if app.navigationBars["Week names"].exists { goBack() }
        let segment = app.segmentedControls.buttons[shows].firstMatch
        if segment.waitForExistence(timeout: 5) {
            if !segment.isSelected {
                segment.tap()
                Thread.sleep(forTimeInterval: 0.5)
            }
            XCTAssertTrue(segment.isSelected, "Calendar doesn't show \(shows).", file: file, line: line)
            return
        }
        let menu = app.buttons["calendar-show"].firstMatch
        XCTAssertTrue(menu.exists, "Calendar has no Day, Week and Everyone.", file: file, line: line)
        menu.tap()
        app.buttons[shows].firstMatch.tap()
    }

    /// The conversation on Home. On an iPhone the bar opens it; on an iPad it is beside the day already.
    @MainActor
    func openConversation(file: StaticString = #filePath, line: UInt = #line) {
        openTab("Home", file: file, line: line)
        let bar = app.buttons["home-conversation"].firstMatch
        guard bar.waitForExistence(timeout: 3), bar.isHittable else { return }
        bar.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "The conversation didn't open.", file: file, line: line)
    }

    /// You, from the face at the top right of Home.
    @MainActor
    func openYou(file: StaticString = #filePath, line: UInt = #line) {
        if app.descendants(matching: .any)["you-header"].firstMatch.exists { return }
        openTab("Home", file: file, line: line)
        reach(app.buttons["home-face"].firstMatch, file: file, line: line)
        XCTAssertTrue(app.buttons["you-lock"].firstMatch.waitForExistence(timeout: 5), "Your face doesn't open You.", file: file, line: line)
    }

    /// Family at its first screen: back from whatever was pushed on it, with no search open.
    @MainActor
    func openFamily(file: StaticString = #filePath, line: UInt = #line) { openFront("Family", file: file, line: line) }

    /// Everyday or Family, the same way.
    @MainActor
    func openFront(_ tab: String, file: StaticString = #filePath, line: UInt = #line) {
        openTab(tab, file: file, line: line)
        let first = app.buttons[tab == "Family" ? "place-daysOut" : "place-toDo"].firstMatch
        var steps = 0
        while !app.navigationBars[tab].waitForExistence(timeout: 2) && steps < 5 {
            goBack()
            steps += 1
        }
        // The rows are only there while nothing is typed.
        let search = app.searchFields.firstMatch, cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close"])).firstMatch
        if !first.waitForExistence(timeout: 2) {
            if cancel.exists { cancel.tap() } else if search.exists { search.buttons.firstMatch.tap() }
        }
        XCTAssertTrue(findAbove(first, swipes: 4), "\(tab) doesn't show its first feature.", file: file, line: line)
    }

    /// Opens any page or setting by looking for it in Family, which finds every one of them.
    /// - Parameter id: the setting's name in `SettingsPlace`, such as "briefing".
    @MainActor
    func openPage(_ id: String, typing words: String, file: StaticString = #filePath, line: UInt = #line) {
        openFamily(file: file, line: line)
        type(words, into: app.searchFields.firstMatch, file: file, line: line)
        let found = app.buttons["find-\(id)"].firstMatch
        XCTAssertTrue(find(found), "Looking for \(words) in Family doesn't find it.", file: file, line: line)
        found.tap()
        XCTAssertTrue(app.navigationBars["Family"].waitForNonExistence(timeout: 5), "\(words) didn't open.", file: file, line: line)
    }

    /// iPhone shows a tab bar; iPad shows a floating tab bar or a sidebar, which isn't always a tabBars element.
    @MainActor
    func openTab(_ tab: String, file: StaticString = #filePath, line: UInt = #line) {
        // You is over the tabs.
        if app.descendants(matching: .any)["you-header"].firstMatch.exists { app.buttons["way-out"].firstMatch.tap() }
        hideKeyboard()
        let button = app.tab(tab)
        // Without the check, a tap that missed would leave the flow checking the wrong screen. On a
        // busy runner the first tap can be lost, so a second one is allowed.
        let selected = NSPredicate(format: "isSelected == true")
        func opened(within seconds: TimeInterval) -> Bool {
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: selected, object: button)], timeout: seconds) == .completed
        }
        button.tap()
        if opened(within: 5) { return }
        button.tap()
        XCTAssertTrue(opened(within: 10), "The \(tab) tab did not open.", file: file, line: line)
    }

    /// The keyboard covers the tab bar. Dragging the list down puts it away, as a person would. After Send it goes by
    /// itself, a moment later on a busy Mac, and a drag then would carry the new answer off the foot of the screen.
    @MainActor
    func hideKeyboard() {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists, !keyboard.waitForNonExistence(timeout: 3) else { return }
        // Down the list's left margin: a drag that starts on a text field in a row moves nothing.
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.25))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.98))
        top.press(forDuration: 0.1, thenDragTo: bottom)
    }

    /// Pulls a sheet that opens over half the screen up to its full height, by its title, as a person does. A swipe in the
    /// middle of the screen starts above such a sheet and moves nothing in it. One that is tall already is left alone.
    @MainActor
    func openFully(_ title: String) {
        let bar = app.navigationBars[title].firstMatch
        guard bar.exists, bar.frame.minY > app.frame.height * 0.25 else { return }
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)))
    }

    /// Swipes a row left until its action shows. The countdown on an event's row changes each minute, and
    /// a row redrawn as it is swiped closes again: seen on 26 Dec 2026, as 14 minutes became 13.
    @MainActor
    func swipe(_ row: XCUIElement, toShow action: String) {
        for _ in 0..<3 {
            row.swipeLeft()
            if app.buttons[action].firstMatch.waitForExistence(timeout: 2) { return }
        }
    }

    @MainActor
    func button(startingWith words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    @MainActor
    func text(containing words: String) -> XCUIElement {
        // Words on screen aren't always a static text: a row whose title is the whole of a button
        // is only a button, and a notice with its symbol is one element of another kind. The
        // button must start with the words, so "Mark ... as done" beside a title is never taken.
        let wordsOnScreen = NSPredicate(
            format: "(elementType != %d AND label CONTAINS %@) OR (elementType == %d AND label BEGINSWITH %@)",
            XCUIElement.ElementType.button.rawValue, words, XCUIElement.ElementType.button.rawValue, words)
        let plain = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
        return plain.exists ? plain : app.descendants(matching: .any).matching(wordsOnScreen).firstMatch
    }

    /// An event's row in Calendar, on Home or under an answer: its time, then its title. A row
    /// Inglenook may change is a button, since a tap opens it; any other row is text.
    @MainActor
    func eventRow(_ title: String) -> XCUIElement {
        // The title is the field after the time ("15:00 to 16:00, Piano, Robin, ..."), with
        // "Tomorrow" first on tomorrow's, and the day first under an answer ("Saturday, December 26,
        // 10:00 PM to ...", or "Saturday 26 December" in the UK). Not the clash line, which names the same events, and
        // not another row whose clash list ("Clashes with Football, Piano and Swim") names it.
        let title = NSRegularExpression.escapedPattern(for: title)
        return app.descendants(matching: .any).matching(NSPredicate(
            format: "(elementType == %lu OR elementType == %lu) AND label MATCHES %@ AND NOT label CONTAINS ' overlaps '",
            XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.staticText.rawValue,
            "(?s)^(Tomorrow, |[A-Za-z]+day,? [^,]*, )?[^,]*, \(title)(,.*)?$")).firstMatch
    }

    /// Shows a day in the week strip over Calendar's day: 0 is today, 1 tomorrow, up to 6. It lists one day at a
    /// time, so an event on a later day is found after its day is tapped.
    @MainActor
    func showDay(_ daysFromNow: Int, file: StaticString = #filePath, line: UInt = #line) {
        let day = app.buttons["day-\(daysFromNow)"].firstMatch
        // The strip is Monday to Sunday, so late in a week the day may be in the one after, a swipe away.
        let today = app.buttons["day-0"].firstMatch
        if findAbove(today, swipes: 4), !day.exists, daysFromNow > 0 { showWeekAfter(from: today) }
        XCTAssertTrue(findAbove(day, swipes: 4), "The week strip has no day \(daysFromNow) from now.", file: file, line: line)
        day.tap()
    }

    /// Swipes the week strip on a week, as a finger goes: across the strip and not along one day, which late in the week is
    /// at the screen's edge.
    @MainActor
    func showWeekAfter(from day: XCUIElement) {
        let height = day.frame.midY / app.frame.height
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: height))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: height)))
    }

    /// Where a page's own bar ends, on an iPhone. A row with its middle above this gives its tap to the bar.
    private static let topBar: CGFloat = 116

    /// A row the scroll carried under the bar at the top.
    @MainActor
    private func isUnderTheTop(_ element: XCUIElement) -> Bool {
        guard element.elementType == .button else { return false }
        let frame = element.frame
        return frame.height > 0 && frame.width > app.frame.width / 2 && frame.midY < Self.topBar
    }

    /// A row the keyboard, the bar with the conversation or the tab bar covers.
    @MainActor
    private func isUnderTheFoot(_ element: XCUIElement) -> Bool {
        let frame = element.frame
        guard frame.height > 0, frame.minY < app.frame.height else { return false }
        let foot = app.buttons["home-conversation"].firstMatch, bar = app.tabBars.firstMatch
        let edge: CGFloat
        if app.keyboards.firstMatch.exists {
            edge = app.keyboards.firstMatch.frame.minY
        } else if foot.exists, foot.isHittable {
            edge = foot.frame.minY
        } else if bar.exists, bar.isHittable {
            edge = bar.frame.minY
        } else {
            return false
        }
        return frame.maxY > edge
    }

    /// How far a row has to go to be in the middle of the screen, when it is just past either end: above zero is down the
    /// screen. Nil for one that is on show, or so far off that a whole swipe is right.
    @MainActor
    private func distanceToReach(_ element: XCUIElement) -> CGFloat? {
        let frame = element.frame, height = app.frame.height
        guard frame.height > 0 else { return nil }
        let isAbove = isUnderTheTop(element) || frame.maxY < height * 0.15 || (frame.midY < Self.topBar && !element.isHittable)
        guard isAbove || isUnderTheFoot(element) || frame.minY >= height else { return nil }
        let distance = frame.midY - height * 0.45
        return abs(distance) < height * 1.3 ? distance : nil
    }

    /// Moves the list that far, or as far as one drag goes, up or down its left margin. A whole swipe carries a row that
    /// is nearly in reach past the other end, and the next one brings it back to where it was.
    @MainActor
    private func drag(by distance: CGFloat) {
        let height = app.frame.height, isTyping = app.keyboards.firstMatch.exists
        let share = min(abs(distance) / height, isTyping ? 0.25 : 0.45)
        let start: CGFloat = distance > 0 ? (isTyping ? 0.5 : 0.72) : 0.3
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: start))
        from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: distance > 0 ? start - share : start + share)))
    }

    /// Asking XCTest whether a row with no place on screen can be tapped can fail the test ("Activation point invalid"),
    /// as with a row a list has made ahead of the scroll. So its place is looked at first. One taller than the screen
    /// counts while it covers the middle, with its own middle off it.
    @MainActor
    private func hasPlaceOnScreen(_ element: XCUIElement) -> Bool {
        let frame = element.frame, screen = app.frame
        guard frame.width > 0, frame.height > 0, screen.intersects(frame) else { return false }
        return (frame.midY < screen.maxY || frame.minY < screen.midY) && (frame.midY > screen.minY || frame.maxY > screen.midY)
    }

    /// Waits for a row, looking down the list if it is below the fold or behind the floating tab bar,
    /// where a tap or swipe would land on the bar instead.
    @MainActor
    func find(_ element: XCUIElement, swipes: Int = 5) -> Bool {
        func inReach() -> Bool {
            guard element.exists, hasPlaceOnScreen(element), element.isHittable, !isUnderTheTop(element) else { return false }
            let bar = app.tabBars.firstMatch
            // A tab bar behind a sheet covers nothing in the sheet: Sit with me's Start is in a
            // bar at the sheet's foot, lower than the tab bar it hides.
            guard !bar.exists || !bar.isHittable || element.frame.midY < bar.frame.minY else { return false }
            // The same for the bar above it: a row half under it gives its tap to the bar. The words are always
            // there, and the microphone only with a brain.
            let foot = app.buttons["home-conversation"].firstMatch
            if foot.exists, foot.isHittable, !["home-talk", "home-conversation"].contains(element.identifier),
               element.frame.maxY > foot.frame.minY, element.frame.minY < foot.frame.maxY {
                return false
            }
            // Ask's box floats over the thread: a row under it would give its tap to the box. The
            // box's own buttons are inside it, so they are left out.
            // The keyboard covers the rows under it, though they still count as hittable: a tap
            // there types a letter. Seen on People's Build it, 28 Dec 2026.
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists, element.frame.maxY > keyboard.frame.minY { return false }
            let box = app.otherElements["ask-box"].firstMatch
            // A box behind a sheet covers nothing in the sheet, as with the tab bar above.
            if box.exists, box.isHittable, element.elementType == .button, element.frame.intersects(box.frame),
               element.identifier.isEmpty || !box.buttons.matching(identifier: element.identifier).firstMatch.exists {
                return false
            }
            return true
        }
        var done = 0, drags = 0
        while !(element.waitForExistence(timeout: 3) && inReach()) && done < swipes {
            // Just past either end, or covered by a bar or the keyboard: only as far as it has to go.
            if drags < 6, element.exists, let distance = distanceToReach(element) {
                drag(by: distance)
                drags += 1
                continue
            }
            // Already scrolled far past, as after putting the keyboard away: back down the list, not further on.
            if element.exists, element.frame.maxY < app.frame.height * 0.15, element.frame.height > 0 {
                app.swipeDown()
            } else {
                app.swipeUp()
            }
            done += 1
        }
        return inReach()
    }

    /// Like `find`, for a row above the fold: scrolls back up until it is on screen. A lazy list
    /// unloads rows scrolled far past, so a row near the top no longer exists down at the bottom.
    @MainActor
    func findAbove(_ element: XCUIElement, swipes: Int = 8) -> Bool {
        var done = 0
        while !(element.waitForExistence(timeout: 2) && element.isHittable) && done < swipes {
            app.swipeDown()
            done += 1
        }
        // iOS calls one under the bar or the search at the top hittable too, and the tap then only takes the page back to its
        // start: a face in Family opened nobody's page on an iPhone (2 Jan 2027). So it is brought out from there first.
        if UIDevice.current.userInterfaceIdiom == .phone {
            var last = CGRect.null
            for _ in 0..<4 where element.exists {
                let frame = element.frame
                guard frame.height > 0, frame.midY < Self.topBar + 54, frame != last,
                      element.label.isEmpty || !app.navigationBars.buttons[element.label].firstMatch.exists else { break }
                last = frame
                drag(by: -140)
                Thread.sleep(forTimeInterval: 0.6)
            }
        }
        return element.exists && element.isHittable
    }

    /// Scrolls to a row if it is below the fold, then taps it.
    @MainActor
    func reach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(find(element), "Could not find \(element)", file: file, line: line)
        element.tap()
    }

    /// Touches and holds a card on Home, and picks something from its menu.
    @MainActor
    func hold(_ card: XCUIElement, choosing choice: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(find(card, swipes: 10), "Could not find \(card)", file: file, line: line)
        card.press(forDuration: 1.2)
        let option = app.buttons[choice].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "Holding the card has no \(choice).", file: file, line: line)
        option.tap()
    }

    /// Types into a field, tapping it first.
    @MainActor
    func type(_ words: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Could not find \(field)", file: file, line: line)
        field.tap()
        // On a slow runner the first tap can land before the field takes it.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { field.tap() }
        field.typeText(words)
    }

    /// A field that grows to several lines can show up as a text view.
    @MainActor
    var growingField: XCUIElement {
        app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
    }

    /// The top-left button of a pushed screen. In a sheet, such as You, the bar of the screen under it comes first in
    /// the tree and can't be tapped.
    @MainActor
    func goBack() {
        let tops = app.navigationBars.allElementsBoundByIndex.map { $0.buttons.firstMatch }
        (tops.first { $0.exists && $0.isHittable } ?? app.navigationBars.buttons.firstMatch).tap()
    }

    // MARK: Settings

    /// Opens the Settings tab at its first screen, stepping back from whatever was pushed on it.
    @MainActor
    func openSettings() {
        openTab("Settings")
        var steps = 0
        while !app.navigationBars["Settings"].waitForExistence(timeout: 2) && !app.buttons["settings-people"].firstMatch.exists && steps < 4 {
            goBack()
            steps += 1
        }
        // The rows are only there while nothing is typed.
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close"])).firstMatch
        if app.keyboards.firstMatch.exists, cancel.exists { cancel.tap() }
        // Settings keeps its scroll place, and `find` only looks further down, so a flow that went to a lower row
        // first starts again from the top.
        _ = findAbove(app.buttons["settings-people"].firstMatch, swipes: 4)
    }

    /// Opens one of Settings' eight rows: "people", "connections", "home", "ai", "screens", "privacy", "backup" or "help".
    @MainActor
    func openSettings(_ row: String, file: StaticString = #filePath, line: UInt = #line) {
        openSettings()
        reach(app.buttons["settings-\(row)"].firstMatch, file: file, line: line)
    }

    /// Opens a page in Settings, Privacy, by the name on its row.
    @MainActor
    func openPrivacy(_ row: String, file: StaticString = #filePath, line: UInt = #line) {
        openSettings("privacy", file: file, line: line)
        reach(button(startingWith: row), file: file, line: line)
    }

    /// Opens a source's screen in Settings, Connections, from the group it is in.
    @MainActor
    func openConnection(_ source: String) {
        openSettings("connections")
        let groups = ["Calendars": "days", "Reminders": "days", "Photos": "photosAndPost", "Capture": "photosAndPost", "Shortcuts": "handingOver", "Memory": "questions",
                      "Check-ins": "days", "Profiles": "questions"]
        guard let group = groups[source] else { return XCTFail("Say which group \(source) is in.") }
        reach(app.buttons["connections-\(group)"].firstMatch)
        reach(button(startingWith: source))
    }

    /// Chooses from a menu picker on the screen in front, and waits for the choice to show.
    /// - Parameter iOSMayAsk: the choice turns on a source iOS asks permission for.
    @MainActor
    func choose(_ choice: String, for picker: String, iOSMayAsk: Bool = false,
                file: StaticString = #filePath, line: UInt = #line) {
        reach(button(startingWith: picker), file: file, line: line)
        // The one in the menu: a screen under the form can have a button of the same name, as Calendar has Everyone.
        let options = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", choice, choice))
        let open = Date().addingTimeInterval(3)
        var option: XCUIElement?
        repeat { option = options.allElementsBoundByIndex.last { $0.isHittable } } while option == nil && Date() < open
        (option ?? options.firstMatch).tap()
        let chosen = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND (label CONTAINS %@ OR value CONTAINS %@)", picker, choice, choice)).firstMatch
        // iOS asks the first time a source is turned on, unless the simulator was given the
        // permission beforehand, as in CI. The prompt can take several seconds to come up, and the
        // choice only shows once it is answered.
        if iOSMayAsk {
            // Calendars and Photos offer "Allow Full Access"; Reminders offers "Allow".
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons
                .matching(NSPredicate(format: "label IN %@", ["Allow Full Access", "Allow"])).firstMatch
            let deadline = Date().addingTimeInterval(20)
            while !chosen.exists && Date() < deadline {
                if allow.waitForExistence(timeout: 1) { allow.tap() }
            }
        }
        XCTAssertTrue(chosen.waitForExistence(timeout: 10), "\(picker) could not be set to \(choice).", file: file, line: line)
    }

    /// Sets a source's access in Settings, Connections, allowing it when iOS asks.
    @MainActor
    func turnOn(_ source: String, to access: String = "Read and write", file: StaticString = #filePath, line: UInt = #line) {
        openConnection(source)
        choose(access, for: "Inglenook may", iOSMayAsk: ["Calendars", "Reminders", "Photos"].contains(source), file: file, line: line)
        snap("\(source) set to \(access.lowercased())")
    }

    // MARK: Profiles

    /// Adds someone from the plus in Settings, People and invites, and opens their profile.
    /// - Parameter stage: "adult" or "child", which is asked with the name.
    @MainActor
    func addProfile(_ name: String, as stage: String = "adult", file: StaticString = #filePath, line: UInt = #line) {
        openSettings("people", file: file, line: line)
        reach(app.buttons["people-add"].firstMatch, file: file, line: line)
        type(name, into: app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Name'")).firstMatch, file: file, line: line)
        // Adding puts the keyboard away and goes back to People.
        reach(app.buttons["add-person-\(stage)"].firstMatch, file: file, line: line)
        let row = button(startingWith: name)
        XCTAssertTrue(find(row) || findAbove(row, swipes: 4), "\(name) isn't in People.", file: file, line: line)
        row.tap()
        // A row left just under the navigation bar by the scroll takes no tap: bring it down and try once more.
        let page = app.navigationBars["Edit details"]
        if !page.waitForExistence(timeout: 3) {
            app.swipeDown()
            if row.waitForExistence(timeout: 3), row.isHittable { row.tap() }
        }
        XCTAssertTrue(page.waitForExistence(timeout: 5), "The profile didn't open.", file: file, line: line)
        // Their name is there once, as the first row, and not as the title too.
        let named = app.descendants(matching: .any)["edit-name"].firstMatch
        XCTAssertEqual(named.value as? String, name, "The first row isn't their name.", file: file, line: line)
        XCTAssertFalse(app.navigationBars[name].exists, "Their name is the title as well.", file: file, line: line)
    }

    // MARK: Events and reminders by hand

    /// Adds an event from Calendar's plus button, with today on show. It starts at the next full hour.
    @MainActor
    func addEvent(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        open("Today")
        let add = app.buttons["Add event"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Calendar has no Add event button.", file: file, line: line)
        add.tap()
        type(title, into: app.textFields["Title"].firstMatch, file: file, line: line)
        app.buttons["Add"].firstMatch.tap()
        // It says so at the foot of the screen, and is put away from over the rows.
        dismissResult(file: file, line: line)
        XCTAssertTrue(find(eventRow(title)), "\(title) is not in Calendar.", file: file, line: line)
    }

    /// A new event starts at the next full hour. Two added either side of the hour start an hour
    /// apart, so a test that needs them together waits for the hour to turn when it is close: at
    /// 10:59 Football got 11:00 and Piano, added at 11:00, got 12:00 (run on 15 Dec 2026).
    @MainActor
    func waitClearOfTheHour(margin minutes: Int = 3) {
        let now = Date()
        let parts = Calendar.current.dateComponents([.minute, .second], from: now)
        let toHour = (59 - (parts.minute ?? 0)) * 60 + (60 - (parts.second ?? 0))
        guard toHour <= minutes * 60 else { return }
        Thread.sleep(forTimeInterval: TimeInterval(toHour + 5))
    }

    /// Deletes an event from its row in Calendar's day, with the second tap a delete always takes.
    @MainActor
    func deleteEvent(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        open("Today")
        let row = eventRow(title)
        // The day may still be scrolled to where the last step left it, with the row above.
        XCTAssertTrue(find(row) || findAbove(row), "\(title) is not in Calendar to delete.", file: file, line: line)
        row.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        let confirm = app.buttons["Delete event"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Delete did not ask first.", file: file, line: line)
        confirm.tap()
        dismissResult()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "\(title) is still in Calendar after Delete.", file: file, line: line)
    }

    /// Adds a reminder from To do's plus button. `fillIn` runs with the form open, after the title.
    @MainActor
    func addReminder(_ title: String, fillIn: () -> Void = {}, file: StaticString = #filePath, line: UInt = #line) {
        open("To do")
        let add = app.buttons["Add reminder"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "To do has no Add reminder button.", file: file, line: line)
        add.tap()
        type(title, into: app.textFields["Title"].firstMatch, file: file, line: line)
        fillIn()
        app.buttons["Add"].firstMatch.tap()
        dismissResult(file: file, line: line)
        XCTAssertTrue(find(app.buttons["Mark \(title) as done"].firstMatch), "\(title) is not on To do.", file: file, line: line)
    }

    /// Deletes a reminder from its row on To do.
    @MainActor
    func deleteReminder(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        open("To do")
        let row = text(containing: title)
        XCTAssertTrue(find(row), "\(title) is not on To do to delete.", file: file, line: line)
        // Swipe on the title: the tick is too small to drag the row by.
        row.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        // Deleting asks first, as it does for an event.
        let confirm = app.buttons["Delete reminder"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Deleting \(title) did not ask first.", file: file, line: line)
        confirm.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mark \(title) as")).firstMatch
            .waitForNonExistence(timeout: 5), "\(title) is still on To do after Delete.", file: file, line: line)
    }

    /// Turns a switch on. A tap in the middle of a form row can miss the switch, so check and try its own end.
    @MainActor
    func switchOn(_ label: String) {
        let toggle = app.switches[label].firstMatch
        XCTAssertTrue(find(toggle), "Could not find the \(label) switch.")
        if toggle.value as? String == "1" { return }
        toggle.tap()
        if toggle.value as? String != "1" {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        XCTAssertEqual(toggle.value as? String, "1", "\(label) did not turn on.")
    }

    /// Cancel on a form with something typed in it: it asks, and Discard changes leaves.
    @MainActor
    func discardForm(file: StaticString = #filePath, line: UInt = #line) {
        app.buttons["way-out"].firstMatch.tap()
        let discard = app.buttons["Discard changes"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5), "Cancel dropped what was typed without asking.", file: file, line: line)
        discard.tap()
        XCTAssertTrue(discard.waitForNonExistence(timeout: 5), "It didn't leave.", file: file, line: line)
    }

    /// Taps OK on an alert with this title, and returns what it said.
    @MainActor
    @discardableResult
    func dismissAlert(_ title: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        let alert = app.alerts[title]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "No \(title) alert came up.", file: file, line: line)
        let message = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        alert.buttons["OK"].tap()
        return message
    }

    /// Puts away the bar that says what was just added, changed or deleted, and returns what it said.
    @MainActor
    @discardableResult
    func dismissResult(file: StaticString = #filePath, line: UInt = #line) -> String {
        let result = app.descendants(matching: .any)["result.text"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), "Nothing said what happened.", file: file, line: line)
        let message = result.label
        let dismiss = app.buttons["result.dismiss"].firstMatch
        if dismiss.exists { dismiss.tap() }
        return message
    }

    // MARK: Ask

    /// Sends a question in the conversation and waits for the answer.
    @MainActor
    func ask(_ question: String, expecting reply: String, file: StaticString = #filePath, line: UInt = #line) {
        open("Ask")
        type(question, into: growingField, file: file, line: line)
        // Not the keyboard's send key, whose identifier is also Send.
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(answer(reply).waitForExistence(timeout: 10),
                      "Ask did not answer \u{201C}\(reply)\u{201D}.", file: file, line: line)
    }

    /// An answer's bubble in Ask, as VoiceOver reads it: "Inglenook answered, by" the brain, then the reply.
    @MainActor
    func answer(_ reply: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@",
                                             "Inglenook answered", ": \(reply)")).firstMatch
    }

    /// A date and time tomorrow, in the form a brain writes it.
    func tomorrow(at hour: Int) -> String {
        let day = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.string(from: date)
    }
}
