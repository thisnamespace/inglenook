import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Testing
@testable import InglenookCore

// Security codes are never kept (Michael's decision of 26 Dec 2026). Every message here is invented
// (rule 7), and none is a real code.

@Suite("Security codes")
struct SecurityCodesTests {
    @Test(arguments: [
        "Your verification code is 4821",
        "482913 is your Inglenook test code. Don't share this code with anyone.",
        "Your code: 48 29 13",
        "Use 482-913 to sign in",
        "Your one-time passcode is 1234 5678",
        "Login code 90817263",
        "Enter A7K-9QX to verify your email",
        "Your PIN is 7351",
        "G-482913 is your verification code",
        "Do not share this code. We will never ask for it: X4Y7Z2",
        "don't share this code",
        "Your OTP is 552211",
        "Reset your password: https://accounts.example.com/reset?token=abc",
        "Tap to sign in: https://example.com/magic/abc123",
        "Someone tried to sign in. Was this you?",
        "Example Bank: approve this payment of £24.99 in your banking app",
        "Example Bank will never ask you for your full card details. Suspicious activity on card ending 1234",
        "Your security code for the parcel locker is 3390",
        "the door code is 4821"
    ])
    func aSecurityMessageIsDroppedWhole(message: String) {
        #expect(SecurityCodes.isSecurityMessage(message))
        #expect(SecurityCodes.kept(message) == nil)
    }

    @Test(arguments: [
        "meet at 1830 by the swings",
        "Call me on 07700 900123 when you're out",
        "The wellies were £24.99 at Argos",
        "Booking reference ABC123 for Saturday at 10",
        "Your booking code is ZX81QA, see you on the 14th",
        "Promo code SAVE20 at the checkout",
        "Dress code is smart casual",
        "Postcode LS6 2QT, parking round the back",
        "Swimming moved to 1715 on Thursday, bring goggles",
        "Party for Isla on 14/03 from 2 till 4, RSVP by 7 March",
        "Order 20261225 has been dispatched",
        "Room 1204 at the Example Hotel",
        "Tax code 1257L on the letter",
        "Flight EZY1234 lands at 0845"
    ])
    func anOrdinaryMessageIsKept(message: String) {
        #expect(!SecurityCodes.isSecurityMessage(message), "\(message)")
        #expect(SecurityCodes.kept(message) == message)
    }

    @Test func aChatLosesOnlyTheMessageWithACode() {
        let chat = """
        [24/12/2026, 18:02] Sam: Swimming moved to Thursday at 5
        [24/12/2026, 18:03] Rose: OK, I'll bring the goggles
        [24/12/2026, 18:05] Sam: Your code is 482913, can you read it to me
        for the parcel app
        [24/12/2026, 18:06] Rose: Party on Saturday at 2
        """
        let kept = SecurityCodes.kept(chat)
        #expect(kept == """
        [24/12/2026, 18:02] Sam: Swimming moved to Thursday at 5
        [24/12/2026, 18:03] Rose: OK, I'll bring the goggles
        [24/12/2026, 18:06] Rose: Party on Saturday at 2
        """)
        // A screenshot of a chat reads as "Name: words" lines.
        let screenshot = "Sam: Swimming on Thursday\nRose: Your verification code is 4821\nSam: Party at 2"
        #expect(SecurityCodes.kept(screenshot) == "Sam: Swimming on Thursday\nSam: Party at 2")
        // A chat of only codes keeps nothing.
        #expect(SecurityCodes.kept("Sam: code 4821\nRose: PIN 1234") == nil)
    }

    @Test func nothingWithACodeIsSealed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = CaptureInboxFolder(root: root)
        let key = CaptureInbox.newPrivateKey()
        try folder.publish(key.publicKey)
        // The real clock: the inbox dates its files by it.
        let now = Date()

        let refused = CaptureInbox.Item.prepare(kind: .text, text: "Your verification code is 4821", link: nil, sharedAt: now)
        #expect(refused == .failure(.securityCode))
        #expect(CaptureInbox.Item.make(kind: .image, text: "Your code is 4821", link: nil, sharedAt: now) == nil)
        // A sign-in link drops the whole share, words and all.
        #expect(CaptureInbox.Item.prepare(kind: .link, text: "Party on Saturday", link: "https://example.com/login?token=abc",
                                          sharedAt: now) == .failure(.securityCode))
        // An item made some other way is still checked where it is sealed.
        let sneaked = CaptureInbox.Item(kind: .text, text: "Your OTP is 552211", link: nil, sharedAt: now)
        #expect(folder.put(sneaked, now: now) == .securityCode)
        #expect(folder.waiting().isEmpty)

        let ordinary = try CaptureInbox.Item.prepare(kind: .text, text: "meet at 1830 by the swings", link: nil, sharedAt: now).get()
        #expect(folder.put(ordinary, now: now) == nil)
        #expect(folder.drain(with: key, now: now).map(\.text) == ["meet at 1830 by the swings"])
        #expect(CaptureInbox.Problem.securityCode.message.contains("didn't keep it"))
    }

    @Test func shortcutsReadersBrainsAndMailSkipCodes() throws {
        #expect(CaptureHandover.make(text: "Your code is 4821", file: nil) == .failure(.securityCode))
        #expect(try CaptureHandover.make(text: "Sam: Party at 2\nRose: PIN 4821", file: nil).get().text == "Sam: Party at 2")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        #expect(CaptureReader.read("Your code for Saturday 14 March is 4821", now: now, calendar: calendar).isEmpty)
        #expect(CaptureBrain.onDeviceText("Your code is 4821", characterLimit: 100, now: now, calendar: calendar).isEmpty)

        let mail = MailSummary(id: "m1", fromAddress: "no-reply@bank.example.com", subject: "Your one-time passcode",
                               date: now, snippet: "Use 552211 to approve the payment")
        #expect(mail.isSecurityMessage)
        let item = mail.contextItem(when: "today")
        #expect(item.detail == nil)
        #expect(!item.title.contains("passcode"))
        let ordinary = MailSummary(id: "m2", fromAddress: "office@school.example.com", subject: "Nativity on 18 December",
                                   date: now, snippet: "Doors open at 1400")
        #expect(!ordinary.isSecurityMessage)
    }
}
