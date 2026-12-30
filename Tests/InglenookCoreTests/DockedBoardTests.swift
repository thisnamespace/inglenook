import Foundation
import Testing
@testable import InglenookCore

/// The Board as a screen of its own on an iPad: what it shows at each level, when it is dim, how far it
/// moves and when it stays awake. Invented family (rule 7). Tuesday 8 December has a clash for Ella.
@Suite("Docked Board")
struct DockedBoardTests {
    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    static let now = date("2026-12-08T16:35:00Z")

    static func event(_ id: String, _ title: String, _ start: String, _ end: String, person: String? = nil, allDay: Bool = false,
                      calendar: String = "home") -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: date(start), end: date(end), isAllDay: allDay, calendarID: calendar,
                    calendarTitle: "Ottilie's calendar", location: "12 Mill Lane", notes: "Ring the bell twice", person: person,
                    place: GeoPoint(latitude: 51.5, longitude: -0.1))
    }

    static let events = [
        event("a", "Swimming", "2026-12-08T17:00:00Z", "2026-12-08T18:00:00Z", person: "Ella", calendar: "ella"),
        event("b", "Piano", "2026-12-08T17:30:00Z", "2026-12-08T18:30:00Z", person: "Ella", calendar: "ella"),
        event("c", "Dentist", "2026-12-08T09:05:00Z", "2026-12-08T09:35:00Z", person: "Sam", calendar: "sam"),
        event("e", "Football £12", "2026-12-09T10:00:00Z", "2026-12-09T11:00:00Z", person: "Sam", calendar: "sam"),
        event("p", "Collect the bracelet", "2026-12-08T19:00:00Z", "2026-12-08T20:00:00Z", person: "Sam", calendar: "private"),
    ]

    static func reminder(_ id: String, _ title: String, due: String?, person: String? = nil, list: String = "home",
                         repeats: ReminderRepeat = .weekly, done: String? = nil) -> FamilyReminder {
        FamilyReminder(id: id, title: title, due: due.map(date), listID: list, listTitle: "Home", person: person, repeats: repeats,
                       isDone: done != nil, completed: done.map(date))
    }

    static let reminders = [
        reminder("1", "Feed the fish", due: "2026-12-08T00:00:00Z", person: "Pip", repeats: .daily),
        reminder("2", "Put the bins out", due: "2026-12-07T00:00:00Z", person: "Sam"),
        reminder("3", "Water the plants", due: "2026-12-08T00:00:00Z", done: "2026-12-08T08:00:00Z"),
        // Not today, not a chore, and in a private list.
        reminder("4", "Clean the bath", due: "2026-12-10T00:00:00Z"),
        reminder("5", "Order the milk", due: "2026-12-08T00:00:00Z", repeats: .never),
        reminder("6", "Wrap the telescope", due: "2026-12-08T00:00:00Z", list: "private"),
    ]

    static func settings(_ level: BriefingLevel) -> LockScreenSettings {
        var outside = LockScreenSettings.make(briefing: BriefingSettings(level: level), calendarReadable: true,
                                              personTags: ["ella": "Ella", "sam": "Sam", "private": "Sam"], remindersReadable: true,
                                              privateCalendars: ["private"])
        guard level != .off else { return outside }
        outside.checkIns = [LockScreenCheckIn(checkIn: "fed", day: "2026-12-08", from: date("2026-12-08T16:00:00Z"),
                                              title: level == .details ? "Have you fed the fish?" : nil),
                            LockScreenCheckIn(checkIn: "later", day: "2026-12-08", from: date("2026-12-08T20:00:00Z"))]
        outside.meals = level == .details
            ? LockScreenMeals(person: "Sam", items: [
                LockScreenMeal(day: "2026-12-08", slot: .dinner, title: "Cottage pie", shared: true, with: "For everyone"),
                LockScreenMeal(day: "2026-12-08", slot: .dinner, person: "Sam", title: "Sam's own supper")])
            : LockScreenMeals(counts: ["2026-12-08": .init(planned: 3, shared: 2)])
        outside.bills = [LockScreenBill(day: date("2026-12-09T00:00:00Z"), title: level == .details ? "Council tax" : nil)]
        return outside
    }

    static func board(_ level: BriefingLevel, at now: Date = Self.now, events: [FamilyEvent]? = Self.events,
                      reminders: [FamilyReminder]? = Self.reminders,
                      readable: Bool = true, ledger: [CheckInLedger.Line] = []) -> DockedBoard {
        DockedBoard.build(now: now, settings: settings(level), events: events, reminders: reminders, remindersReadable: readable,
                          ledger: ledger, calendar: utc)
    }

    // MARK: What it shows

    @Test func atTheFullestLevelItShowsTheDay() {
        let board = Self.board(.details)
        #expect(board.today.map(\.title) == ["Swimming", "Piano"])
        // An amount in a title is taken out, as everywhere outside the lock.
        #expect(board.tomorrow.map(\.title) == ["Football"])
        #expect(board.next.map(\.title) == ["Swimming"])
        #expect(board.nextHeading == "Next, in 25 minutes")
        #expect(board.clashes.count == 1)
        #expect(board.people == ["Ella", "Sam"])
        // The whole family's plan, not only this device's person's.
        #expect(board.meals.map(\.title) == ["Cottage pie"])
        #expect(board.chores.map(\.title) == ["Put the bins out", "Feed the fish", "Water the plants"])
        #expect(board.chores.map(\.isDone) == [false, false, true])
        #expect(board.bills.map(\.title) == ["Council tax"])
        #expect(board.checkIns.map(\.checkIn) == ["fed"])
        #expect(board.counts.isEmpty)
        #expect(board.hint == nil)
        #expect(board.notes.isEmpty)
    }

    @Test func nothingPrivateNorAnyPlaceNoteOrCalendarNameGetsThere() {
        for level in BriefingLevel.allCases {
            let shown = String(describing: Self.board(level))
            for word in ["bracelet", "telescope", "Mill Lane", "bell twice", "Ottilie", "£", "51.5"] {
                #expect(!shown.contains(word), "\(word) shows at \(level)")
            }
        }
    }

    @Test func atCountsOnlyThereIsNoTitleOrName() {
        let board = Self.board(.summary)
        #expect(board.counts.map(\.text) == ["3 events today", "1 clash", "Next at 17:00", "1 event tomorrow", "3 meals planned, 2 shared",
                                             "2 chores due", "1 bill due this week"])
        #expect(board.checkIns.count == 1)
        #expect(board.hint == OutsideHint.line)
        let shown = String(describing: board)
        for word in ["Swimming", "Piano", "Dentist", "Football", "Ella", "Sam", "Pip", "fish", "bins", "Cottage", "Council"] {
            #expect(!shown.contains(word), "\(word) shows at Counts only")
        }
    }

    @Test func withTheBriefingOffThereIsOnlyTheClock() {
        var clockOnly = DockedBoard(level: .off)
        clockOnly.hint = OutsideHint.line
        #expect(Self.board(.off) == clockOnly)
    }

    @Test func aQuietDaySaysSo() {
        let quiet = Self.board(.details, events: [], reminders: nil)
        #expect(quiet.todayNote == "Nothing on today")
        #expect(quiet.tomorrowNote == "Nothing on tomorrow")
        #expect(quiet.chores.isEmpty && quiet.next.isEmpty)
        // Once the day's events are over, it was not an empty day.
        let late = Self.board(.details, at: Self.date("2026-12-08T21:30:00Z"))
        #expect(late.todayNote == "Nothing else today")
        #expect(late.tomorrowNote == nil)
        #expect(Self.board(.summary, events: [], reminders: []).counts.prefix(2).map(\.text) == ["Nothing on today", "Nothing on tomorrow"])
    }

    @Test func notReadIsNeverShownAsFree() {
        for level in [BriefingLevel.summary, .details] {
            let board = Self.board(level, events: nil, readable: false)
            #expect(board.unreadable == BriefingBuilder.unreadableLine)
            #expect(board.todayNote == nil && board.today.isEmpty)
            #expect(!board.counts.contains { $0.kind == .today || $0.kind == .chores })
            #expect(board.notes == [BriefingBuilder.remindersUnreadableLine])
        }
    }

    @Test func aFullDayIsCutToWhatReadsFromAcrossTheRoom() {
        let many = (0..<12).map { Self.event("m\($0)", "Lesson \($0)", "2026-12-08T17:00:00Z", "2026-12-08T18:00:00Z") }
        let board = Self.board(.details, events: many, reminders: (0..<11).map { Self.reminder("r\($0)", "Chore \($0)", due: "2026-12-08T00:00:00Z") })
        #expect(board.today.count == DockedBoard.mostToday && board.moreToday == 4)
        #expect(board.chores.count == DockedBoard.mostChores && board.moreChores == 3)
    }

    @Test func aTickTakesTheCheckInAway() {
        let line = CheckInLedger.Line(checkIn: "fed", day: "2026-12-08", at: Self.now)
        #expect(Self.board(.details, ledger: [line]).checkIns.isEmpty)
    }

    @Test func leaveByIsReadFromTheHashedCopyAndGoesOncePast() {
        var outside = Self.settings(.details)
        let swim = Self.events[0], leave = Self.date("2026-12-08T16:45:00Z")
        outside.leaveBy = [LeaveByPlanner.lockScreenKey(swim): leave]
        func shown(at time: String) -> [String: Date] {
            DockedBoard.build(now: Self.date(time), settings: outside, events: Self.events, calendar: Self.utc).leaveBy
        }
        #expect(shown(at: "2026-12-08T16:35:00Z") == ["a": leave])
        #expect(shown(at: "2026-12-08T16:50:00Z").isEmpty)
    }

    @Test func leftUpForDaysItSaysTheMealsAreOld() {
        var outside = Self.settings(.details)
        outside.docked = LockScreenDocked(screen: .standard, since: Self.date("2026-12-08T18:00:00Z"))
        func notes(on day: String) -> [String] {
            DockedBoard.build(now: Self.date(day), settings: outside, events: [], calendar: Self.utc).notes
        }
        #expect(notes(on: "2026-12-10T23:00:00Z").isEmpty)
        #expect(notes(on: "2026-12-11T07:00:00Z").count == 1)
        outside.meals = nil
        #expect(notes(on: "2026-12-11T07:00:00Z").isEmpty)
    }

    // MARK: How it behaves

    @Test func itStaysAwakeOnlyOnTheChargerUnlessToldOtherwise() {
        #expect(DockedScreen.standard.staysAwake(charging: true))
        #expect(!DockedScreen.standard.staysAwake(charging: false))
        #expect(DockedScreen(awakeOnBattery: true).staysAwake(charging: false))
    }

    @Test func itIsDimBetweenTheTimesOverMidnightOrNot() {
        func dim(_ screen: DockedScreen, _ time: String, touched: String? = nil) -> Bool {
            screen.isDim(at: Self.date("2026-12-08T\(time):00Z"), touchedAt: touched.map { Self.date("2026-12-08T\($0)Z") }, calendar: Self.utc)
        }
        let night = DockedScreen(dimFrom: 21 * 60, dimUntil: 7 * 60)
        #expect(!dim(night, "20:59") && dim(night, "21:00") && dim(night, "00:00") && dim(night, "06:59") && !dim(night, "07:00"))
        let nap = DockedScreen(dimFrom: 13 * 60, dimUntil: 14 * 60 + 30)
        #expect(!dim(nap, "12:59") && dim(nap, "13:00") && dim(nap, "14:29") && !dim(nap, "14:30"))
        #expect(!dim(DockedScreen(dims: false), "23:00"))
        #expect(!dim(DockedScreen(dimFrom: 60, dimUntil: 60), "01:00"))
        // A touch brightens it for a minute. The clock is the start of the minute it happened in.
        #expect(!dim(night, "22:00", touched: "22:00:30"))
        #expect(!dim(night, "22:01", touched: "22:00:30"))
        #expect(dim(night, "22:02", touched: "22:00:30"))
    }

    @Test func itMovesALittleAndEvenly() {
        let start = Self.date("2026-12-08T00:00:00Z")
        let places = (0..<9).map { DockedShift.offset(at: start.addingTimeInterval(Double($0) * 300)) }
        #expect(places.allSatisfy { abs($0.x) <= DockedShift.most && abs($0.y) <= DockedShift.most })
        #expect(Set(places.map { "\($0.x),\($0.y)" }).count == 9)
        #expect(places.reduce(0) { $0 + $1.x } == 0)
        #expect(places.reduce(0) { $0 + $1.y } == 0)
        // Still for the five minutes between, and right before 2001 too.
        let first = DockedShift.offset(at: start), soon = DockedShift.offset(at: start.addingTimeInterval(299))
        #expect(first.x == soon.x && first.y == soon.y)
        #expect(abs(DockedShift.offset(at: Self.date("1999-12-08T00:07:00Z")).x) <= DockedShift.most)
    }

    // MARK: What is kept

    @Test func outsideTheVaultItIsTimesAndSwitchesOnly() throws {
        var outside = LockScreenSettings(level: .details)
        #expect(outside.docked == nil)
        outside.docked = LockScreenDocked(screen: DockedScreen(awakeOnBattery: true, dimFrom: 20 * 60), since: Self.now)
        let data = try JSONEncoder().encode(outside)
        #expect(try JSONDecoder().decode(LockScreenSettings.self, from: data) == outside)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let docked = try #require(json["docked"] as? [String: Any])
        #expect(Set(docked.keys) == ["screen", "since"])
        let screen = try #require(docked["screen"] as? [String: Any])
        #expect(Set(screen.keys) == ["awakeOnBattery", "dims", "dimFrom", "dimUntil"])
        // A file from before it, or one this build can't read, has no Board up.
        let old = try JSONDecoder().decode(LockScreenSettings.self, from: JSONEncoder().encode(LockScreenSettings(level: .summary)))
        #expect(old.docked == nil)
    }

    /// The app writes the file from the vault, so its next write after Face ID takes the Board down.
    @Test func theVaultsOwnCopyNeverHasItUp() {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.briefing = BriefingSettings(level: .details)
        #expect(vault.lockScreenSettings.docked == nil)
    }

    @Test func anOlderVaultOpensWithTheUsualChoices() throws {
        let older = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"showTips":false}"#.utf8))
        #expect(older.dockedScreen == .standard && !older.showTips)
        let odd = try JSONDecoder().decode(DockedScreen.self, from: Data(#"{"dims":"later","dimFrom":9000}"#.utf8))
        #expect(odd.dims && odd.dimFrom == DockedScreen.minutesInADay - 1 && odd.dimUntil == 7 * 60)
        var vault = Vault()
        vault.app.dockedScreen = DockedScreen(awakeOnBattery: true, dims: false)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.app.dockedScreen == vault.app.dockedScreen)
    }

    // MARK: The app

    /// The app can't be built here, so this reads its source, as `OutsideClearingSourceTests` does.
    @Test func theScreenReadsNothingFromTheVaultAndIsUpOnlyWhileLocked() throws {
        let view = try OutsideClearingSourceTests.source("Shared/Views/DockedBoardView.swift")
        for word in ["model.vault.", "model.events", "model.reminders", "model.clashes", "model.meals", "model.weather"] {
            #expect(!view.contains(word), "The docked Board reads \(word)")
        }
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        let unlock = try #require(OutsideClearingSourceTests.body(of: "func unlock() async", in: model))
        #expect(unlock.contains("dockedBoardEnded()"))
        let up = try #require(OutsideClearingSourceTests.body(of: "func showDockedBoard()", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+DockedBoard.swift")))
        #expect(up.contains("        lock()\n"))
        #expect(up.contains("outside.level != .off"))
    }
}
