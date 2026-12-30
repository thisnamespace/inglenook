import Foundation
import Testing
@testable import InglenookCore

/// What a day asks of a family, read by plain code from words someone handed over, and kept nowhere but in the
/// event's own notes. Every school, name and date is invented (rule 7).
@Suite("What to wear and bring")
struct DayDetailsTests {
    static let calendar = MailDatesTests.calendar
    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date { MailDatesTests.date(y, m, d, h, min) }

    static func event(_ id: String, _ title: String, _ start: Date, hours: Double = 1, allDay: Bool = false, calendar: String = "Family",
                      place: String? = nil, notes: String? = nil, person: String? = nil) -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(hours * 3600), isAllDay: allDay, calendarID: calendar.lowercased(),
                    calendarTitle: calendar, location: place, notes: notes, person: person)
    }

    @Test(arguments: [
        ("Please wear a fairy outfit and wings on Saturday.", DayDetails(wear: ["fairy outfit", "wings"])),
        ("Children should come dressed as a book character.", DayDetails(wear: ["book character"])),
        ("Please bring £2 and a drink.", DayDetails(bring: ["drink"], pay: ["£2"])),
        ("Return the signed consent form by Friday 8 January", DayDetails(sign: ["consent form"])),
        ("It is a non-uniform day, with a £1 donation", DayDetails(wear: ["own clothes"], pay: ["£1"])),
        ("The trip costs £12.50.", DayDetails(pay: ["£12.50"])),
        ("Please bring a fairy outfit to ballet on Saturday 16 January", DayDetails(bring: ["fairy outfit"])),
        ("Bring something to share", DayDetails(bring: ["something to share"])),
        // Turned round, or not about a thing at all.
        ("No need to bring a towel.", DayDetails.none),
        ("Please don't bring nuts", DayDetails.none),
        ("Please don\u{2019}t bring nuts", DayDetails.none),
        ("Please come in through the side gate", DayDetails.none),
        ("You will need to arrive early", DayDetails.none),
        ("Children wearing costumes will join the parade", DayDetails.none),
        ("Win a prize of £50", DayDetails.none)
    ])
    func aSentenceSaysWhatToGetReady(line: String, expected: DayDetails) {
        #expect(DayDetailsReader.read(line, calendar: Self.calendar) == expected)
    }

    @Test func aLineWithASecurityCodeIsNeverRead() {
        #expect(DayDetailsReader.read("Your verification code is 482913. Bring your phone", calendar: Self.calendar).bring.count <= 1)
        #expect(DayDetailsReader.read("Use code 482913 to sign in and bring a drink", calendar: Self.calendar).isEmpty)
    }

    @Test func aCaptureCarriesWhatItsOwnWordsAskFor() throws {
        let letter = """
            Dress-up day at ballet is on Saturday 16 January 2027
            Please wear a fairy outfit.
            Swimming gala, Sunday 17 January 2027, 14:00
            Bring a towel.
            """
        let drafts = CaptureReader.read(letter, now: Self.date(2027, 1, 4), calendar: Self.calendar)
        try #require(drafts.count == 2)
        #expect(drafts[0].details?.wear == ["fairy outfit"] && drafts[0].details?.bring.isEmpty == true)
        #expect(drafts[1].details?.bring == ["towel"] && drafts[1].details?.wear.isEmpty == true)
    }

    @Test func wordsAboveTheOnlyDateCountToo() throws {
        let drafts = CaptureReader.read("Everyone please wear yellow.\nSpring concert, Friday 5 March 2027, 18:00", now: Self.date(2027, 3, 1), calendar: Self.calendar)
        let draft = try #require(drafts.first)
        #expect(draft.details?.wear == ["yellow"])
    }

    @Test func aDraftKeptByAnOlderVersionStillOpens() throws {
        let draft = CaptureDraft(kind: .event, title: "Concert", start: Self.date(2027, 3, 5), end: Self.date(2027, 3, 5), isAllDay: true, line: "Concert")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String: Any])
        json["details"] = nil
        let opened = try JSONDecoder().decode(CaptureDraft.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(opened == draft)
    }

    @Test func anEmailCarriesItToo() throws {
        let mail = MailDatesTests.mail(subject: "Dress-up day at ballet", body: "Our dress-up day is on Saturday 6 March.\nPlease wear a fairy outfit.\nPlease bring a drink.")
        let found = try #require(MailDates.suggestion(for: mail, knownSenders: [MailDatesTests.school], now: MailDatesTests.sent, calendar: Self.calendar))
        #expect(found.details.wear == ["fairy outfit"] && found.details.bring == ["drink"])
        #expect(found.sent == MailDatesTests.sent)
        // It still waits for a tap, whatever the grant says (rule 4).
        #expect(found.action.fromMail)
    }

    /// Apple's model only fills a gap, and only with words that are in the email.
    @Test func theModelCanAddOnlyWhatTheEmailSays() throws {
        let mail = MailDatesTests.mail(subject: "Class assembly", body: "The class assembly is on Friday 12 March. Bright red socks are a must.")
        let said = MailExtraction.Found(kind: "event", title: "Class assembly", start: "2027-03-12", wear: "red socks, a crown", bring: "money")
        let found = try #require(MailExtraction.suggestion(from: said, for: mail, knownSenders: [MailDatesTests.school], now: MailDatesTests.sent, calendar: Self.calendar))
        #expect(found.details.wear == ["red socks"])
        #expect(found.details.bring.isEmpty)
    }

    // MARK: On the event

    @Test func theLinesGoOnTheEventAndAreReadBack() {
        let start = Self.date(2027, 1, 16, 10)
        let details = DayDetails(wear: ["fairy outfit"], bring: ["drink", "towel"], pay: ["£2"], sign: ["consent form"], beThereBy: Self.date(2027, 1, 16, 9, 45))
        let text = EventLines.text(details, source: "an email from office@riverside-school.example.com, 3 December", calendar: Self.calendar)
        #expect(text == """
            Wear: fairy outfit
            Bring: drink, towel
            Pay: £2
            Sign: consent form
            Be there by 09:45
            Time from an email from office@riverside-school.example.com, 3 December
            """)
        #expect(EventLines.read(text, start: start, calendar: Self.calendar) == details)
        #expect(EventLines.source(in: text) == "an email from office@riverside-school.example.com, 3 December")
    }

    @Test func notesAlreadyThereAreKeptAndNothingIsSaidTwice() {
        let start = Self.date(2027, 1, 16, 10)
        let notes = "Use the side gate.\nBring: drink\nBring the grade 2 book"
        let added = EventLines.adding(DayDetails(wear: ["fairy outfit"], bring: ["Drink", "towel"]), to: notes, start: start, isAllDay: false, calendar: Self.calendar)
        #expect(added == "Use the side gate.\nBring the grade 2 book\nWear: fairy outfit\nBring: drink, towel")
        // An ordinary note is never taken for one of the lines.
        #expect(EventLines.read("Bring the grade 2 book", start: start, calendar: Self.calendar).isEmpty)
        // Added again, nothing changes.
        #expect(EventLines.adding(DayDetails(bring: ["towel"]), to: added, start: start, isAllDay: false, calendar: Self.calendar) == added)
    }

    /// Whatever was read from an email or a letter says so on the event, so what a brain proposes after it waits (rule 4).
    @Test func anEventSaysWhenItsWordsAreSomebodyElses() {
        let email = "an email from office@riverside-school.example.com, 3 December", day = Self.date(2027, 1, 16)
        for allDay in [true, false] {
            let found = FoundDay(title: "Trip", start: day, end: day, isAllDay: allDay, details: DayDetails(bring: ["towel"]), source: email)
            let made = EventMatcher.newDraft(EventDraft(title: "Trip", start: day, end: day, isAllDay: allDay), found: found, calendar: Self.calendar)
            #expect(made.notes == "Bring: towel\n\(allDay ? "Read" : "Time") from \(email)")
            #expect(Self.event("t", "Trip", day, notes: made.notes).contextItem().fromOthers)
        }
        // Said once, however often something is added, and in the line about the time where there is one.
        func adding(_ notes: String) -> String {
            EventLines.adding(DayDetails(bring: ["towel"]), readFrom: email, to: notes, start: day, isAllDay: true, calendar: Self.calendar)
        }
        let once = adding("Studio 2"), timed = "Bring: towel\nTime from an email from a@example.com, 1 December"
        #expect(adding(once) == once && EventLines.source(in: once) == nil)
        #expect(!adding(timed).contains("Read from") && EventLines.isFromOthers(timed))
        for notes in ["Studio 2", "Read from page 4", "Bring: towel"] { #expect(!Self.event("t", "Trip", day, notes: notes).contextItem().fromOthers, "\(notes)") }
    }

    @Test func anEventThatIsThereIsAddedToAndNotDoubled() throws {
        let ballet = Self.event("ballet", "Ballet", Self.date(2027, 1, 16, 16), notes: "Studio 2")
        let other = Self.event("swim", "Swimming", Self.date(2027, 1, 16, 9))
        let found = FoundDay(title: "Dress-up day at ballet", start: Self.date(2027, 1, 16), end: Self.date(2027, 1, 16), isAllDay: true,
                             details: DayDetails(wear: ["fairy outfit"]), source: "something shared with Inglenook, 4 January")
        let match = try #require(EventMatcher.match(found, in: [other, ballet], calendar: Self.calendar))
        #expect(match.event.id == "ballet" && match.differs.isEmpty && match.toAdd.wear == ["fairy outfit"])
        let draft = EventMatcher.draft(of: match, with: found, changing: true, calendar: Self.calendar)
        #expect(draft.start == ballet.start && draft.title == "Ballet" && draft.notes == "Studio 2\nWear: fairy outfit\nRead from something shared with Inglenook, 4 January")
        #expect(EventMatcher.alreadyLine(match, calendar: Self.calendar) == "Already in your Family calendar: Ballet, Saturday 16 January, 16:00.")
        // Once it is on there, there is nothing left to add.
        var done = ballet
        done.notes = draft.notes
        let again = try #require(EventMatcher.match(found, in: [done], calendar: Self.calendar))
        #expect(again.isSettled)
        // Nothing like it, or on another person's calendar: a new event.
        #expect(EventMatcher.match(found, in: [other], calendar: Self.calendar) == nil)
        var forElla = found
        forElla.person = "Ella"
        #expect(EventMatcher.match(forElla, in: [Self.event("b", "Ballet", ballet.start, person: "Sam")], calendar: Self.calendar) == nil)
    }

    // MARK: For both parents

    @Test func tellingTheFamilyNamesTheCalendarAndNobodyOnAGuess() throws {
        #expect(TellTheFamily.line(calendar: "Home") == "Goes in Home. Anyone you share Home with in Apple's Calendar sees it.")
        #expect(TellTheFamily.line(calendar: nil).contains("You choose which, once."))
        let start = Self.date(2027, 1, 16, 16)
        func match(in calendar: String) -> EventMatch {
            EventMatch(event: Self.event("b", "Ballet", start, calendar: calendar), differs: [], toAdd: .none)
        }
        #expect(TellTheFamily.isOffered(match: nil, familyCalendar: "family"))
        #expect(!TellTheFamily.isOffered(match: match(in: "Family"), familyCalendar: "family"))
        // In one parent's own calendar, it is still worth telling the other.
        #expect(TellTheFamily.isOffered(match: match(in: "Robin"), familyCalendar: "family"))
    }

    // MARK: Said

    @Test func whatAnEventNeedsIsReadFromItsNotesWithTheFamilysFacts() {
        let day = Self.date(2027, 1, 16, 16)
        let needs = EventNeeds.needs(on: day, events: [Self.event("b", "Ballet", day, notes: "Wear: fairy outfit")],
                                     facts: [MemoryItem(text: "Ballet needs shoes", origin: .user)], calendar: Self.calendar)
        #expect(needs.map(\.items) == [["fairy outfit", "shoes"]])
        #expect(EventNeeds.needs(on: day, events: [Self.event("b", "Ballet", day)], facts: [], calendar: Self.calendar).isEmpty)
    }

    /// A whole day out has its own list to tick, so the line beside it names a few things and counts the rest.
    @Test func aLongListIsAShortLine() throws {
        let day = Self.date(2027, 1, 16)
        let farm = Self.event("f", "Oakfield Farm", Self.date(2027, 1, 16, 10), notes: "Leave at 09:15, 40 minutes by car.\nBring: Nappies, Spare clothes, Waterproofs, Wellies, Hats, Water.")
        let needs = EventNeeds.needs(on: day, events: [farm], facts: [], calendar: Self.calendar)
        #expect(needs.first?.items.count == 6)
        let briefing = try #require(BriefingBuilder.build(for: day, events: [farm], level: .details, calendar: Self.calendar))
        #expect(briefing.lines.contains("To get ready: Oakfield Farm, Nappies, Spare clothes, Waterproofs, Wellies, 2 more"))
        let summary = TodaySummary.parts(day: day, now: day, events: [farm], clashes: [], reminders: [], needs: needs, calendar: Self.calendar) { BriefingBuilder.time($0, Self.calendar) }
        #expect(summary.contains { $0.text == "Pack Nappies, Spare clothes, Waterproofs, Wellies and 2 more for Oakfield Farm" })
    }

    /// A code or an amount is looked for in the whole line, whatever its commas.
    @Test(arguments: [
        ("Bring: the door code, 4821", []),
        ("Bring: the door code,4821", []),
        ("Bring: PIN, 4821, swimming kit\nWear: a hat", ["a hat"]),
        ("Bring: a cheque for £1,250, a towel", ["a cheque for", "a towel"]),
        ("Bring: £2, a towel\nSign: trip form", ["a towel", "trip form to sign"]),
        ("Bring: a drink, a towel, 2 books", ["a drink", "a towel", "2 books"]),
        ("Pay: £1,250", ["something to pay"])
    ] as [(String, [String])])
    func whatIsSaidOutsideIsCheckedAsAWholeLine(notes: String, expected: [String]) {
        let event = Self.event("b", "Ballet", Self.date(2027, 1, 16, 16), notes: notes)
        #expect(DayLines.things(event, calendar: Self.calendar) == expected)
    }

    @Test func theMorningSaysItAtTheLevelAllowed() throws {
        let day = Self.date(2027, 1, 16)
        let events = [Self.event("b", "Ballet", Self.date(2027, 1, 16, 16), notes: "Our door code is 4821\nWear: fairy outfit\nPay: £2")]
        let details = try #require(BriefingBuilder.build(for: day, events: events, level: .details, calendar: Self.calendar))
        #expect(details.lines.contains("To get ready: Ballet, fairy outfit, something to pay"))
        // Never a sum of money, nor anything else in the notes (rule 10).
        #expect(!details.body.contains("£") && !details.body.contains("4821") && !details.body.contains("door"))
        let counts = try #require(BriefingBuilder.build(for: day, events: events, level: .summary, calendar: Self.calendar))
        #expect(counts.lines.contains("1 thing to get ready"))
        #expect(!counts.body.contains("fairy") && !counts.body.contains("Ballet"))
        #expect(BriefingBuilder.build(for: day, events: events, level: .off, calendar: Self.calendar) == nil)
    }
}
