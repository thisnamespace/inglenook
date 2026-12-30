import Foundation
import Testing
@testable import InglenookCore

/// Calm evenings: when a phone goes quiet, what may still come, and the one line about tomorrow. Invented days.
@Suite("Evenings")
struct EveningTests {
    static let calendar = DayDetailsTests.calendar
    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date { MailDatesTests.date(y, m, d, h, min) }
    /// Wednesday 13 January 2027.
    static func tonight(_ h: Int, _ min: Int = 0) -> Date { date(2027, 1, 13, h, min) }

    static func event(_ id: String, _ title: String, _ start: Date, notes: String? = nil, who: String? = "Sam", allDay: Bool = false) -> FamilyEvent {
        DayDetailsTests.event(id, title, start, allDay: allDay, notes: notes, person: who)
    }

    // MARK: Quiet

    @Test func aFreshPhoneIsAsItWas() {
        let evening = Vault.fresh.daysThatMatter.evening
        #expect(evening == .standard && evening.quietFrom == 22 * 60 && evening.mayCome == .nothing && evening.tomorrowAt == nil)
        #expect(Vault.fresh.lockScreenSettings.evening == nil)
    }

    @Test func itMayBeEarlierAndNeverLater() {
        #expect(EveningSettings(quietFrom: 23 * 60).quietFrom == 22 * 60)
        #expect(EveningSettings(quietFrom: 3 * 60).quietFrom == 17 * 60)
        #expect(EveningSettings(tomorrowAt: 23 * 60 + 30).tomorrowAt == 22 * 60)
        #expect(EveningSettings.choices(EveningSettings.quietRange).first == 17 * 60 && EveningSettings.choices(EveningSettings.quietRange).last == 22 * 60)
        let early = EveningSettings(quietFrom: 20 * 60)
        #expect(!early.isQuiet(Self.tonight(19, 59), calendar: Self.calendar) && early.isQuiet(Self.tonight(20), calendar: Self.calendar))
        #expect(early.isQuiet(Self.tonight(6, 59), calendar: Self.calendar) && !early.isQuiet(Self.tonight(7), calendar: Self.calendar))
    }

    /// When a clash found at `now` is nudged.
    func fire(found now: Date, _ evening: EveningSettings, clashAt start: Date) throws -> Date {
        let events = [Self.event("a", "Swimming", start), Self.event("b", "Dentist", start.addingTimeInterval(600))]
        let plan = NudgeBuilder.plan(now: now, settings: NudgeSettings(newClash: true), briefing: BriefingSettings(level: .details, hour: 9), events: events,
                                     reminders: [], history: NudgeHistory(knownClashes: []), evening: evening, calendar: Self.calendar)
        return try #require(plan.nudges.first).fire
    }

    @Test func aNewClashWaitsOnceItIsQuiet() throws {
        let early = EveningSettings(quietFrom: 20 * 60), soon = Self.date(2027, 1, 14, 8, 30), seven = Self.date(2027, 1, 14, 7)
        // As it always was: at 21:00 it comes at once, from 22:00 it waits.
        #expect(try fire(found: Self.tonight(21), .standard, clashAt: soon) < Self.tonight(21, 5))
        #expect(try fire(found: Self.tonight(22), .standard, clashAt: soon) == seven)
        // Quiet from 20:00, it waits then too.
        #expect(try fire(found: Self.tonight(19, 59), early, clashAt: soon) < Self.tonight(20, 5))
        #expect(try fire(found: Self.tonight(20), early, clashAt: soon) == seven)
    }

    @Test func somethingBigTomorrowMayComeInTheEveningAndNeverInTheNight() throws {
        let big = EveningSettings(quietFrom: 20 * 60, mayCome: .bigTomorrow), soon = Self.date(2027, 1, 14, 8, 30), seven = Self.date(2027, 1, 14, 7)
        #expect(try fire(found: Self.tonight(21), big, clashAt: soon) < Self.tonight(21, 5))
        #expect(try fire(found: Self.tonight(22), big, clashAt: soon) == seven)
        #expect(try fire(found: Self.date(2027, 1, 14, 2), big, clashAt: soon) == seven)
    }

    /// The night's own safety, whatever is chosen: a clash before 08:00 is said in time.
    @Test func aClashBeforeEightStillComes() throws {
        for evening in [EveningSettings.standard, EveningSettings(quietFrom: 17 * 60), EveningSettings(quietFrom: 20 * 60, mayCome: .bigTomorrow)] {
            #expect(try fire(found: Self.tonight(23), evening, clashAt: Self.date(2027, 1, 14, 7, 30)) < Self.tonight(23, 5))
        }
    }

    @Test func theBackgroundCheckKeepsToItToo() throws {
        var vault = Vault()
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.briefing = BriefingSettings(level: .details, hour: 9)
        vault.nudges.newClash = true
        vault.nudgeHistory = NudgeHistory(knownClashes: [])
        vault.daysThatMatter.evening = EveningSettings(quietFrom: 20 * 60)
        let outside = try JSONDecoder().decode(LockScreenSettings.self, from: JSONEncoder().encode(vault.lockScreenSettings))
        #expect(outside.evening == vault.daysThatMatter.evening)
        let start = Self.date(2027, 1, 14, 8, 30)
        let events = [Self.event("a", "Swimming", start), Self.event("b", "Dentist", start.addingTimeInterval(600))]
        let plan = try #require(NudgeBuilder.background(now: Self.tonight(21), lockScreen: outside, events: events, calendar: Self.calendar))
        #expect(plan.nudges.first?.fire == Self.date(2027, 1, 14, 7))
        // Times and switches only.
        let kept = String(decoding: try JSONEncoder().encode(vault.daysThatMatter.evening), as: UTF8.self)
        #expect(!kept.contains("Swimming") && !kept.contains("Sam"))
        // Nothing outside with the briefing off.
        vault.briefing.level = .off
        #expect(vault.lockScreenSettings.evening == nil)
    }

    @Test func checkInsSetForTheEveningStillComeAndAreNamed() {
        let early = EveningSettings(quietFrom: 20 * 60)
        let morning = CheckIn(id: "a", subject: .own(question: "Tablets?"), start: 8 * 60, lastAsk: 9 * 60, created: Self.tonight(0))
        let bins = CheckIn(id: "b", subject: .own(question: "Bins?"), start: 20 * 60 + 30, lastAsk: 21 * 60, created: Self.tonight(0))
        let asksOn = CheckIn(id: "c", subject: .own(question: "Teeth?"), start: 19 * 60, lastAsk: 20 * 60 + 15, created: Self.tonight(0))
        #expect(early.stillAsk([morning, bins, asksOn]).map(\.id) == ["c", "b"])
        #expect(EveningSettings.standard.stillAsk([morning, bins, asksOn]).isEmpty)
    }

    // MARK: Tomorrow

    @Test func oneShortLineSaysWhatToGetReadyAndHowItStarts() {
        let events = [Self.event("s", "Swimming", Self.date(2027, 1, 14, 9), who: nil),
                      Self.event("b", "Ballet", Self.date(2027, 1, 14, 16), notes: "Wear: fairy outfit\nPay: £2"),
                      Self.event("t", "Tonight's film", Self.tonight(20))]
        #expect(TomorrowLine.text(evening: Self.tonight(20), events: events, level: .details, calendar: Self.calendar)
            == "To get ready: Ballet, fairy outfit, something to pay. Starts with Swimming at 09:00.")
        #expect(TomorrowLine.text(evening: Self.tonight(20), events: events, level: .summary, calendar: Self.calendar)
            == "2 things on, the first at 09:00. 1 thing to get ready.")
        #expect(TomorrowLine.text(evening: Self.tonight(20), events: events, level: .off, calendar: Self.calendar) == nil)
    }

    @Test func aQuietDayHasNoLineAtAll() {
        #expect(TomorrowLine.text(evening: Self.tonight(20), events: [], level: .details, calendar: Self.calendar) == nil)
        #expect(TomorrowLine.text(evening: Self.tonight(20), events: [Self.event("t", "Film", Self.tonight(20))], level: .details, calendar: Self.calendar) == nil)
        let fair = Self.event("f", "School fair", Self.date(2027, 1, 14), allDay: true)
        #expect(TomorrowLine.text(evening: Self.tonight(20), events: [fair], level: .details, calendar: Self.calendar) == "School fair.")
    }

    @Test func itIsHiddenAndTakenDownWithTheBriefing() {
        #expect(LockScreenItem(notificationID: LockScreenItem.tomorrowPrefix + "0") == .briefing)
        #expect(NotificationPreview.tomorrow.category == "inglenook.tomorrow")
        #expect(OutsideLevelChange(from: .details, to: .off).delivered(toRemove: [LockScreenItem.tomorrowPrefix + "1"]).count == 1)
    }

    @Test func onlyThoseWordsAreReadAloud() {
        #expect(HeardPart.read("Tell me about tomorrow") == .tomorrow && HeardPart.read("What about tomorrow?") == .tomorrow)
        #expect(HeardPart.read("What about tomorrow's swimming?") == nil && HeardPart.read("Tell me about the trip") == nil)
        for part in HeardPart.allCases { #expect(HeardPart.read(part.phrase) == part) }
    }

    @Test func itIsKeptAndEachPhoneHasItsOwn() throws {
        var vault = Vault()
        vault.daysThatMatter.evening = EveningSettings(quietFrom: 19 * 60, mayCome: .bigTomorrow, tomorrowAt: 19 * 60, readsTomorrow: true)
        let data = try JSONEncoder().encode(vault)
        #expect(try JSONDecoder().decode(Vault.self, from: data).daysThatMatter.evening == vault.daysThatMatter.evening)
        #expect(vault.forAnotherDevice().daysThatMatter.evening == .standard)
        #expect(vault.restoring(.fresh).daysThatMatter.evening == vault.daysThatMatter.evening)
    }
}
