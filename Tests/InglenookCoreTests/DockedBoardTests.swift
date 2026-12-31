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
        reminder("1", "Feed the fish", due: "2026-12-08T00:00:00Z", person: "Percy", repeats: .daily),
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
        for word in ["Swimming", "Piano", "Dentist", "Football", "Ella", "Sam", "Percy", "fish", "bins", "Cottage", "Council"] {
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

    // MARK: The weather

    /// Four days from today, fetched at 08:00.
    static let fetched = date("2026-12-08T08:00:00Z")
    static func forecast(on: Bool = true, level: BriefingLevel = .details, fetched: Date? = Self.fetched) -> DockedForecast? {
        let days = (0..<4).map {
            WeatherDay(date: date("2026-12-08T00:00:00Z").addingTimeInterval(Double($0) * 86_400), symbol: "cloud.rain", words: "Rain",
                       high: 8 + Double($0), low: 3, rainChance: 0.7)
        }
        return DockedForecast.make(weatherOn: on, level: level, days: days, fetched: fetched, now: now, calendar: utc)
    }

    static func withWeather(_ level: BriefingLevel, at time: String) throws -> DockedBoard {
        var outside = settings(level)
        outside.docked = LockScreenDocked(screen: .standard, since: now, forecast: try #require(forecast(level: level)))
        return DockedBoard.build(now: date(time), settings: outside, events: [], calendar: utc)
    }

    @Test func theForecastIsKeptOnlyWithWeatherAndTheBriefingOn() throws {
        let kept = try #require(Self.forecast())
        #expect(kept.days.map(\.day) == ["2026-12-08", "2026-12-09", "2026-12-10"])
        #expect(Self.forecast(on: false) == nil)
        #expect(Self.forecast(level: .off) == nil)
        // Nothing fetched, or fetched a day ago: nothing to keep.
        #expect(Self.forecast(fetched: nil) == nil)
        #expect(Self.forecast(fetched: Self.now.addingTimeInterval(-DockedForecast.goodFor)) == nil)
    }

    @Test func theForecastShowsForADayAndNeverLooksCurrentWhenOld() throws {
        for level in [BriefingLevel.summary, .details] {
            let today = try Self.withWeather(level, at: "2026-12-08T16:35:00Z")
            #expect(today.weatherToday?.high == 8 && today.weatherToday?.rainChance == 70)
            #expect(today.weatherTomorrow?.high == 9)
            // Past midnight, yesterday's day has gone and the next has moved up.
            let night = try Self.withWeather(level, at: "2026-12-09T07:59:00Z")
            #expect(night.weatherToday?.high == 9 && night.weatherTomorrow?.high == 10)
            let old = try Self.withWeather(level, at: "2026-12-09T08:00:00Z")
            #expect(old.weatherToday == nil && old.weatherTomorrow == nil && old.forecast == nil)
        }
    }

    @Test func theForecastSaysItsAgeOnceANewerOneShouldHaveCome() throws {
        let kept = try #require(Self.forecast())
        func age(_ time: String) -> String? {
            kept.age(now: Self.date(time), calendar: Self.utc) { BriefingBuilder.time($0, Self.utc) }
        }
        #expect(age("2026-12-08T09:29:00Z") == nil)
        #expect(age("2026-12-08T09:30:00Z") == "as of 08:00")
        #expect(age("2026-12-09T06:00:00Z") == "as of 08:00 yesterday")
        // Fetched well ahead of the clock, which was put back since: its age isn't known, so it isn't shown.
        #expect(kept.weather(on: Self.fetched, now: Self.fetched.addingTimeInterval(-3600), calendar: Self.utc) == nil)
        #expect(kept.weather(on: Self.fetched, now: Self.fetched.addingTimeInterval(-30), calendar: Self.utc) != nil)
    }

    @Test func theForecastOutsideTheVaultNeverSaysWhere() throws {
        let kept = LockScreenDocked(screen: .standard, since: Self.now, forecast: try #require(Self.forecast()))
        let data = try JSONEncoder().encode(kept)
        #expect(try JSONDecoder().decode(LockScreenDocked.self, from: data) == kept)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let forecast = try #require(json["forecast"] as? [String: Any])
        #expect(Set(forecast.keys) == ["fetched", "days"])
        let days = try #require(forecast["days"] as? [[String: Any]])
        #expect(days.count == DockedForecast.mostDays)
        for day in days { #expect(Set(day.keys) == ["day", "symbol", "words", "high", "low", "rainChance"]) }
        // The Board still comes back from a file from before the forecast, or with one this build can't read.
        for extra in ["", #","forecast":"later""#, #","area":{"latitude":"north"},"requests":[{"at":0},7],"tallies":["x"]"#] {
            let old = Data((#"{"screen":{},"since":0"# + extra + "}").utf8)
            let read = try JSONDecoder().decode(LockScreenDocked.self, from: old)
            #expect(read.forecast == nil && read.screen == .standard)
            #expect(read.area == nil && read.requests.isEmpty && read.tallies.isEmpty)
        }
    }

    /// The yes covers the docked Board only. The widget, notifications and Siri are built from files that
    /// never name it, and what they say is the same with it there.
    @Test func onlyTheDockedBoardReadsTheForecast() throws {
        let allowed: Set<String> = ["DockedForecast.swift", "DockedScreen.swift", "DockedBoard.swift", "AppModel+DockedBoard.swift", "AppModel+DockedWeather.swift",
                                    "Weather.swift",
                                    "DockedBoardView.swift", "AppModel+Weather.swift"]
        for file in try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders)
        where file.source.contains("DockedForecast") || file.source.contains("docked?.forecast") {
            let name = (file.path as NSString).lastPathComponent
            #expect(allowed.contains(name), "\(name) can reach the forecast")
        }
        for file in try RepositoryRulesTests.swiftFiles(in: ["Widget", "Shared/Briefing", "Shared/Intents", "ShareExtension"]) {
            #expect(!file.source.lowercased().contains("docked"), "\(file.path) names the docked Board")
        }
    }

    // MARK: Asking for it while locked

    /// Two invented points a few hundred metres apart, in one square at every accuracy.
    static let home = GeoPoint(latitude: 53.812_345, longitude: -1.576_543)
    static let nextDoor = GeoPoint(latitude: 53.810_112, longitude: -1.579_876)

    @Test func theAreaIsRoundedAsRoughlyAsChosen() throws {
        let home = try #require(Self.home), nextDoor = try #require(Self.nextDoor)
        let expected: [WeatherAccuracy: GeoPoint?] = [
            .oneKm: GeoPoint(latitude: 53.81, longitude: -1.58), .fiveKm: GeoPoint(latitude: 53.8, longitude: -1.6),
            .twentyFiveKm: GeoPoint(latitude: 53.75, longitude: -1.5), .fiftyKm: GeoPoint(latitude: 54, longitude: -2),
        ]
        for accuracy in WeatherAccuracy.allCases {
            let area = try #require(accuracy.area(home))
            let wanted = try #require(expected[accuracy] ?? nil)
            #expect(abs(area.latitude - wanted.latitude) < 1e-9 && abs(area.longitude - wanted.longitude) < 1e-9, "\(accuracy)")
            #expect(accuracy.area(nextDoor) == area, "\(accuracy) tells two neighbours apart")
            // Rounding what is rounded changes nothing.
            #expect(accuracy.area(area) == area)
        }
        #expect(DockedScreen.standard.weatherAccuracy == .fiveKm)
    }

    /// A degree of longitude narrows towards the poles, so a square must not.
    @Test func aSquareIsNeverNarrowerThanChosenAnywhere() throws {
        let sizes: [WeatherAccuracy: Double] = [.oneKm: 1, .fiveKm: 5, .twentyFiveKm: 25, .fiftyKm: 50]
        for (accuracy, km) in sizes {
            for latitude in [0.0, 20, 40, 53, 60, 70] {
                var middles: Set<Double> = []
                for step in 0..<4_000 {
                    let point = try #require(GeoPoint(latitude: latitude, longitude: 10 + Double(step) / 1_000))
                    if let area = accuracy.area(point) { middles.insert(area.longitude) }
                }
                let sorted = middles.sorted()
                #expect(sorted.count > 1)
                for (a, b) in zip(sorted, sorted.dropFirst()) {
                    #expect((b - a) * 111.2 * cos(latitude * .pi / 180) >= km, "\(accuracy) at \(latitude)")
                }
            }
        }
        for longitude in [-180.0, 179.99] {
            for accuracy in WeatherAccuracy.allCases {
                let edge = try #require(GeoPoint(latitude: -89.99, longitude: longitude))
                #expect(accuracy.area(edge) != nil)
            }
        }
    }

    @Test func nothingFinerThanChosenIsEverKept() throws {
        let home = try #require(Self.home)
        for accuracy in WeatherAccuracy.allCases {
            var outside = LockScreenSettings(level: .details)
            outside.docked = LockScreenDocked(screen: DockedScreen(weatherAccuracy: accuracy), since: Self.now, forecast: Self.forecast(), point: home)
            let data = try JSONEncoder().encode(outside)
            let text = String(decoding: data, as: UTF8.self)
            for exact in ["53.812", "1.576", "812345", "576543"] { #expect(!text.contains(exact), "\(exact) is kept at \(accuracy)") }
            let back = try JSONDecoder().decode(LockScreenSettings.self, from: data)
            #expect(back == outside)
            #expect(back.docked?.area == accuracy.area(home))
        }
        // With Weather off there is no area at all.
        #expect(LockScreenDocked(screen: .standard, since: Self.now).area == nil)
    }

    @Test func theAreaIsNeverOnTheScreen() throws {
        var outside = Self.settings(.details)
        outside.docked = LockScreenDocked(screen: .standard, since: Self.now, forecast: Self.forecast(), point: Self.home)
        let shown = String(describing: DockedBoard.build(now: Self.now, settings: outside, events: Self.events, calendar: Self.utc))
        #expect(!shown.contains("53.8") && !shown.contains("1.6"))
    }

    static func up(forecast: DockedForecast? = nil, point: GeoPoint? = Self.home) -> LockScreenDocked {
        LockScreenDocked(screen: .standard, since: now, forecast: forecast, point: point)
    }

    @Test func itAsksAboutOnceAnHourAndSoonerAfterAFailure() {
        func after(_ minutes: Double) -> Date { Self.now.addingTimeInterval(minutes * 60) }
        // No area, as with Weather off: never.
        #expect(!Self.up(point: nil).weatherIsDue(at: after(600)))
        // With no forecast at once, and with one the app had, an hour after that was fetched.
        #expect(Self.up().weatherIsDue(at: Self.now))
        let had = Self.up(forecast: Self.forecast(fetched: Self.now))
        #expect(!had.weatherIsDue(at: after(59)) && had.weatherIsDue(at: after(60)))

        var up = Self.up()
        let first = up.beginRequest(at: Self.now)
        // One at a time, until it must have been cut off.
        #expect(!up.weatherIsDue(at: after(1)) && !up.weatherIsDue(at: after(10)) && up.weatherIsDue(at: after(11)))
        up.endRequest(first, .answered)
        #expect(!up.weatherIsDue(at: after(59)) && up.weatherIsDue(at: after(60)))

        // No network: 5 minutes, 10, 20, 40 and then an hour.
        var at = 60.0
        for wait in [5.0, 10, 20, 40, 60, 60] {
            let id = up.beginRequest(at: after(at))
            up.endRequest(id, .failed)
            #expect(!up.weatherIsDue(at: after(at + wait - 1)), "\(wait)")
            #expect(up.weatherIsDue(at: after(at + wait)), "\(wait)")
            at += wait
        }
        let back = up.beginRequest(at: after(at))
        up.endRequest(back, .answered)
        #expect(!up.weatherIsDue(at: after(at + 59)))
    }

    static func hours(_ count: Double) -> Date { now.addingTimeInterval(count * 3_600) }
    static func times(_ line: EgressRecord) -> String? { SendLog.timesText(line) { BriefingBuilder.time($0, utc) } }

    /// Put up at 16:35 on the first day: 8 requests that day, 24 on each of the next two and 1 on the fourth.
    @Test func theSentLogGetsOneLineADayWithEveryRequestCountedOnce() throws {
        var up = Self.up()
        for hour in 0..<57 {
            let id = up.beginRequest(at: Self.hours(Double(hour)), calendar: Self.utc)
            up.endRequest(id, hour == 10 ? .failed : .answered)
        }
        // The file stays small: the latest one by one, the rest as a count for each day.
        #expect(up.requests.count == LockScreenDocked.keptWhole && up.tallies.count == 3)
        // A restart: they come back from the file.
        let kept = try JSONDecoder().decode(LockScreenDocked.self, from: JSONEncoder().encode(up))
        #expect(kept == up)

        var vault = Vault.fresh
        vault.record(EgressRecord(date: Self.now, host: "api.anthropic.com", purpose: "Answering you", sources: [], bytesSent: 10))
        vault.recordDockedWeather(kept, calendar: Self.utc)
        // Handed over again, as when Inglenook stopped before the file was cleared, then once more after another
        // request: nothing is counted twice.
        vault.recordDockedWeather(kept, calendar: Self.utc)
        var later = kept
        let id = later.beginRequest(at: Self.hours(57), calendar: Self.utc)
        later.endRequest(id, .answered)
        vault.recordDockedWeather(later, calendar: Self.utc)

        let lines = vault.ledger.filter { $0.tallies != nil }
        #expect(vault.ledger.count == lines.count + 1)
        #expect(lines.reversed().map(\.sends) == [8, 24, 24, 2])
        #expect(lines.reversed().map(Self.times) == ["8 times between 16:35 and 23:35", "24 times between 00:35 and 23:35",
                                                     "24 times between 00:35 and 23:35", "2 times between 00:35 and 01:35"])
        #expect(lines.reversed().map { SendLog.outcomeText($0, now: Self.hours(60)) } == ["Answered", "1 of 24 got no answer", "Answered", "Answered"])
        #expect(lines.allSatisfy { $0.host == "Apple Weather" && $0.sources == [.weather] && $0.sentText == nil })
        // The log's own summary counts requests, not lines, and the lines are listed under their own days.
        #expect(LedgerSummary.recent(vault.ledger, now: Self.hours(60)).sends == 59)
        #expect(LedgerSummary.byDay(vault.ledger, calendar: Self.utc).map(\.records.count) == [1, 1, 1, 2])
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).ledger == vault.ledger)
    }

    @Test func putUpTwiceInADayItIsStillOneLine() {
        var vault = Vault.fresh
        for hour in [0.0, 2] {
            var up = Self.up()
            let id = up.beginRequest(at: Self.hours(hour), calendar: Self.utc)
            up.endRequest(id, .answered)
            vault.recordDockedWeather(up, calendar: Self.utc)
        }
        #expect(vault.ledger.count == 1)
        #expect(vault.ledger.first.flatMap(Self.times) == "2 times between 16:35 and 18:35")
    }

    @Test func oneStillWaitingAtTheUnlockSaysHowItEnded() {
        var up = Self.up()
        let first = up.beginRequest(at: Self.now, calendar: Self.utc)
        var vault = Vault.fresh
        vault.recordDockedWeather(up, calendar: Self.utc)
        func ended(_ hours: Double = 0) -> String? { vault.ledger.first.map { SendLog.outcomeText($0, now: Self.hours(hours)) } }
        #expect(vault.ledger.first.flatMap(Self.times) == "Once, at 16:35")
        #expect(ended() == "Sent, waiting for the answer")
        #expect(ended(1) == "No answer came back")
        vault.finishSend(first, outcome: .answered)
        #expect(ended(1) == "Answered")
        // A second end for it changes nothing.
        vault.finishSend(first, outcome: .failed)
        #expect(ended(1) == "Answered" && vault.ledger.count == 1)
        // Once unlocked, a new Board doesn't know it.
        var next = Self.up()
        let known = next.endRequest(first, .answered)
        #expect(!known)
    }

    /// The app asks from one place, which only the docked Board's screen calls: not in the background, and not
    /// for the widget, a notification or Siri.
    @Test func onlyTheDockedBoardAsksWhileLocked() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders)
        func names(_ word: String) -> Set<String> {
            Set(files.filter { $0.source.contains(word) }.map { ($0.path as NSString).lastPathComponent })
        }
        #expect(names("refreshDockedWeather()") == ["AppModel+DockedWeather.swift", "DockedBoardView.swift"])
        #expect(names("WeatherService.shared") == ["AppModel+DockedWeather.swift", "AppModel+Weather.swift", "AppModel+WeatherAsk.swift"])
        let refresh = try #require(OutsideClearingSourceTests.body(of: "func refreshDockedWeather()", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+DockedWeather.swift")))
        // Undocked or unlocked, it stops.
        #expect(refresh.contains("state != .unlocked, let up = docked, let area = up.area, up.weatherIsDue(at: Date())"))
        let written = try #require(refresh.range(of: "keepDocked()")), sent = try #require(refresh.range(of: "WeatherService.shared"))
        #expect(written.upperBound < sent.lowerBound)
        let view = try #require(OutsideClearingSourceTests.body(of: "func refreshWeather()", in: OutsideClearingSourceTests.source("Shared/Views/DockedBoardView.swift")))
        #expect(view.contains("guard scenePhase == .active"))
        let sync = try #require(OutsideClearingSourceTests.body(of: "func syncWeather(", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+Weather.swift")))
        #expect(sync.contains("guard state == .unlocked, weatherOn"))
        let ended = try #require(OutsideClearingSourceTests.body(of: "func dockedBoardEnded()", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+DockedBoard.swift")))
        #expect(ended.contains("outside.docked = nil"))
        // Saved in the vault before the file that held them is cleared.
        let saved = try #require(ended.range(of: "saveNow()")), cleared = try #require(ended.range(of: "outside.docked = nil"))
        #expect(saved.upperBound < cleared.lowerBound)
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
        #expect(Set(docked.keys) == ["screen", "since", "requests", "tallies"])
        let screen = try #require(docked["screen"] as? [String: Any])
        #expect(Set(screen.keys) == ["awakeOnBattery", "dims", "dimFrom", "dimUntil", "weatherAccuracy"])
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
        // An accuracy from a newer build is taken as the roughest.
        let newer = try JSONDecoder().decode(DockedScreen.self, from: Data(#"{"weatherAccuracy":"halfAKm"}"#.utf8))
        #expect(newer.weatherAccuracy == .fiftyKm && odd.weatherAccuracy == .fiveKm)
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
        let unlock = try #require(OutsideClearingSourceTests.body(of: "func unlock(byTap: Bool = false) async", in: model))
        #expect(unlock.contains("dockedBoardEnded()"))
        let up = try #require(OutsideClearingSourceTests.body(of: "func showDockedBoard()", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+DockedBoard.swift")))
        #expect(up.contains("        lock()\n"))
        #expect(up.contains("outside.level != .off"))
    }
}
