import Foundation
import Testing
@testable import InglenookCore

/// Show the family as: the real event never reaches anyone else, in any of the ways events leave a phone. The clinic,
/// its place and its notes are canaries, and everything here is invented (rule 7).
@Suite("Show the family as")
struct FamilyCoverTests {
    static let calendar = DayDetailsTests.calendar
    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date { MailDatesTests.date(y, m, d, h, min) }

    static let start = date(2027, 1, 14, 11), now = date(2027, 1, 14, 8)
    static let canaries = ["fertility", "clinic", "mill lane", "results"]

    static func real(_ title: String = "Fertility clinic", at start: Date = start, id: String = "real") -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(1800), calendarID: "private", calendarTitle: "Private",
                    location: "9 Mill Lane", notes: "Ask about the results\nBring: results letter\nBe there by 10:45")
    }
    static func plain(_ title: String = "Doctor", at start: Date = start) -> FamilyEvent {
        FamilyEvent(id: "copy", title: title, start: start, end: start.addingTimeInterval(1800), calendarID: "family", calendarTitle: "Family")
    }
    static let lunch = FamilyEvent(id: "lunch", title: "Lunch at Gran's", start: start.addingTimeInterval(900), end: start.addingTimeInterval(4_500),
                                   calendarID: "family", calendarTitle: "Family")
    static let cover = FamilyCover(event: "real", eventCalendar: "private", copy: "copy", calendar: "family", words: "Doctor", start: start,
                                   end: start.addingTimeInterval(1800), isAllDay: false)

    static func vault(_ level: BriefingLevel = .details) -> Vault {
        var vault = Vault()
        vault.policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .calendar)
        vault.briefing = BriefingSettings(level: level)
        vault.personTags = ["private": "Sam", "family": "Sam"]
        vault.onlyMe = OnlyMe(calendars: ["private"])
        vault.daysThatMatter = DaysThatMatter(familyCalendar: "family", covers: FamilyCovers(items: [cover]))
        return vault
    }

    static func saysNothing(_ text: String, _ comment: Comment) {
        let lower = text.lowercased()
        for canary in canaries { #expect(!lower.contains(canary), comment) }
    }

    // MARK: What is written

    @Test func theFamilysEventIsANameAndATimeAndNothingElse() {
        for name in CoverName.choices + [.own("Out for an hour")] {
            #expect(CoverRules.problem(name, for: Self.real()) == nil)
            let draft = CoverRules.draft(name, for: Self.real())
            #expect(draft.title == name.words && draft.start == Self.start && draft.end == Self.start.addingTimeInterval(1800))
            #expect(draft.location == "" && draft.notes == "" && draft.person == nil && draft.alerts == [] && draft.repeats == .never)
            Self.saysNothing(String(describing: draft), "\(name.words)")
        }
    }

    @Test func yourOwnWordsMayNotGiveItAway() {
        for words in ["Clinic", "At the clinic", "Mill Lane", "Results", "fertility thing"] {
            #expect(CoverRules.problem(.own(words), for: Self.real()) != nil, "\(words)")
        }
        #expect(CoverRules.problem(.own("  "), for: Self.real()) != nil)
        #expect(CoverRules.problem(.own("Doctor's appointment"), for: Self.real("Doctor Ottilie, scan")) == nil)
        // Called that already, the two would be read as one event.
        #expect(CoverRules.problem(.doctor, for: Self.real("doctor")) != nil)
        #expect(CoverName(words: "Busy") == .busy && CoverName(words: "Out") == .own("Out"))
    }

    // MARK: Who sees what

    @Test func youSeeYoursAndEveryoneElseSeesTheirs() {
        let read = [Self.real(), Self.plain(), Self.lunch]
        let (own, shown) = Self.vault().daysThatMatter.covers.split(read)
        // Once on your own day, so it never clashes with itself.
        #expect(own.map(\.id) == ["real", "lunch"] && shown.map(\.id) == ["copy"])
        #expect(Self.vault().eventsForOthers(read).map(\.title) == ["Doctor", "Lunch at Gran's"])
        // From the two parts put together again, as the app holds them.
        #expect(Self.vault().eventsForOthers(own + shown).map(\.title) == ["Doctor", "Lunch at Gran's"])
        // With nothing of yours in the days read, theirs is an event like any other.
        #expect(Self.vault().daysThatMatter.covers.split([Self.plain()]).own.map(\.id) == ["copy"])
        #expect(Vault().eventsForOthers(read) == read)
    }

    @Test func noWayOutOfThePhoneHasTheRealOne() throws {
        let vault = Self.vault(), read = [Self.real(), Self.plain(), Self.lunch]
        var others = vault.eventsForOthers(read)
        for index in others.indices { others[index].person = "Sam" }
        let outside = vault.lockScreenSettings
        // The Board and its week, in the room.
        Self.saysNothing(String(describing: BoardDay.build(now: Self.now, events: others, reminders: [], people: ["Sam"], calendar: Self.calendar)), "Board")
        Self.saysNothing(String(describing: WeekBoard.build(days: [Self.calendar.startOfDay(for: Self.now)], now: Self.now, events: others,
                                                            clashes: ClashDetector.clashes(in: others), calendar: Self.calendar)), "week")
        // The widget and the Board on an iPad read the calendars themselves, without the private one.
        let unlocked = read.filter { !outside.onlyMe.contains($0.calendarID) }
        Self.saysNothing(String(describing: WidgetBoardBuilder.build(now: Self.now, events: unlocked, level: .details, calendar: Self.calendar)), "widget")
        Self.saysNothing(String(describing: DockedBoard.build(now: Self.now, settings: outside, events: read, calendar: Self.calendar)), "docked Board")
        // The briefing, Siri and every nudge.
        let briefing = try #require(BriefingBuilder.build(for: Self.now, events: others, level: .details, calendar: Self.calendar))
        Self.saysNothing(briefing.spoken, "briefing")
        #expect(briefing.spoken.contains("Doctor"))
        let plan = NudgeBuilder.plan(now: Self.date(2027, 1, 13, 12), settings: NudgeSettings(newClash: true), briefing: vault.briefing, events: others,
                                     reminders: [], history: NudgeHistory(knownClashes: []), calendar: Self.calendar)
        #expect(plan.nudges.count == 1 && plan.nudges[0].body.contains("Doctor"))
        Self.saysNothing(String(describing: plan), "nudges")
        // A leave-by time worked out for the real one has nobody to be said to.
        #expect(LeaveByPlanner.nudges(events: others, times: ["real": Self.start.addingTimeInterval(-1800)], level: .details, now: Self.now, calendar: Self.calendar).isEmpty)
        // A day that is shared, with its places.
        Self.saysNothing(DayShare.text(events: others, options: .init(day: Self.now, includePlaces: true, includeLeaveBy: true), calendar: Self.calendar), "shared day")
        // The small file outside the lock, and the home.
        Self.saysNothing(String(decoding: try JSONEncoder().encode(outside), as: UTF8.self), "outside the vault")
        let seen = HomeLinkSeen(events: others, reminders: [], meals: .empty, onlyMe: vault.onlyMe, readsCalendars: true, readsReminders: true,
                                now: Self.now, calendar: Self.calendar)
        let sent = HomeLinkBuilder.events(seen, calendars: ["private", "family"]).events
        #expect(sent.map(\.title).contains("Doctor"))
        Self.saysNothing(String(describing: sent), "home")
    }

    @Test func noBrainOffThisDeviceIsShownIt() {
        let vault = Self.vault()
        var items = vault.daysThatMatter.covers.split([Self.real(), Self.plain()]).own.map { event -> ContextItem in
            var item = event.contextItem(calendar: Self.calendar)
            item.onlyMe = vault.onlyMe.isPrivate(event)
            return item
        }
        for kind in BrainKind.allCases where kind.leavesDevice {
            #expect(ContextGate.filter(items, policy: vault.policy, brain: kind).isEmpty, "\(kind)")
        }
        #expect(ContextGate.filter(items, policy: vault.policy, brain: .onDevice).count == 1)
        // With Calendars off, not Apple's own either.
        items = ContextGate.filter(items, policy: AccessPolicy(), brain: .onDevice)
        #expect(items.isEmpty)
    }

    /// Given the same name afterwards, in Apple's Calendar, the two are read as one event. Its place and notes stay yours.
    @Test func givenTheSameNameLaterItStillGivesNothingAway() throws {
        let vault = Self.vault()
        let read = SameEvent.merge([Self.real("Doctor"), Self.plain(), Self.lunch])
        #expect(read.count == 2)
        let others = vault.eventsForOthers(read)
        Self.saysNothing(String(describing: others), "others")
        #expect(others.map(\.title) == ["Doctor", "Lunch at Gran's"])
        let mine = try #require(vault.daysThatMatter.covers.split(read).own.first)
        #expect(vault.onlyMe.isPrivate(mine) && mine.id == "real")
        // With nothing kept about them either, the shared copy goes without the private one's words.
        var forgotten = vault
        forgotten.daysThatMatter = .none
        var led = Self.real("Doctor")
        led.copies = [CalendarCopy(of: led), CalendarCopy(of: Self.plain())]
        let shared = forgotten.eventsForOthers([led])
        #expect(shared.map(\.id) == ["copy"])
        Self.saysNothing(String(describing: shared), "no cover")
    }

    /// Its calendar isn't Only me any more: the real one is still held back until the person has answered about it.
    @Test func itIsHeldBackEvenIfItsCalendarIsNoLongerPrivate() {
        var vault = Self.vault()
        vault.onlyMe = .none
        Self.saysNothing(String(describing: vault.eventsForOthers([Self.real(), Self.plain()])), "calendar opened")
    }

    @Test func aRepeatingOneIsHeldByItsDay() {
        var one = Self.cover
        one.event = "series#2027-01-14T11:00:00Z"
        one.isOneOfMany = true
        #expect(one.covers(Self.real(id: "series#2027-01-14T11:00:00Z")) && !one.covers(Self.real(id: "series#2027-01-21T11:00:00Z")))
        // A one-off is known by its identifier, whatever day it moves to.
        var single = Self.cover
        single.event = "one#2027-01-14T11:00:00Z"
        #expect(single.covers(Self.real(id: "one#2027-01-20T09:00:00Z")))
    }

    // MARK: In step

    static func here(_ start: Date, minutes: Double = 30) -> CoverRules.Seen { .here(start: start, end: start.addingTimeInterval(minutes * 60), isAllDay: false) }

    @Test func itMovesWithTheRealOneUnlessSomeoneChangedIt() {
        let later = Self.start.addingTimeInterval(7_200), other = Self.start.addingTimeInterval(-3_600)
        #expect(CoverRules.step(Self.cover, real: Self.here(Self.start), copy: Self.here(Self.start)) == .nothing)
        #expect(CoverRules.step(Self.cover, real: Self.here(later), copy: Self.here(Self.start)) == .move)
        #expect(CoverRules.step(Self.cover, real: Self.here(later), copy: Self.here(later)) == .settled)
        #expect(CoverRules.step(Self.cover, real: Self.here(later), copy: Self.here(other)) == .askToMove)
        // The family moved theirs, and yours hasn't changed: it is theirs to move.
        #expect(CoverRules.step(Self.cover, real: Self.here(Self.start), copy: Self.here(other)) == .nothing)
        // Left where it is once, it isn't asked about again until yours moves again.
        var left = Self.cover
        left.leftAt = later
        #expect(CoverRules.step(left, real: Self.here(later), copy: Self.here(Self.start)) == .nothing)
        #expect(CoverRules.step(left, real: Self.here(later.addingTimeInterval(600)), copy: Self.here(Self.start)) == .move)
    }

    @Test func aDeleteAlwaysWaitsAndNothingIsDoneOnAGuess() {
        #expect(CoverRules.step(Self.cover, real: .gone, copy: Self.here(Self.start)) == .askToRemove)
        #expect(CoverRules.step(Self.cover, real: Self.here(Self.start), copy: Self.here(Self.start), standsAlone: true) == .askToRemove)
        #expect(CoverRules.step(Self.cover, real: Self.here(Self.start), copy: .gone) == .forget)
        for seen in [CoverRules.Seen.cantTell, .gone, Self.here(Self.start)] {
            #expect(CoverRules.step(Self.cover, real: .cantTell, copy: seen) == .nothing)
            #expect(CoverRules.step(Self.cover, real: seen, copy: .cantTell) == .nothing)
        }
        // The delete itself is one that always asks, whatever the grant says (rule 4).
        #expect(ToolDescriptor.descriptor("calendar.delete")?.mayRunWithoutAsking == false)
    }

    // MARK: What is kept

    @Test func theVaultKeepsWhichStandsForWhichAndNeverTheRealWords() throws {
        let vault = Self.vault()
        let data = try JSONEncoder().encode(vault)
        Self.saysNothing(String(decoding: try JSONEncoder().encode(vault.daysThatMatter), as: UTF8.self), "vault")
        #expect(try JSONDecoder().decode(Vault.self, from: data).daysThatMatter == vault.daysThatMatter)
        var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for value in [nil, "later", ["covers": ["items": [["id": 7]]]]] as [Any?] {
            old["daysThatMatter"] = value
            let opened = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: old))
            #expect(opened.daysThatMatter == .none)
        }
    }

    @Test func itBelongsToThisDevice() throws {
        let vault = Self.vault()
        #expect(vault.forAnotherDevice().daysThatMatter.covers.items.isEmpty)
        #expect(vault.restoring(.fresh).daysThatMatter.covers == vault.daysThatMatter.covers)
        for (section, data) in try vault.ownDeviceRecords() {
            #expect(!String(decoding: data, as: UTF8.self).contains("Doctor"), "\(section)")
        }
    }

    @Test func theFamilyIsNeverSentIt() {
        let found = FamilyConversationCheck.privateThings(events: [Self.real()], onlyMe: Self.vault().onlyMe)
        #expect(found.contains { $0.reason == .onlyMe })
    }

    /// Every screen for others reads `Vault.eventsForOthers`, which knows about these. One that went back to the
    /// calendars marked Only me alone would show the plain event twice or the real one.
    @Test func everyScreenForOthersGoesTheSameWay() throws {
        let allowed = ["AppModel+OnlyMe.swift": 1, "AppModel+DockedBoard.swift": 2]
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared"]) {
            let name = URL(fileURLWithPath: file.path).lastPathComponent
            let count = file.source.components(separatedBy: "onlyMe.forOthers(").count - 1
            #expect(count == allowed[name] ?? 0, "\(name) should read eventsForOthers")
        }
    }
}
