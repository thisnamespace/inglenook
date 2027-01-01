import Foundation
import Testing
@testable import InglenookCore

/// A day out left half-way (Michael's decision, 1 Jan 2027): what is kept of it, and when it goes. All invented.
@Suite("A day out to pick up")
struct DayOutDraftTests {
    private typealias Day = DayOutTests

    /// The Monday before.
    private static let now = DayOutTests.at(9, day: 10)

    private static func draft(_ places: [OutingPlace] = [Day.castle, Day.museum], going: [FamilyProfile] = [Day.robin, Day.ella], id: UUID = UUID(),
                              savedAt: Date = now, change: (inout DayOut) -> Void = { _ in }) throws -> DayOutDraft {
        let days = try places.map { place in
            var day = try Day.day(place, going, weather: Day.weather())
            change(&day)
            return day
        }
        return try #require(DayOutDraft(id: id, plan: Day.plan(going), mode: .driving, days: days, savedAt: savedAt))
    }

    private static func text(_ value: some Encodable) throws -> String { String(decoding: try JSONEncoder().encode(value), as: UTF8.self) }

    private static func prices(_ pence: Int, seenAt: Date) throws -> DayOutPrices {
        var prices = DayOutPrices(seenAt: seenAt)
        prices.adult = FoundPrice(pence: pence, page: try #require(URL(string: "https://thornby.example/visit")))
        return prices
    }

    private static func vault(_ draft: DayOutDraft? = nil) -> Vault {
        var vault = Vault()
        vault.profiles.people = [Day.robin, Day.ella]
        vault.policy.set(Grant(access: .read), for: .daysOut)
        vault.outings.draft = draft
        return vault
    }

    @Test func itSaysTheDayAndHowMany() throws {
        #expect(try Self.draft().line(calendar: Day.utc) == "Saturday 15 May, 2 places to choose from")
        #expect(try Self.draft([Day.castle]).line(calendar: Day.utc) == "Saturday 15 May, 1 place to choose from")
    }

    @Test func holdsNoWeatherAndNoEventTitle() throws {
        let class_ = Day.event("Pottery club", Day.at(9), Day.at(11), person: "Ella")
        let times = try #require(Day.times(.castle, [Day.robin, Day.ella], events: [class_]))
        #expect(times.notes.contains { $0.contains("Pottery club") }, "The day's own notes do name it, so this looks for something real")
        let day = DayOut(place: Day.castle, going: [Day.robin, Day.ella], mode: .driving, minutes: 28, times: times,
                         reasons: ["Ella likes castles", "A dry day for it, 17°", "Mostly indoors, and rain is likely"], beenBefore: false, weather: Day.weather())
        let draft = try #require(DayOutDraft(id: UUID(), plan: Day.plan(day.going), mode: .driving, days: [day], savedAt: Self.now))
        let kept = try Self.text(draft)
        #expect(kept.contains("Thornby Castle") && kept.contains("Ella likes castles"))
        for word in ["Pottery", "Sunny", "sun.max", "dry day", "rain", "weather"] { #expect(!kept.contains(word), "\(word) is kept") }
        // Opened again it has neither until they are read afresh.
        let open = try #require(draft.reopened(people: day.going, events: [], calendar: Day.utc))
        #expect(open.days.first?.weather == .off && open.hasMoved)
    }

    @Test func opensAsItWasLeft() throws {
        let draft = try Self.draft()
        let open = try #require(draft.reopened(people: [Day.robin, Day.ella], events: [], calendar: Day.utc))
        #expect(open.days.map(\.place.name) == ["Thornby Castle", "Sample Museum"] && !open.hasMoved && open.words == nil)
        #expect(open.plan.start == Day.at(10) && open.plan.end == Day.at(16))
    }

    @Test func aDayThatNoLongerFitsIsDroppedAndSaid() throws {
        let draft = try Self.draft()
        // Something from noon leaves no room for the castle.
        let late = Day.event("Pottery club", Day.at(10), Day.at(15, 30), person: "Ella")
        let open = try #require(draft.reopened(people: [Day.robin, Day.ella], events: [late], calendar: Day.utc))
        #expect(open.days.isEmpty && open.dropped == ["Thornby Castle", "Sample Museum"])
        let words = try #require(open.words)
        #expect(words.hasPrefix("Your calendar has changed, so the times are worked out again.") && words.contains("Thornby Castle"))
        #expect(!words.contains("Pottery"))
    }

    @Test func goesOnceTheDayHasPassed() throws {
        var book = OutingBook()
        book.draft = try Self.draft()
        book.tidyDraft(now: Day.at(23), calendar: Day.utc)
        #expect(book.draft != nil, "Still the day itself")
        book.tidyDraft(now: Day.at(0, 1, day: 16), calendar: Day.utc)
        #expect(book.draft == nil)
        // Or after 30 days, for a day a long way off.
        book.draft = try Self.draft(savedAt: Day.at(9).addingTimeInterval(-31 * 86_400))
        book.tidyDraft(now: Day.at(9), calendar: Day.utc)
        #expect(book.draft == nil)
    }

    @Test func forgetsAPerson() throws {
        var book = OutingBook()
        book.draft = try Self.draft()
        book.forget(Day.ella.id)
        #expect(book.draft?.going == [Day.robin.id])
        #expect(try !Self.text(book).contains("Ella"), "A reason may name them")
        book.forget(Day.robin.id)
        #expect(book.draft == nil)
    }

    @Test func isNotInACopyOrASync() throws {
        let vault = Self.vault(try Self.draft())
        #expect(vault.forAnotherDevice().outings.draft == nil)
        #expect(OwnDeviceSection.outings.stays.contains(OutingBook.CodingKeys.draft.rawValue))
        // Restoring a copy leaves this device's own where it was.
        #expect(vault.restoring(Self.vault()).outings.draft == vault.outings.draft)
    }

    @Test func anUnreadableDraftLosesNoOuting() throws {
        var book = OutingBook()
        book.set(Outing(place: Day.castle, day: "2027-05-01", who: [Day.ella.id]))
        book.draft = try Self.draft()
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(book)) as? [String: Any])
        object["draft"] = ["options": "a shape from a newer build"]
        let read = try JSONDecoder().decode(OutingBook.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(read.draft == nil && read.outings == book.outings)
    }

    @Test func aNewerDraftWins() throws {
        var book = OutingBook()
        let mine = try Self.draft()
        book.draft = mine
        book.take(try Self.draft([Day.wood], savedAt: Self.now.addingTimeInterval(-600)))
        #expect(book.draft == mine, "An older look doesn't take its place")
        let newer = try Self.draft([Day.wood], savedAt: Self.now.addingTimeInterval(600))
        book.take(newer)
        #expect(book.draft == newer)
    }

    /// Prices found while they were away go on the place they are for. One passed over since stays gone.
    @Test func whatWasFoundJoinsIt() throws {
        let id = UUID(), whole = try Self.draft(id: id)
        var book = OutingBook()
        book.draft = try Self.draft([Day.castle], id: id)
        book.take(try #require(whole.only(Day.castle.id, with: Self.prices(900, seenAt: Self.now))))
        #expect(book.draft?.options.count == 1 && book.draft?.options.first?.prices?.adult?.pence == 900)
        book.take(try #require(whole.only(Day.museum.id, with: Self.prices(700, seenAt: Self.now))))
        #expect(book.draft?.options.map(\.place.name) == ["Thornby Castle"])
        // An older price doesn't replace a newer one.
        book.take(try #require(whole.only(Day.castle.id, with: Self.prices(100, seenAt: Self.now.addingTimeInterval(-60)))))
        #expect(book.draft?.options.first?.prices?.adult?.pence == 900)
    }

    /// What goes on while locked has when people are busy, never with what.
    @Test func whatGoesOnHasNoTitleAndNoAllergy() throws {
        var vault = Self.vault(try Self.draft())
        vault.travel.home = SavedPlace(name: "4 Thimble Row", point: try #require(GeoPoint(latitude: 52.01234, longitude: -1.01234)))
        let event = Day.event("Pottery club", Day.at(10), Day.at(11), person: "Ella")
        let other = Day.event("Gran's lunch", Day.at(12), Day.at(13), person: "Gran")
        let inputs = DayOutInputs(Day.plan([Day.robin, Day.ella, Day.juno]), by: .driving, events: [event, other], from: vault)
        #expect(inputs.busy.map(\.title) == [""] && inputs.busy.map(\.start) == [event.start])
        #expect(inputs.plan.going.allSatisfy { $0.allergies.isEmpty && $0.memberships.isEmpty })
        #expect(inputs.home == GeoPoint(latitude: 52.01, longitude: -1.01) && inputs.book.draft == nil)
    }

    /// The app keeps none from a private chat, and carries none on past a lock.
    @Test func fromAPrivateChatIsNotKept() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+DayOut.swift")
        #expect(app.contains("guard state == .unlocked, !found.isPrivate, found.chosen == nil"))
        #expect(app.contains("guard !look.isPrivate, !Task.isCancelled else { return false }"))
        #expect(app.contains("if look.isPrivate || !look.looksUp {"))
        #expect(app.components(separatedBy: "outings.draft = draft").count == 2, "There is one place that keeps one")
        let asked = try OutsideClearingSourceTests.source("Shared/Model/AppModel+DayOutAsk.swift")
        #expect(asked.contains("isPrivate: isPrivate)"))
    }

    /// It is kept before the vault is saved and emptied, and tidied at an unlock.
    @Test func itIsKeptAsInglenookLocks() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let keep = try #require(app.range(of: "keepDayOutDraft()")), pack = try #require(app.range(of: "vault.away = packAway()"))
        #expect(keep.lowerBound < pack.lowerBound && app.contains("tidyDayOutDraft()"))
    }
}
