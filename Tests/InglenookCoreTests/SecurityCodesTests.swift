import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Testing
@testable import InglenookCore

// Security codes are never kept (Michael's decisions of 26 Dec 2026): only the line with one goes.
// Every message and letter here is invented (rule 7), and none is a real code.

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
        "the door code is 4821",
        "Your code is 2027"
    ])
    func aLineWithACodeGoes(message: String) {
        #expect(SecurityCodes.isSecurityLine(message), "\(message)")
        #expect(SecurityCodes.isSecurityMessage(message))
        #expect(SecurityCodes.kept(message) == nil)
        #expect(SecurityCodes.screen(message).leftOut == 1)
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
    func anOrdinaryLineIsKept(message: String) {
        #expect(!SecurityCodes.isSecurityMessage(message), "\(message)")
        #expect(SecurityCodes.kept(message) == message)
    }

    /// Twenty invented school letters. Every date, time, phone number, reference, price and room
    /// stays; only a line with a real one-time code goes.
    static let letters: [(letter: String, codeLines: [String])] = [
        ("""
        Example Primary School, 12 Elm Road, Testford TE1 2AB. Tel: 0113 496 0000
        Dear Parents, Year 4 trip to the Science Museum on Thursday 15 January 2027.
        Coaches leave at 08:45 and return by 15:30. The cost is £12.50, paid on ParentPay by 9 January.
        Payment reference TRIP-4821. Questions to the office on 0113 496 0000.
        """, []),
        ("""
        Harvest Festival, Friday 2 October 2026 at 2.30pm in the hall, room 104.
        Please bring tins by 30/09/2026. Collections in Room 12B.
        """, []),
        ("""
        Parents' evening: Tuesday 10 March 2027, 3.30 to 7pm. Book a slot on SchoolCloud.
        Your login is your child's pupil number 482913 and their date of birth.
        """, []),
        ("""
        Sports day is on Wednesday 9 June 2027 from 1.15pm. Reserve date 16/06/2027.
        Wear house colours. Lunch is £2.40, reference SD2027.
        """, []),
        ("""
        Christmas Fair, Saturday 5 December 2026, 10am to 1pm. Raffle tickets £1 a strip, 5 for £4.
        Stall 12 in the hall. Call Ms Example on 07700 900456 to help.
        """, []),
        ("""
        Swimming lessons start in the summer term 2027 at Testford Leisure Centre.
        The coach leaves at 1315 and is back by 1500. Cost £3.30 a week or 3.30p per minute, never mind.
        """, []),
        ("""
        Term dates 2026-2027: autumn term starts 3 September 2026, spring term 5 January 2027.
        INSET days 2026-10-23 and 2027-02-15.
        """, []),
        ("""
        Year 6 SATs week begins 10 May 2027. Breakfast club from 7.45am in room 2.
        Charity number 1234567. Company number 07654321.
        """, []),
        ("""
        Nativity, Thursday 17 December 2026 at 9.30am and 2pm. Two tickets per family.
        Ticket number 0042 will be checked at the door.
        """, []),
        ("""
        Flu vaccinations on 14/10/2026. The nurse will be in room 3 from 0900.
        Consent forms online, school URN 123456.
        """, []),
        ("""
        To log in to ParentPay for the first time, use the code 482913 sent to your phone.
        The trip to Example Farm is on Friday 21 May 2027, £8.75, reference FARM21.
        """, ["To log in to ParentPay for the first time, use the code 482913 sent to your phone."]),
        ("""
        ParentPay: your verification code is 552211. Don't share it.
        Dinner money for summer term 2027 is £2.60 a day.
        """, ["ParentPay: your verification code is 552211. Don't share it."]),
        ("""
        Your one-time code for SchoolCloud is
        739104
        Appointments open Monday 1 March 2027 at 6pm.
        """, ["Your one-time code for SchoolCloud is", "739104"]),
        ("""
        Bake sale, Friday 12 February 2027 at 3.15pm. Cakes 50p, drinks £1.20.
        Contact the PTA on 01632 960123 or pta@example.org.
        """, []),
        ("""
        Uniform shop open Saturday 4 September 2027, 9am to 12 noon, unit 7, Example Retail Park TE2 3CD.
        Order online with order number 20270904.
        """, []),
        ("""
        Residential trip, Mon 3 to Fri 7 May 2027. Deposit £50 by 31 January, then £45 a month.
        Account 12345678, sort code 12-34-56.
        """, []),
        ("""
        The school will close at 1.30pm on Friday 18 December 2026. Clubs restart 6 January.
        Year 2 may bring a toy on the last day.
        """, []),
        ("""
        Mrs Example's class, room 21, Year 3. Reading books every Monday.
        Library books due back 22/01/2027. Fines 10p a day.
        """, []),
        ("""
        School photos, Tuesday 29 September 2026. Sibling photos from 8.15am.
        Order online with code ZX81QA by 20 October. Prices from £9.99.
        """, ["Order online with code ZX81QA by 20 October. Prices from £9.99."]),
        ("""
        Sign in to Arbor with 4821 9032 to see the report.
        Reports go home on Friday 16 July 2027. Phone 0113 496 0001 with any questions.
        """, ["Sign in to Arbor with 4821 9032 to see the report."])
    ]

    @Test func twentySchoolLettersKeepEverythingButTheCodes() {
        #expect(Self.letters.count == 20)
        for (letter, codeLines) in Self.letters {
            let screened = SecurityCodes.screen(letter)
            let lines = letter.components(separatedBy: .newlines)
            let expected = lines.filter { !codeLines.contains($0) }.joined(separator: "\n")
            #expect(screened.text == expected, "\(letter)")
            #expect(screened.leftOut == codeLines.count, "\(letter)")
        }
    }

    /// Answer 39: a line just above a code that only introduces it goes with it.
    @Test(arguments: [
        ("Your code:\n482913\nParty on Saturday at 2", "Party on Saturday at 2", 2),
        ("Verification code\n48 29 13\nParty on Saturday at 2", "Party on Saturday at 2", 2),
        ("Your one-time passcode is\n739104\nParty on Saturday at 2", "Party on Saturday at 2", 2),
        ("Here is your ParentPay login code:\n\nA7K-9QX\nParty on Saturday at 2", "\nParty on Saturday at 2", 2),
        ("Swimming on Tuesday at 5\nYour code:\nYour verification code is 4821", "Swimming on Tuesday at 5", 2),
        ("Use this code to sign in:\n552211", "", 2)
    ])
    func aLabelGoesWithItsCode(text: String, kept: String, leftOut: Int) {
        let screened = SecurityCodes.screen(text)
        #expect(screened.text == kept, "\(text)")
        #expect(screened.leftOut == leftOut, "\(text)")
    }

    @Test(arguments: [
        // Not a label: it says something of its own.
        "Bring your PIN to swimming on Tuesday:\nYour verification code is 4821",
        "Parents' evening code of conduct, 10 March:\nYour verification code is 4821",
        // Not just above the code.
        "Your code:\nParty on Saturday at 2\nYour verification code is 4821"
    ])
    func aLineThatSaysMoreStays(text: String) {
        let screened = SecurityCodes.screen(text)
        #expect(screened.leftOut == 1, "\(text)")
        #expect(screened.text == text.components(separatedBy: "\n").dropLast().joined(separator: "\n"))
    }

    @Test func anOrdinaryLabelStays() {
        // No code below it goes, so nothing above it does.
        let letter = "Your PIN:\nTuesday 4 May\nDress code:\nSmart casual\nPromo code:\n\nSAVE20"
        #expect(SecurityCodes.kept(letter) == letter)
        #expect(!SecurityCodes.isCodeLabel("Dress code:"))
        #expect(!SecurityCodes.isCodeLabel("Your code is 4821"))
        #expect(!SecurityCodes.isCodeLabel("Swimming at 5, bring your PIN"))
        #expect(SecurityCodes.isCodeLabel("Your code:"))
        #expect(SecurityCodes.isCodeLabel("Your one-time passcode is"))
    }

    @Test func aChatLosesOnlyTheLineWithACode() {
        let chat = """
        [24/12/2026, 18:02] Sam: Swimming moved to Thursday at 5
        [24/12/2026, 18:03] Rose: OK, I'll bring the goggles
        [24/12/2026, 18:05] Sam: Your code is 482913, can you read it to me
        for the parcel app
        [24/12/2026, 18:06] Rose: Party on Saturday at 2
        """
        #expect(SecurityCodes.kept(chat) == """
        [24/12/2026, 18:02] Sam: Swimming moved to Thursday at 5
        [24/12/2026, 18:03] Rose: OK, I'll bring the goggles
        for the parcel app
        [24/12/2026, 18:06] Rose: Party on Saturday at 2
        """)
        let screenshot = "Sam: Swimming on Thursday\nRose: Your verification code is 4821\nSam: Party at 2"
        #expect(SecurityCodes.kept(screenshot) == "Sam: Swimming on Thursday\nSam: Party at 2")
        #expect(SecurityCodes.kept("Sam: code 4821\nRose: PIN 1234") == nil)
    }

    @Test func itSaysWhyAndOffersToReadItAnyway() {
        #expect(SecurityCodes.why(1).contains("1 line"))
        #expect(SecurityCodes.why(2).contains("2 lines"))
        #expect(SecurityCodes.readAnyway == "Read it anyway")
    }

    /// Answer 36: the share sheet offers no Read it anyway, and says the line can be typed by hand.
    @Test func theShareSheetSaysTypeItByHand() {
        let one = SecurityCodes.leftOutOfShare(1, keptRest: true)
        #expect(one.contains("1 line because it looks like a security code"))
        #expect(one.contains("type it into Inglenook by hand"))
        #expect(one.contains("The rest is waiting for Inglenook."))
        #expect(!one.contains(SecurityCodes.readAnyway))
        let two = SecurityCodes.leftOutOfShare(2, keptRest: false)
        #expect(two.contains("2 lines because they look like security codes"))
        #expect(two.contains("type them into Inglenook by hand"))
        #expect(two.contains("nothing is kept"))
        #expect(!two.contains("\u{2014}"))
    }

    @Test func nothingWithACodeIsEverSealed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = CaptureInboxFolder(root: root)
        let key = CaptureInbox.newPrivateKey()
        try folder.publish(key.publicKey)
        let now = Date()

        #expect(CaptureInbox.Item.prepare(kind: .text, text: "Your verification code is 4821", link: nil, sharedAt: now)
                == .failure(.securityCode))
        #expect(CaptureInbox.Item.make(kind: .image, text: "Your code is 4821", link: nil, sharedAt: now) == nil)
        // Only the line goes; the rest is kept.
        let mixed = "Party on Saturday 14 March at 2\nYour code is 4821"
        #expect(try CaptureInbox.Item.prepare(kind: .text, text: mixed, link: nil, sharedAt: now).get().text
                == "Party on Saturday 14 March at 2")
        #expect(CaptureInbox.Item.leftOut(text: mixed, link: nil) == 1)
        // A sign-in link goes, and the words with it stay.
        let linked = try CaptureInbox.Item.prepare(kind: .link, text: "Party on Saturday",
                                                    link: "https://example.com/login?token=abc", sharedAt: now).get()
        #expect(linked.link == nil && linked.text == "Party on Saturday")
        // What the share sheet seals: the rest, never the line with the code (answer 36).
        let rest = try CaptureInbox.Item.prepare(kind: .text, text: mixed, link: nil, sharedAt: now).get()
        #expect(folder.put(rest, now: now) == nil)
        // An item made some other way, with every line in it, is still refused where it is sealed.
        let whole = CaptureInbox.Item(kind: .text, text: mixed, link: nil, sharedAt: now)
        #expect(folder.put(whole, now: now) == .securityCode)
        let sneaked = CaptureInbox.Item(kind: .text, text: "Your OTP is 552211", link: nil, sharedAt: now)
        #expect(folder.put(sneaked, now: now) == .securityCode)
        let labelled = CaptureInbox.Item(kind: .text, text: "Your code:\n482913", link: nil, sharedAt: now)
        #expect(folder.put(labelled, now: now) == .securityCode)
        let signIn = CaptureInbox.Item(kind: .link, text: "Party", link: "https://example.com/login?token=abc", sharedAt: now)
        #expect(folder.put(signIn, now: now) == .securityCode)
        let opened = folder.drain(with: key, now: now).map(\.text)
        #expect(opened == ["Party on Saturday 14 March at 2"])
        #expect(!opened.joined().contains("4821"))
    }

    @Test func shortcutsReadersBrainsAndMailSkipCodes() throws {
        #expect(CaptureHandover.make(text: "Your code is 4821", file: nil) == .failure(.securityCode))
        let handover = try CaptureHandover.make(text: "Sam: Party at 2\nRose: PIN 4821", file: nil).get()
        #expect(handover.text == "Sam: Party at 2")
        #expect(handover.leftOut == 1)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let letter = "Your code for Saturday 14 March is 4821"
        #expect(CaptureReader.read(letter, now: now, calendar: calendar).isEmpty)
        #expect(CaptureReader.read(letter, now: now, calendar: calendar, readCodes: true).count == 1)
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

@Suite("Security codes, handed over")
struct SecurityCodesHandoverTests {
    @Test func textScreenedAlreadyIsNotScreenedAgain() throws {
        let kept = "Party on Saturday at 2\nYour code is 4821"
        #expect(try CaptureHandover.make(text: kept, file: nil, readCodes: true).get().text == kept)
        #expect(try CaptureHandover.make(text: kept, file: nil).get().text == "Party on Saturday at 2")
    }
}
