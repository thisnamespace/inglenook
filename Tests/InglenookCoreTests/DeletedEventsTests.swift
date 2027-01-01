import Foundation
@testable import InglenookCore
import Testing

/// An event deleted in Inglenook can be put back for 30 days (1 Jan 2027). Names and dates are invented.
@Suite("Recently deleted events") struct DeletedEventsTests {
    static let calendar = SpokenYesTests.calendar
    static let london = TimeZone(identifier: "Europe/London")!

    static func at(_ month: Int, _ day: Int, _ hour: Int = 9, year: Int = 2027, in zone: TimeZone = london) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    static func dentist(_ title: String = "Dentist", deleted: Date = at(1, 1), _ change: (inout DeletedEvent) -> Void = { _ in }) -> DeletedEvent {
        var event = DeletedEvent(title: title, calendarID: "family", calendarName: "Family", start: at(1, 8), end: at(1, 8, 10),
                                 timeZoneID: "Europe/London", readInZoneID: "Europe/London", deletedAt: deleted)
        change(&event)
        return event
    }

    @Test func keepsEverythingAndReadsItBack() throws {
        let whole = Self.dentist {
            $0.location = "4 Thimble Row"
            $0.place = KeptPlaceOnMap(name: "4 Thimble Row", latitude: 51.5, longitude: -0.1, radius: 100)
            $0.notes = "Bring the form"
            $0.url = "https://dentist.example"
            $0.alarms = [.before(seconds: 900), .at(Self.at(1, 7)), .place(name: "Home", latitude: 1, longitude: 2, radius: 50, arriving: false), .unknown]
            $0.availability = 1
            $0.hadGuests = true
            $0.wasOneOfSeries = true
            $0.ownerProfile = UUID()
        }
        var vault = Vault.fresh
        vault.deletedEvents.keep(whole)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.deletedEvents.items == [whole] && back.deletedEvents[whole.id] == whole)
        vault.deletedEvents.remove(whole.id)
        #expect(vault.deletedEvents == .empty)
    }

    @Test func goesAfterThirtyDaysAndNotBefore() {
        var kept = DeletedEvents.empty
        let event = Self.dentist()
        kept.keep(event)
        #expect(DeletedEvents.goes(event, calendar: Self.calendar) == Self.at(1, 31))
        kept.tidy(now: Self.at(1, 31).addingTimeInterval(-1), calendar: Self.calendar)
        #expect(kept.items.count == 1)
        kept.tidy(now: Self.at(1, 31), calendar: Self.calendar)
        #expect(kept == .empty)
    }

    @Test func aClockPutBackDoesNotKeepOneForEver() {
        var kept = DeletedEvents.empty
        kept.keep(Self.dentist(deleted: Self.at(1, 1, year: 2031)))
        kept.tidy(now: Self.at(1, 1), calendar: Self.calendar)
        #expect(kept.items.map(\.deletedAt) == [Self.at(1, 1)])
        kept.tidy(now: Self.at(2, 1), calendar: Self.calendar)
        #expect(kept == .empty)
    }

    @Test func keepsTheNewestFiveHundred() {
        var kept = DeletedEvents.empty
        for number in 1...(DeletedEvents.most + 3) { kept.keep(Self.dentist("Dentist \(number)")) }
        #expect(kept.items.count == 500 && kept.newestFirst.first?.title == "Dentist 503" && kept.newestFirst.last?.title == "Dentist 4")
    }

    @Test func oneUnreadableEntryLosesNoOther() throws {
        var vault = Vault.fresh
        vault.deletedEvents.keep(Self.dentist())
        vault.deletedEvents.keep(Self.dentist("Football") { $0.alarms = [.before(seconds: 60)] })
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        var kept = try #require(json["deletedEvents"] as? [String: Any]), items = try #require(kept["items"] as? [[String: Any]])
        items[0]["start"] = "soon"
        // An alert only a newer version knows is said to be lost, and the event stays.
        items[1]["alarms"] = [["moonrise": ["nights": 2]]]
        kept["items"] = items
        json["deletedEvents"] = kept
        let left = try opened().deletedEvents.items
        #expect(left.map(\.title) == ["Football"] && left.first?.alarms == [.unknown])
        json["deletedEvents"] = "none"
        #expect(try opened().deletedEvents == .empty)
        json["deletedEvents"] = nil
        #expect(try opened().deletedEvents == .empty)
    }

    @Test func saysWhatCannotComeBack() {
        #expect(DeletedEvents.lostLines(for: Self.dentist()) == [DeletedEvents.fileLost])
        let most = Self.dentist {
            $0.hadGuests = true
            $0.wasOneOfSeries = true
            $0.alarms = [.unknown]
        }
        #expect(DeletedEvents.lostLines(for: most) == [DeletedEvents.guestsLost, DeletedEvents.repeatLost, DeletedEvents.alertLost, DeletedEvents.fileLost])
        #expect(DeletedEvents.question([Self.dentist()], canKeep: true) == "It goes to Recently deleted for 30 days. " + DeletedEvents.fileLost)
        #expect(DeletedEvents.question([most], canKeep: true).hasPrefix("Only this one goes to Recently deleted"))
        // Said once for two copies of it.
        #expect(DeletedEvents.question([Self.dentist(), Self.dentist()], canKeep: true) == "What you delete goes to Recently deleted for 30 days. " + DeletedEvents.fileLost)
        #expect(DeletedEvents.question([Self.dentist()], canKeep: false) == DeletedEvents.noCopy && DeletedEvents.question([], canKeep: true) == DeletedEvents.noCopy)
        #expect(DeletedEvents.question(count: 2, canKeep: true).hasPrefix("They go to Recently deleted") && DeletedEvents.question(count: 501, canKeep: true).contains("last 500"))
        #expect(DeletedEvents.question(count: 2, canKeep: false).contains("can't be put back"))
    }

    @Test func saysWhereItWent() {
        #expect(DeletedEvents.said("Deleted Dentist", kept: 1, of: 1) == "Deleted Dentist. It's in Recently deleted for 30 days.")
        #expect(DeletedEvents.said("Deleted Dentist in 2 calendars.", kept: 2, of: 2) == "Deleted Dentist in 2 calendars. They're in Recently deleted for 30 days.")
        #expect(DeletedEvents.said("Deleted 3 events.", kept: 1, of: 3) == "Deleted 3 events. 1 of them is in Recently deleted for 30 days.")
        #expect(DeletedEvents.said("Deleted Dentist", kept: 0, of: 1).contains("couldn't keep a copy"))
        #expect(DeletedEvents.said("Deleted Dentist", kept: 0, of: 0) == "Deleted Dentist")
    }

    /// Deleted in London and put back in New York: an all-day event stays on its day, and one with a time zone at its moment.
    @Test func anAllDayEventKeepsItsDayInAnotherTimeZone() {
        let newYork = TimeZone(identifier: "America/New_York")!
        let birthday = Self.dentist {
            $0.isAllDay = true
            $0.timeZoneID = nil
            $0.start = Self.at(7, 8, 0)
            $0.end = Self.at(7, 9, 0).addingTimeInterval(-1)
        }
        #expect(birthday.times(in: newYork).start == Self.at(7, 8, 0, in: newYork))
        #expect(birthday.times(in: newYork).end == Self.at(7, 9, 0, in: newYork).addingTimeInterval(-1))
        #expect(birthday.times(in: Self.london) == (birthday.start, birthday.end))
        #expect(Self.dentist { $0.timeZoneID = nil }.times(in: newYork).start == Self.at(1, 8, in: newYork))
        #expect(Self.dentist().times(in: newYork).start == Self.at(1, 8))
    }

    @Test func neverLeavesInACopyOrASync() throws {
        var vault = Vault.fresh
        vault.deletedEvents.keep(Self.dentist("CANARY"))
        #expect(vault.forAnotherDevice().deletedEvents == .empty && vault.restoring(.fresh).deletedEvents == vault.deletedEvents)
        #expect(Vault.fresh.restoring(vault).deletedEvents == .empty)
        vault.briefing = BriefingSettings(level: .details)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let devices = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!outside.contains("CANARY") && !devices.contains("CANARY") && OwnDeviceSection(rawValue: "deletedEvents") == nil)
    }

    /// The copy is on the disk before the calendar changes, and an event is back before its copy goes.
    @Test func theAppKeepsFirstAndLetsGoLast() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+DeletedEvents.swift")
        func inOrder(_ function: String, _ steps: [String]) throws {
            let body = try #require(OutsideClearingSourceTests.body(of: function, in: app), "\(function)")
            var from = body.startIndex
            for step in steps {
                let found = try #require(body.range(of: step, range: from..<body.endIndex), "\(function) \(step)")
                from = found.upperBound
            }
        }
        try inOrder("    func keepBeforeDeleting(", ["sources.keptCopy(", "deletedEvents.keep(", "saveNow()", "saveProblem == nil", "dropKept(", "throw NoCopyKept()"])
        try inOrder("    func deleteOneEvent(", ["keepingCopy(", "sources.deleteEvent("])
        try inOrder("    func keepingCopy(", ["keepBeforeDeleting(", "try delete()", "dropKept("])
        try inOrder("    func deleteSeveralEvents(", ["keepBeforeDeleting(", "sources.deleteEvents(", "dropKept("])
        try inOrder("    func putBack(", ["sources.restore(", "deletedEvents.remove("])
        // No other way to a delete of an event goes round it.
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        #expect(!model.contains("sources.deleteEvent(") && !model.contains("sources.deleteEvents("))
    }
}
