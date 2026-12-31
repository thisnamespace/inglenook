import Foundation
import Testing
@testable import InglenookCore

// The sentence at the top of Home, the weather under it and the rows of the day. Names, dates and places are invented.

@Suite("The top of Home, and the day")
struct HomeHeadlineTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()
    /// Tuesday 5 January 2027.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 5) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute)) ?? .distantPast
    }
    private func event(_ title: String, _ start: Date, minutes: Int = 60, who: String? = nil, allDay: Bool = false, notes: String? = nil) -> FamilyEvent {
        FamilyEvent(id: title.lowercased(), title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60), isAllDay: allDay,
                    calendarID: "home", notes: notes, person: who)
    }
    private func clock(_ date: Date) -> String { BriefingBuilder.time(date, calendar) }
    private func headline(_ moment: HomeMoment, _ events: [FamilyEvent]?, leave: [String: Date] = [:], me: String? = "Sam", now: Date) -> HomeHeadline {
        HomeHeadline(moment: moment, events: events, leaveBy: leave, me: me, now: now, calendar: calendar, time: clock)
    }

    // MARK: The sentence

    @Test("A school morning says when to leave, and for whom")
    func leaving() {
        let school = event("School", at(8, 45), minutes: 390, who: "Ella"), swim = event("Swimming", at(16), who: "Percy")
        let leave = ["school": at(8, 20)]
        let morning = headline(.day, [swim, school], leave: leave, now: at(7, 40))
        #expect(morning.title == "Leave by 08:20 for Ella's school" && morning.eventID == "school" && morning.line == nil)
        #expect(headline(.day, [swim, school], leave: leave, now: at(8, 25)).title == "Time to go to Ella's school")
        // Once it has started, the next thing.
        #expect(headline(.day, [swim, school], leave: leave, now: at(9)).title == "Percy's swimming at 16:00")
    }

    @Test("Leaving for one thing comes before another that starts sooner")
    func whicheverIsFirst() {
        let call = event("Call with Robin", at(9, 30)), trip = event("Kew", at(10), who: "Ella")
        #expect(headline(.day, [call, trip], leave: ["kew": at(8, 50)], now: at(8)).title == "Leave by 08:50 for Ella's Kew")
        #expect(headline(.day, [call, trip], now: at(8)).title == "Call with Robin at 09:30")
    }

    @Test("Your own things have no name on them, nor does a title that says whose it is")
    func names() {
        #expect(headline(.day, [event("Dentist", at(11), who: "Sam")], now: at(9)).title == "Dentist at 11:00")
        #expect(headline(.day, [event("Percy's party", at(14), who: "Percy")], now: at(9)).title == "Percy's party at 14:00")
        #expect(HomeHeadline.inSentence("Swimming lesson") == "swimming lesson" && HomeHeadline.inSentence("Ottilie's play") == "Ottilie's play")
    }

    @Test("What is on now, then a day that is over, one with nothing on, and one that is all day")
    func quiet() {
        let film = event("Film night", at(15), minutes: 120)
        #expect(headline(.day, [film], now: at(16)).title == "Film night until 17:00")
        #expect(headline(.day, [film], now: at(17, 30)).title == "That's today done")
        #expect(headline(.day, [], now: at(10)).title == "Nothing on today")
        #expect(headline(.day, [event("Half term", at(0), minutes: 24 * 60, allDay: true)], now: at(10)).title == "Half term")
        // One that was cancelled isn't something to leave for.
        var off = film
        off.cancelled = true
        #expect(headline(.day, [off], now: at(10)).title == "Nothing on today")
    }

    @Test("What began earlier and is still going is said, over midnight too, and what is all day by what it is")
    func stillGoing() {
        let bins = event("Recycling goes out", at(0), minutes: 24 * 60, allDay: true)
        let swim = event("Swimming lesson", at(23, 30), who: "Percy"), ballet = event("Ballet", at(16, day: 6))
        for moment in [HomeMoment.day, .evening, .quiet] {
            #expect(headline(moment, [bins, swim, ballet], now: at(23, 50)).title == "Percy's swimming lesson until 00:30")
        }
        #expect(headline(.quiet, [swim, ballet], now: at(0, 10, day: 6)).title == "Percy's swimming lesson until 00:30")
        #expect(headline(.quiet, [swim, ballet], now: at(0, 40, day: 6)).title == "Today starts with ballet")
        // Tomorrow isn't what runs on into it.
        #expect(headline(.evening, [swim], now: at(23, 20)).title == "Percy's swimming lesson at 23:30")
        #expect(headline(.quiet, [swim], now: at(22)).title == "Nothing on tomorrow")

        #expect(headline(.day, [bins], now: at(10)).title == "Just the recycling today")
        #expect(headline(.day, [bins, event("Vet", at(9))], now: at(11)).title == "Just the recycling left today")
        #expect(headline(.day, [event("Bins out", at(0), minutes: 24 * 60, allDay: true)], now: at(10)).title == "Just the bins today")
        // A week away isn't "until 17:00", and it is what tomorrow is.
        let away = event("Camping", at(10, day: 4), minutes: 4 * 24 * 60)
        #expect(headline(.day, [away], now: at(10)).title == "Camping")
        #expect(headline(.quiet, [away], now: at(22)).title == "Tomorrow: Camping")
    }

    @Test("An evening with nothing left says how tomorrow starts")
    func evening() {
        let dentist = event("Dentist", at(9, 10, day: 6), minutes: 30, who: "Percy")
        let night = headline(.evening, [dentist], leave: ["dentist": at(8, 45, day: 6)], now: at(19, 30))
        #expect(night.title == "Tomorrow starts with the dentist")
        #expect(night.line == "Percy at 09:10. Leave by 08:45." && night.eventID == "dentist" && night.day == at(0, day: 6))
        // Something still to come tonight is said first.
        #expect(headline(.evening, [dentist, event("Choir", at(20))], now: at(19, 30)).title == "Choir at 20:00")
        #expect(headline(.evening, [event("Park run", at(9, day: 6))], now: at(19)).title == "Tomorrow starts with park run")
        #expect(headline(.evening, [event("Park run", at(9, day: 6))], now: at(19)).line == "At 09:00.")
        #expect(headline(.evening, [], now: at(19)).title == "Nothing on tomorrow")
        #expect(headline(.evening, [event("Half term", at(0, day: 6), minutes: 24 * 60, allDay: true)], now: at(19)).title == "Tomorrow: Half term")
    }

    @Test("Once it is quiet it is about tomorrow, and in the small hours about the day that has begun")
    func night() {
        let ballet = event("Ballet", at(16, day: 6))
        #expect(headline(.quiet, [ballet, event("Choir", at(23))], now: at(22, 30)).title == "Tomorrow starts with ballet")
        #expect(headline(.quiet, [ballet], now: at(1, day: 6)).title == "Today starts with ballet")
        let none = headline(.quiet, [], now: at(23))
        #expect(none.title == "Nothing on tomorrow" && none.line == "Sleep well.")
    }

    @Test("A calendar that can't be read isn't a free day")
    func notRead() {
        #expect(headline(.day, nil, now: at(9)).title == "Good morning" && headline(.day, nil, now: at(14)).title == "Good afternoon")
        #expect(headline(.evening, nil, now: at(19)).title == "Good evening")
        #expect(!headline(.quiet, nil, now: at(23)).title.contains("Nothing on"))
    }

    // MARK: The weather

    private func weather(_ hours: [(Int, Double, Double)], high: Double = 9, rain: Double = 0.1, words: String = "Mostly cloudy") -> WeatherDay {
        var day = WeatherDay(date: at(0), symbol: "cloud", words: words, high: high, low: 2, rainChance: rain)
        day.hours = hours.map { WeatherHour(start: at($0.0), degrees: $0.1, rainChance: $0.2) }
        return day
    }

    @Test("The weather is one plain line: how warm it is now, when the rain comes, and what to wear")
    func weatherLine() {
        func line(_ day: WeatherDay, _ hour: Int, _ minute: Int = 0) -> String { WeatherSentence.line(day, now: at(hour, minute), calendar: calendar) }
        let wet = weather([(7, 4, 0.1), (8, 5, 0.2), (9, 6, 0.7), (10, 6, 0.8), (13, 9, 0.2)])
        #expect(line(wet, 7, 40) == "4°, and rain by nine. Coats.")
        #expect(line(wet, 9, 10) == "6°, and rain until one. Coats.")
        #expect(line(weather([(7, 12, 0), (12, 14, 0.1)]), 7) == "12°, and dry all day.")
        #expect(line(weather([(15, 27, 0)]), 15) == "27°, and dry. Sun cream.")
        // Rain in the middle of the night isn't said.
        #expect(line(weather([(16, 14, 0), (22, 10, 0.9)]), 16) == "14°, and dry.")
        // Without the hours, from the day alone.
        #expect(line(weather([], high: 11), 9) == "11°, and mostly cloudy.")
        #expect(line(weather([], high: 11, rain: 0.8), 9) == "11°, and rain likely. Coats.")
    }

    // MARK: The day's rows

    private let people = [FamilyProfile(name: "Sam"), FamilyProfile(name: "Robin"), FamilyProfile(name: "Percy", stage: .child), FamilyProfile(name: "Ella", stage: .child)]
    private func shared(_ title: String, _ start: Date, _ names: [String]) -> FamilyEvent {
        var one = event(title, start, who: names.first)
        one.copies = names.map { CalendarCopy(id: "\(title)-\($0)", calendarID: $0, calendarTitle: $0, person: $0) }
        return one
    }

    @Test("Each row has what belongs to it: the kit, the form and dinner in its place")
    func rows() throws {
        let school = event("School", at(8, 45), minutes: 390, who: "Ella", notes: "Bring: PE kit\nSign: form")
        let choir = event("Choir", at(19)), swim = event("Swimming", at(16), who: "Percy")
        let needs = EventNeeds.needs(on: at(0), events: [school, choir, swim], facts: [], calendar: calendar)
        let dinner = HomeDinner(title: "Fish pie", note: "Out of the freezer by lunch", canSwap: true)
        let rows = HomeDayRows.rows([choir, school, swim], needs: needs, people: people, me: "Sam", dinner: dinner, now: at(7, 40), calendar: calendar)
        #expect(rows.map(\.id) == ["event-school", "event-swimming", "dinner", "event-choir"])
        guard case .event(_, let kit, let taking) = try #require(rows.first) else {
            Issue.record("The first row isn't school")
            return
        }
        #expect(kit.map(\.name) == ["PE kit", "Form to sign"] && taking == nil)
        // What is over goes, and dinner goes with the evening.
        #expect(HomeDayRows.rows([school, swim], dinner: dinner, now: at(17, 30), calendar: calendar).map(\.id) == ["dinner"])
        #expect(HomeDayRows.rows([], dinner: dinner, now: at(21), calendar: calendar).isEmpty)
        let term = event("Half term", at(0), minutes: 24 * 60, allDay: true)
        #expect(HomeDayRows.rows([swim, term], now: at(9), calendar: calendar).map(\.id) == ["event-half term", "event-swimming"])
    }

    @Test("Who is taking them, where a child and a grown-up are both on it")
    func taking() {
        func words(_ names: [String]) -> String? { HomeDayRows.taking(shared("Swimming", at(16), names), people: people, me: "Sam") }
        #expect(words(["Percy", "Robin"]) == "Robin is taking Percy")
        #expect(words(["Percy", "Sam"]) == "You're taking Percy")
        #expect(words(["Percy", "Ella", "Sam", "Robin"]) == "Sam and Robin are taking Percy and Ella")
        #expect(words(["Sam", "Robin"]) == "Sam and Robin" && words(["Percy"]) == nil && words([]) == nil)
    }

    @Test("What is ticked into the bag stays ticked for that day only")
    func kit() {
        let today = HomeDayNeed(eventID: "pe", name: "trainers", day: at(0)), nextWeek = HomeDayNeed(eventID: "pe", name: "trainers", day: at(0, day: 12))
        #expect(today.name == "Trainers")
        var ticks = KitTicks()
        ticks.set(today, true)
        #expect(ticks.isIn(today) && !ticks.isIn(nextWeek))
        ticks.set(today, false)
        #expect(!ticks.isIn(today) && ticks == KitTicks())
    }
}
