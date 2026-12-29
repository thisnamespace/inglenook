import Foundation
import Testing
@testable import InglenookCore

/// Check-ins on a person's own devices: one asks, all of them know the answer. Invented names only (rule 7).
@Suite struct CheckInDevicesTests {
    typealias Device = OwnDevicesTests.Device

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    static func at(_ hour: Int, _ minute: Int = 0, day: Int = 5) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }

    static func fish(medication: Bool = false) -> CheckIn {
        CheckIn(id: "fish", subject: .own(question: "Have you fed the fish?"), start: 8 * 60, lastAsk: 11 * 60,
                isMedication: medication, created: at(7, day: 4))
    }

    /// As the app does: take on what no device asks yet, then sync, until neither has anything to send.
    static func settle(_ phone: inout Device, _ pad: inout Device) async throws {
        for _ in 0..<2 {
            phone.vault.claimCheckIns()
            try await phone.sync()
            pad.vault.claimCheckIns()
            try await pad.sync()
        }
        try await phone.sync()
        let first = try await phone.sync().sends.isEmpty
        let second = try await pad.sync().sends.isEmpty
        #expect(first)
        #expect(second)
    }

    static func pair(medication: Bool = false) async throws -> (FakePrivateZone, Device, Device) {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await OwnDevicesTests.inStep(zone)
        phone.vault.checkIns = [fish(medication: medication)]
        try await settle(&phone, &pad)
        return (zone, phone, pad)
    }

    @Test func theDeviceThatMadeItAsksAndTheOtherShowsIt() async throws {
        var (_, phone, pad) = try await Self.pair()
        #expect(phone.vault.asksHere(phone.vault.checkIns[0]))
        #expect(pad.vault.checkIns.map(\.id) == ["fish"])
        #expect(!pad.vault.asksHere(pad.vault.checkIns[0]))
        #expect(pad.vault.deviceThatAsks(pad.vault.checkIns[0]) == "Sam's iPhone")
        #expect(phone.vault.deviceThatAsks(phone.vault.checkIns[0]) == nil)

        // Handed over, and then asked everywhere.
        pad.vault.checkIns[0].asksOn = pad.state.deviceID.uuidString
        try await Self.settle(&phone, &pad)
        #expect(!phone.vault.asksHere(phone.vault.checkIns[0]))
        #expect(pad.vault.asksHere(pad.vault.checkIns[0]))
        phone.vault.checkIns[0].asksOn = CheckIn.everyDevice
        try await Self.settle(&phone, &pad)
        #expect(phone.vault.asksHere(phone.vault.checkIns[0]))
        #expect(pad.vault.asksHere(pad.vault.checkIns[0]))
        #expect(phone.vault.checkIns[0].asksOn == CheckIn.everyDevice)
    }

    @Test func oneDeviceByItselfAsksEverything() {
        var vault = Vault()
        vault.checkIns = [Self.fish()]
        let changed = vault.claimCheckIns()
        #expect(!changed)
        #expect(vault.checkIns[0].asksOn == nil)
        #expect(vault.asksHere(vault.checkIns[0]))
        // Given to a device it is no longer in step with, as after an encrypted copy is restored.
        vault.checkIns[0].asksOn = UUID().uuidString
        #expect(vault.asksHere(vault.checkIns[0]))
        #expect(vault.deviceThatAsks(vault.checkIns[0]) == nil)
    }

    @Test func aCheckInNeverGoesQuietWhenItsDeviceIsTakenOut() async throws {
        var (_, phone, pad) = try await Self.pair()
        pad.vault.checkIns.append(CheckIn(id: "plants", subject: .own(question: "Have you watered the plants?"), start: 9 * 60,
                                          lastAsk: 10 * 60, created: Self.at(7, day: 4)))
        try await Self.settle(&phone, &pad)
        let plants = try #require(phone.vault.checkIns.first { $0.id == "plants" })
        #expect(!phone.vault.asksHere(plants))
        try phone.vault.ownDevices!.remove(pad.state.deviceID)
        // At once, before anything is sent.
        #expect(phone.vault.asksHere(plants))
        try await phone.sync()
        phone.vault.claimCheckIns()
        #expect(phone.vault.checkIns.allSatisfy { $0.asksOn == phone.state.deviceID.uuidString })
    }

    @Test func anAnswerOnOneCountsOnBothAndTodaysAsksStayWhereTheyRing() async throws {
        var (_, phone, pad) = try await Self.pair(medication: true)
        let calendar = Self.calendar, now = Self.at(9)
        let checkIn = pad.vault.checkIns[0]
        phone.vault.checkInLog.noteAsks([Self.at(9, 20)], for: checkIn, now: now, calendar: calendar)
        try pad.vault.checkInLog.answer(.done(at: now), for: checkIn, now: now, calendar: calendar)
        try await Self.settle(&phone, &pad)
        #expect(phone.vault.checkInLog.state(of: checkIn, on: now, now: now, calendar: calendar) == .done(at: now))
        #expect(phone.vault.checkInLog.open.count == 1)
        #expect(pad.vault.checkInLog.open.isEmpty)
        // A medication check-in done on one can't be done again on the other.
        #expect(throws: CheckInError.alreadyDone) {
            try phone.vault.checkInLog.answer(.done(at: now), for: checkIn, now: now, calendar: calendar)
        }
        // Undone on one, undone on both.
        phone.vault.checkInLog.undo(checkIn, now: now, calendar: calendar)
        try await Self.settle(&phone, &pad)
        #expect(pad.vault.checkInLog.entries.isEmpty)
    }

    @Test func anAnswerBeatsNotMarkedAndTheFirstAnswerStands() async throws {
        for padFirst in [true, false] {
            var (zone, phone, pad) = try await Self.pair()
            let calendar = Self.calendar, checkIn = pad.vault.checkIns[0]
            await zone.setOffline("Sam's iPad", true)
            // Done on the iPad while apart. The iPhone heard nothing and closed the day.
            try pad.vault.checkInLog.answer(.done(at: Self.at(9)), for: checkIn, now: Self.at(9), calendar: calendar)
            phone.vault.checkInLog.close(checkIns: phone.vault.checkIns, now: Self.at(12), calendar: calendar)
            #expect(phone.vault.checkInLog.entry("fish", day: "2027-01-05")?.outcome == .notMarked)
            if !padFirst { try await phone.sync() }
            await zone.setOffline("Sam's iPad", false)
            try await pad.sync()
            try await Self.settle(&phone, &pad)
            for vault in [phone.vault, pad.vault] {
                #expect(vault.checkInLog.entry("fish", day: "2027-01-05")?.outcome == .done)
                #expect(vault.checkInLog.entry("fish", day: "2027-01-05")?.at == Self.at(9))
                #expect(vault.checkInLog.entries.filter { $0.day == "2027-01-05" }.count == 1)
            }
        }
        var (zone, phone, pad) = try await Self.pair()
        let checkIn = pad.vault.checkIns[0]
        await zone.setOffline("Sam's iPad", true)
        try pad.vault.checkInLog.answer(.done(at: Self.at(9)), for: checkIn, now: Self.at(9), calendar: Self.calendar)
        try phone.vault.checkInLog.answer(.skip(at: Self.at(10)), for: checkIn, now: Self.at(10), calendar: Self.calendar)
        try await phone.sync()
        await zone.setOffline("Sam's iPad", false)
        try await Self.settle(&phone, &pad)
        for vault in [phone.vault, pad.vault] {
            #expect(vault.checkInLog.entry("fish", day: "2027-01-05")?.outcome == .done)
            #expect(vault.checkInLog.entry("fish", day: "2027-01-05")?.at == Self.at(9))
        }
    }

    @Test func aDayPutRightLaterIsKept() async throws {
        var (zone, phone, pad) = try await Self.pair()
        let checkIn = pad.vault.checkIns[0], calendar = Self.calendar
        phone.vault.checkInLog.close(checkIns: phone.vault.checkIns, now: Self.at(12), calendar: calendar)
        try await Self.settle(&phone, &pad)
        #expect(pad.vault.checkInLog.entry("fish", day: "2027-01-05")?.outcome == .notMarked)
        await zone.setOffline("Sam's iPad", true)
        try pad.vault.checkInLog.correct(checkIn, day: Self.at(9), doneAt: Self.at(9, 30), now: Self.at(9, day: 6), calendar: calendar)
        phone.vault.checkInLog.annotate("fish", day: "2027-01-05", note: "Away that morning", planned: nil)
        try await phone.sync()
        await zone.setOffline("Sam's iPad", false)
        try await Self.settle(&phone, &pad)
        for vault in [phone.vault, pad.vault] {
            let entry = vault.checkInLog.entry("fish", day: "2027-01-05")
            #expect(entry?.outcome == .done)
            #expect(entry?.addedLater == true)
            #expect(entry?.note == "Away that morning")
        }
    }

    @Test func aCheckInSavedBeforeThisStillLoads() throws {
        let data = try JSONEncoder().encode(Self.fish())
        #expect(!String(decoding: data, as: UTF8.self).contains("asksOn"))
        #expect(try JSONDecoder().decode(CheckIn.self, from: data).asksOn == nil)
    }
}
