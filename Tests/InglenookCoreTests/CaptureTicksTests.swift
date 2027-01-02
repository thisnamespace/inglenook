import Foundation
import Testing
@testable import InglenookCore

/// What a letter asks for with no date, and what starts ticked on Capture's list.
struct CaptureTicksTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    private static let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9))!

    private func read(_ text: String) -> [CaptureDraft] { CaptureReader.readAll(text, now: Self.now, calendar: Self.calendar) }
    private func said(_ text: String) -> [String] { read(text).map { "\($0.kind.rawValue): \($0.title)" } }

    @Test func aLetterGivesItsDayItsJobsAndItsShopping() {
        let found = read("""
        Dear families,
        Year 2 cake sale, Friday 15 January, 3.15pm
        Please return the library books.
        Please bring satsumas and a cake tin.
        We have run out of milk.
        """)
        #expect(found.contains { $0.kind == .event && $0.title.contains("cake sale") })
        #expect(found.contains { $0.kind == .reminder && $0.title == "Return the library books" && !$0.isDated })
        #expect(found.contains { $0.kind == .shopping && $0.title == "Satsumas" && $0.doubt == .mayBeIn })
        #expect(found.contains { $0.kind == .shopping && $0.title == "Milk" && $0.doubt == nil })
        // The cake tin goes in the event's notes, so it isn't said twice, and it is no shopping.
        #expect(!found.contains { $0.kind != .event && $0.title.lowercased().contains("tin") })
    }

    @Test func thingsToDoWithNoDay() {
        #expect(said("Please bring a cake tin") == ["reminder: Bring cake tin"])
        #expect(said("Please sign the trip form") == ["reminder: Sign trip form"])
        #expect(said("Don\u{2019}t forget to label all coats and hats") == ["reminder: Label all coats and hats"])
        #expect(said("Can you book the dentist?") == ["reminder: Book the dentist"])
        #expect(said("Buy wrapping paper and eggs") == ["shopping: Eggs", "reminder: Buy wrapping paper"])
    }

    @Test(arguments: ["Please email the office if you have any questions", "Please do not send toys", "Book club news", "Thank you for your support",
                      "Please don't bring nuts", "Please book only if you need a place", "We no longer need to buy milk, do not buy milk"])
    func whatAsksForNothing(_ line: String) { #expect(said(line).isEmpty, "\(said(line))") }

    @Test func aShoppingList() {
        #expect(said("Shopping list\n- milk\n- 2 tins of tomatoes\n\u{2022} glue sticks") == ["shopping: Milk", "shopping: 2 tins of tomatoes", "shopping: Glue sticks"])
        #expect(said("Shopping: bread, eggs") == ["shopping: Bread", "shopping: Eggs"])
        // The list ends where the sentences start again.
        #expect(said("To buy:\nmilk\nThanks for doing this, see you all later on.") == ["shopping: Milk"])
    }

    @Test func aTinIsNotATin() {
        for name in ["cake tin", "water bottle", "tablet", "wrapping paper", "a", ""] { #expect(!Aisle.isPlainlyShopping(name), "\(name)") }
        for name in ["satsumas", "orange juice", "self raising flour", "eggs", "loo roll"] { #expect(Aisle.isPlainlyShopping(name), "\(name)") }
    }

    @Test func whatIsUnclearStartsUnticked() {
        func reason(_ draft: CaptureDraft, isIn: Bool = false) -> CaptureTicks.Reason? { CaptureTicks.reason(draft, isIn: isIn, now: Self.now, calendar: Self.calendar) }
        let day = Self.calendar.date(from: DateComponents(year: 2027, month: 1, day: 15))!
        var trip = CaptureDraft(kind: .event, title: "Trip", start: day, end: day, isAllDay: true, line: "Trip, 15 January")
        #expect(reason(trip) == nil)
        #expect(reason(trip, isIn: true) == .alreadyIn)
        trip.weekdayDiffers = true
        #expect(reason(trip) == .weekdayDiffers)
        let gone = Self.calendar.date(from: DateComponents(year: 2027, month: 1, day: 3))!
        #expect(reason(CaptureDraft(kind: .reminder, title: "Form", start: gone, end: gone, isAllDay: true, line: "x")) == .past)
        // Today isn't past.
        let today = Self.calendar.startOfDay(for: Self.now)
        #expect(reason(CaptureDraft(kind: .reminder, title: "Form", start: today, end: today, isAllDay: true, line: "x")) == nil)
        #expect(reason(CaptureDraft(undated: .reminder, title: "Form", line: "x")) == nil)
        #expect(reason(CaptureDraft(undated: .shopping, title: "Eggs", line: "x", doubt: .mayBeIn)) == .mayBeIn)
    }

    @Test func anAIsLineHasToBeInTheText() {
        var real = CaptureDraft(undated: .reminder, title: "Return books", line: "Return the books, please")
        real.readBy = "Claude"
        var made = CaptureDraft(undated: .reminder, title: "Pay a bill", line: "Pay £90 now")
        made.readBy = "Claude"
        let plain = CaptureDraft(undated: .reminder, title: "Other", line: "not there")
        let checked = CaptureTicks.checked([real, made, plain], against: "Dear all.\n\u{2022} Return the books\nplease")
        #expect(checked.map(\.doubt) == [nil, .lineNotThere, nil])
    }

    @Test func nothingIsAddedTwice() {
        let text = "Year 2 cake sale, Friday 15 January\nBuy eggs"
        let plain = read(text)
        #expect(plain.count == 2)
        let day = plain[0].start
        var renamed = CaptureDraft(kind: .event, title: "Cake sale for Year 2", start: day, end: day, isAllDay: true, line: "Year 2 cake sale, Friday 15 January")
        renamed.readBy = "Claude"
        var egg = CaptureDraft(undated: .shopping, title: "egg", line: "Buy eggs")
        egg.readBy = "Claude"
        let new = CaptureTicks.new([plain[0], renamed, egg], beside: plain, in: text, calendar: Self.calendar)
        #expect(new.map(\.title) == ["Cake sale for Year 2"])
        #expect(new.map(\.doubt) == [.likeAnother])
    }

    @Test func aBrainMayFindThingsWithNoDate() {
        let reply = #"{"drafts": [{"kind": "shopping", "title": "Flour"}, {"kind": "reminder", "title": "Sign the form", "start": ""}, {"kind": "event", "title": "Fair"}, {"kind": "event", "title": "Trip", "start": "2027-01-15"}, {"kind": "delete", "title": "All"}]}"#
        let drafts = CaptureBrain.parse(reply, people: [], now: Self.now, calendar: Self.calendar, readBy: "Claude")
        #expect(drafts.map(\.title) == ["Flour", "Sign the form", "Trip"])
        #expect(drafts.map(\.isDated) == [false, false, true])
        #expect(drafts[0].action.tool == MealProposal.shopTool && drafts[0].action.arguments == ["text": "Flour"])
        #expect(drafts[1].action.arguments == ["title": "Sign the form"])
    }

    @Test func whatIsSaid() {
        #expect(CaptureTicks.addTitle(1) == "Add it")
        #expect(CaptureTicks.addTitle(3) == "Add 3 things")
        #expect(CaptureTicks.said(events: 2, reminders: 1, shopping: 3) == "Added 2 events, 1 reminder and 3 things to buy.")
        #expect(CaptureTicks.said(events: 0, reminders: 0, shopping: 1) == "Added 1 thing to buy.")
    }

    @Test func aLockKeepsWhatHasNoDate() throws {
        let kept = try #require(KeptCapture.keeping(read("Please return the library books\nBuy eggs")))
        let back = try JSONDecoder().decode(KeptCapture.self, from: JSONEncoder().encode(kept))
        #expect(back == kept && back.drafts.count == 2 && back.drafts.allSatisfy { !$0.isDated })
    }
}
