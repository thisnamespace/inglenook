import Foundation
import Testing
@testable import InglenookCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// The quiet inbox for "Save for Inglenook" (Michael's decision of 26 Dec 2026). Invented text only (rule 7).

@Suite("Quiet inbox")
struct QuietInboxTests {
    let key = CaptureInbox.newPrivateKey()
    let folder: QuietInboxFolder
    let now = Date()

    init() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("quiet-inbox-\(UUID().uuidString)")
        folder = QuietInboxFolder(root: root)
        try folder.capture.publish(key.publicKey)
    }

    @Test func savedWithoutTheAppAndOnlyTheVaultsKeyOpensIt() throws {
        #expect(folder.put(text: "Swimming kit for Friday", now: now) == nil)
        let file = try #require(folder.waiting().first)
        let sealed = try Data(contentsOf: file.url)
        #expect(!String(decoding: sealed, as: UTF8.self).contains("Swimming"))
        #expect((try? CaptureInbox.open(sealed, with: CaptureInbox.newPrivateKey())) == nil)
        let read = folder.drain(with: key, now: now)
        #expect(read.items.map(\.text) == ["Swimming kit for Friday"])
        #expect(folder.waiting().isEmpty, "deleted once read")
    }

    @Test func capturedOffKeepsNothing() throws {
        folder.capture.erase()
        #expect(folder.put(text: "Bin day moved", now: now) == .captureOff)
        #expect(folder.waiting().isEmpty)
    }

    @Test func upToFiftyThenTheMissedAreCounted() throws {
        for index in 0..<50 { #expect(folder.put(text: "Note \(index)", now: now) == nil) }
        #expect(folder.put(text: "Note 50", now: now) == .full)
        #expect(folder.put(text: "Note 51", now: now) == .full)
        #expect(folder.missed() == 2)
        let read = folder.drain(with: key, now: now)
        #expect(read.items.count == 50)
        #expect(read.missed == 2)
        #expect(QuietInbox.missedLine(read.missed) == "2 things couldn't be saved because the inbox was full.")
        #expect(folder.missed() == 0)
        // The count file holds a number and nothing else.
        #expect(folder.put(text: "After", now: now) == nil)
    }

    @Test func deletedUnreadAfterThreeDays() {
        #expect(folder.put(text: "Parents' evening form", now: now) == nil)
        #expect(folder.deleteExpired(now: now.addingTimeInterval(2.9 * 86_400)) == 0)
        #expect(folder.deleteExpired(now: now.addingTimeInterval(3 * 86_400 + 60)) == 1)
        #expect(folder.drain(with: key, now: now.addingTimeInterval(3 * 86_400 + 60)).items.isEmpty)
    }

    @Test func aSettingForLessNeverMore() throws {
        #expect(QuietInbox.Limits(maxItems: 500, days: 30) == .standard)
        for index in 0..<12 { _ = folder.put(text: "Item \(index)", now: now.addingTimeInterval(TimeInterval(index))) }
        try folder.setLimits(QuietInbox.Limits(maxItems: 10, days: 1), now: now)
        #expect(folder.waiting().count == 10, "what no longer fits goes")
        #expect(folder.limits() == QuietInbox.Limits(maxItems: 10, days: 1))
        #expect(folder.deleteExpired(now: now.addingTimeInterval(86_400 + 60)) == 10)
    }

    @Test func securityCodesAreNeverSealed() {
        #expect(folder.put(text: "Your verification code is 482913. Don't share this code.", now: now) == .securityCode)
        #expect(folder.put(text: "Meet at 1830 by the gate", now: now) == nil)
        #expect(folder.waiting().count == 1)
    }

    @Test func oneCountOnlyNotificationADay() throws {
        let calendar = Calendar(identifier: .gregorian)
        #expect(folder.noticeIfDue(now: now, calendar: calendar) == nil, "nothing waiting")
        _ = folder.put(text: "Dentist letter", now: now)
        _ = folder.put(text: "Club fees", now: now)
        let text = try #require(folder.noticeIfDue(now: now, calendar: calendar))
        #expect(text == "2 things are saved for Inglenook.")
        #expect(!text.contains("Dentist") && !text.contains("Club"))
        #expect(folder.noticeIfDue(now: now.addingTimeInterval(60), calendar: calendar) == nil, "once a day")
        #expect(folder.noticeIfDue(now: now.addingTimeInterval(86_400), calendar: calendar) == "2 things are saved for Inglenook.")
    }

    @Test func switchingCaptureOffDeletesItAll() throws {
        _ = folder.put(text: "Library books due", now: now)
        try folder.setLimits(QuietInbox.Limits(maxItems: 20, days: 2), now: now)
        folder.capture.erase()
        #expect(folder.waiting().isEmpty)
        #expect(folder.limits() == .standard)
        #expect(folder.capture.publicKey() == nil)
    }

    @Test func theActionIsToldWhyAndNeverWhatItSaid() {
        for refusal in [QuietInbox.Refusal.captureOff, .empty, .full, .securityCode, .notWritten, .paymentsOff, .noAmount] {
            #expect(!refusal.message.isEmpty)
            #expect(!refusal.message.contains("\u{2014}"))
        }
    }
}

@Suite("Quiet inbox: more than Capture reads at once")
struct QuietInboxRoomTests {
    @Test func whatDoesNotFitStaysSealedForNextTime() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let key = CaptureInbox.newPrivateKey()
        try CaptureInboxFolder(root: root).publish(key.publicKey)
        let inbox = QuietInboxFolder(root: root)
        let now = Date()
        for number in 1...3 {
            #expect(inbox.put(text: "Swimming on Friday, note \(number). " + String(repeating: "Bring a towel. ", count: 20), now: now) == nil)
        }
        let first = inbox.drain(with: key, now: now, mostCharacters: 400)
        #expect(first.items.count == 1)
        #expect(inbox.waiting().count == 2)
        // Even with no room, one is read, so it never sticks.
        #expect(inbox.drain(with: key, now: now, mostCharacters: 0).items.count == 1)
        #expect(inbox.drain(with: key, now: now).items.count == 1)
        #expect(inbox.waiting().isEmpty)
    }
}
