import Foundation
import Testing
@testable import InglenookCore

/// Days out that learn. An invented family and invented places.
@Suite("Days out")
struct OutingTests {
    static let utc = DueTests.utc

    static func tag(_ text: String) -> ProfileTag { ProfileTag(text: text) }
    static let alex = FamilyProfile(name: "Alex", memberships: [tag("Sample Trust")])
    static let sam = FamilyProfile(name: "Sam", stage: .child, birthMonth: 3, birthYear: 2018, allergies: [tag("nuts")],
                                   likes: [tag("dinosaurs"), tag("steam trains")], dislikes: [tag("long walks")])
    static let percy = FamilyProfile(name: "Percy", stage: .child, birthMonth: 6, birthYear: 2023, likes: [tag("animals")], access: [tag("a buggy")])

    static func at(_ hour: Int, day: Int = 15, month: Int = 5) -> Date {
        utc.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }

    /// Saturday 15 May 2027, 10:00 to 16:00.
    static func plan(_ going: [FamilyProfile], from: Int = 10, to: Int = 16, travel: TravelLimit = .hour, budget: Budget = .any,
                     rain: Double? = nil) -> OutingPlan {
        OutingPlan(going: going, start: at(from), end: at(to), travel: travel, budget: budget,
                   weather: rain.map { WeatherDay(date: at(0), symbol: "", words: "", high: 17, low: 8, rainChance: $0) })
    }

    static let museum = OutingPlace(name: "Sample Museum", kind: .museum)
    static let wood = OutingPlace(name: "Bracken Wood", kind: .woodland)
    static let farm = OutingPlace(name: "Hayrick Farm", kind: .farm)
    static let castle = OutingPlace(name: "Thornby Castle", kind: .castle)
    static let places = [museum, wood, farm, castle].map { (place: $0, driveMinutes: 30) }

    static func ideas(_ plan: OutingPlan, _ book: OutingBook = .empty, _ list: [(place: OutingPlace, driveMinutes: Int)] = places) -> [OutingIdea] {
        OutingScorer.ideas(list, plan: plan, book: book, calendar: utc)
    }

    @Test func ideasSuitThePeopleGoing() {
        #expect(Self.ideas(Self.plan([Self.sam])).first?.place == Self.museum)
        #expect(Self.ideas(Self.plan([Self.sam])).first?.reasons.first == "Sam likes dinosaurs")
        #expect(Self.ideas(Self.plan([Self.percy])).first?.place == Self.farm)
        // Sam's dislike of long walks puts the wood last.
        #expect(Self.ideas(Self.plan([Self.sam])).last?.place == Self.wood)
    }

    /// The same Saturday with and without one person gives different ideas, and nothing said about them.
    @Test func someoneWhoIsNotGoingBlocksNothing() throws {
        var book = OutingBook.empty
        book.set(Outing(place: OutingPlace(name: "Fern Wood", kind: .woodland), day: "2027-04-01", who: [Self.alex.id, Self.percy.id],
                        ratings: [Self.alex.id: .loved, Self.percy.id: .loved], asked: true))
        let without = Self.ideas(Self.plan([Self.alex, Self.percy]), book)
        let with = Self.ideas(Self.plan([Self.alex, Self.percy, Self.sam]), book)
        let woodWithout = try #require(without.first { $0.place == Self.wood }), woodWith = try #require(with.first { $0.place == Self.wood })
        #expect(woodWithout.score > woodWith.score)
        #expect(without.firstIndex(of: woodWithout) ?? 9 < with.firstIndex(of: woodWith) ?? 0)
        // "Sam " with its space: the invented membership is "Sample Trust".
        #expect(!without.flatMap { $0.reasons + $0.checks }.contains { $0.contains("Sam ") })
    }

    @Test func aDriveTooLongOrADayTooShortIsLeftOut() {
        let far = [(place: Self.museum, driveMinutes: 75)]
        #expect(Self.ideas(Self.plan([Self.sam]), .empty, far).isEmpty)
        #expect(!Self.ideas(Self.plan([Self.sam], travel: .twoHours), .empty, far).isEmpty)
        // Two hours with an hour's driving leaves no time for a museum.
        #expect(Self.ideas(Self.plan([Self.sam], from: 14, to: 16)).filter { $0.place == Self.museum }.isEmpty)
        #expect(Self.ideas(Self.plan([Self.sam])).first?.minutesThere(Self.plan([Self.sam])) == 300)
    }

    @Test func freeOnlyKeepsToPlacesThatUsuallyAre() {
        #expect(Self.ideas(Self.plan([Self.alex], budget: .free)).map(\.place) == [Self.wood])
        #expect(OutingScorer.kinds(for: Self.plan([Self.alex], budget: .free), book: .empty, calendar: Self.utc).allSatisfy { $0.usuallyFree })
    }

    @Test func rainMovesThingsIndoors() {
        let wet = Self.ideas(Self.plan([Self.alex], rain: 0.8)), dry = Self.ideas(Self.plan([Self.alex], rain: 0.1))
        #expect(wet.first.map { !$0.place.kind.outdoors } == true)
        #expect(dry.first.map { $0.place.kind.outdoors } == true)
        #expect(wet.first?.reasons.contains("Mostly indoors, and rain is likely") == true)
    }

    // MARK: Learning

    @Test func aPlaceSomeoneLovedSaysSoAndIsNotRepeatedTooSoon() throws {
        var book = OutingBook.empty
        book.set(Outing(place: Self.castle, day: "2026-05-02", who: [Self.alex.id, Self.sam.id],
                        ratings: [Self.alex.id: .loved, Self.sam.id: .loved], goAgain: true, asked: true))
        let going = Self.plan([Self.alex, Self.sam])
        let best = try #require(Self.ideas(going, book).first { $0.place == Self.castle })
        #expect(best.reasons.first == "Alex and Sam both loved it in May 2026")
        #expect(best.beenBefore)
        // Two weeks after the last visit it drops.
        var soon = book
        soon.set(Outing(place: Self.castle, day: "2027-05-01", who: [Self.alex.id, Self.sam.id],
                        ratings: [Self.alex.id: .loved, Self.sam.id: .loved], goAgain: true, asked: true))
        let again = try #require(Self.ideas(going, soon).first { $0.place == Self.castle })
        #expect(again.score < best.score)
    }

    @Test func notForMeAndNotForUsAreHeard() {
        var book = OutingBook.empty
        book.set(Outing(place: Self.museum, day: "2026-10-03", who: [Self.sam.id], ratings: [Self.sam.id: .notForMe], asked: true))
        #expect(Self.ideas(Self.plan([Self.sam]), book).first?.place != Self.museum)
        book.pass(OutingPass(place: Self.farm, reason: .notForUs, day: "2026-10-03"))
        #expect(!Self.ideas(Self.plan([Self.percy]), book).contains { $0.place == Self.farm })
        book.pass(OutingPass(place: Self.farm, reason: .notNow, day: "2026-10-03"))
        #expect(book.passes.count == 1)
        #expect(Self.ideas(Self.plan([Self.percy]), book).contains { $0.place == Self.farm })
    }

    @Test func thereIsAlwaysSomethingNew() {
        var book = OutingBook.empty
        var list: [(place: OutingPlace, driveMinutes: Int)] = []
        for number in 1...6 {
            let place = OutingPlace(name: "Museum \(number)", kind: .museum)
            list.append((place, 10))
            book.set(Outing(place: place, day: "2026-0\(number)-01", who: [Self.sam.id], ratings: [Self.sam.id: .loved], goAgain: true, asked: true))
        }
        list.append((Self.wood, 50))
        let found = Self.ideas(Self.plan([Self.sam]), book, list)
        #expect(found.count == OutingScorer.show)
        #expect(found.last?.place == Self.wood)
    }

    @Test func eachPersonGetsATurn() {
        var book = OutingBook.empty
        for day in 1...4 {
            book.set(Outing(place: OutingPlace(name: "Rail \(day)", kind: .railway), day: "2027-04-0\(day)", who: [Self.sam.id, Self.percy.id],
                            ratings: [Self.sam.id: .loved, Self.percy.id: .fine], asked: true))
        }
        #expect(OutingScorer.turn([Self.sam, Self.percy], book) == Self.percy.id)
        #expect(OutingScorer.turn([Self.sam, Self.percy], .empty) == nil)
    }

    @Test func aCardSaysWhatToCheck() throws {
        let idea = try #require(Self.ideas(Self.plan([Self.alex, Self.sam, Self.percy])).first { $0.place == Self.farm })
        #expect(idea.checks == ["Check it's open: Inglenook doesn't know its times or prices.", "Check for a buggy.",
                                "Allergies going: nuts. Ask before anyone eats there.", "See whether Sample Trust covers it."])
    }

    // MARK: How was it?

    @Test func itAsksOnceOnTheEveningOrAfter() throws {
        var book = OutingBook.empty
        var outing = Outing(place: Self.castle, day: "2027-05-15", who: [Self.alex.id, Self.sam.id])
        book.set(outing)
        #expect(book.toAsk(now: Self.at(12), calendar: Self.utc) == nil)
        #expect(book.toAsk(now: Self.at(18), calendar: Self.utc)?.id == outing.id)
        #expect(book.toAsk(now: Self.at(9, day: 17), calendar: Self.utc)?.id == outing.id)
        #expect(book.toAsk(now: Self.at(9, day: 30), calendar: Self.utc) == nil)
        outing.asked = true
        book.set(outing)
        #expect(book.outings.count == 1)
        #expect(book.toAsk(now: Self.at(18), calendar: Self.utc) == nil)
    }

    @Test func aLikeIsOfferedAfterTwoLovedAndOnlyOnce() {
        var book = OutingBook.empty
        func visit(_ day: Int, _ rating: OutingRating) {
            book.set(Outing(place: OutingPlace(name: "Castle \(day)", kind: .castle), day: "2027-04-0\(day)", who: [Self.alex.id],
                            ratings: [Self.alex.id: rating], asked: true))
        }
        visit(1, .loved)
        #expect(book.likeToOffer(profiles: [Self.alex]) == nil)
        visit(2, .loved)
        #expect(book.likeToOffer(profiles: [Self.alex])?.kind == .castle)
        var knows = Self.alex
        knows.likes = [Self.tag("old castles")]
        #expect(book.likeToOffer(profiles: [knows]) == nil)
        book.declineLike(.castle, for: Self.alex.id)
        #expect(book.likeToOffer(profiles: [Self.alex]) == nil)
    }

    @Test func whatEachPersonLovedIsSeenWithNoAI() {
        var book = OutingBook.empty
        #expect(book.lovedKinds(for: Self.sam.id).isEmpty)
        book.set(Outing(place: Self.farm, day: "2027-04-01", who: [Self.sam.id, Self.percy.id],
                        ratings: [Self.sam.id: .loved, Self.percy.id: .fine], asked: true))
        book.set(Outing(place: Self.castle, day: "2027-04-02", who: [Self.sam.id], ratings: [Self.sam.id: .loved], asked: true))
        book.set(Outing(place: OutingPlace(name: "Moat Hall", kind: .castle), day: "2027-04-03", who: [Self.sam.id],
                        ratings: [Self.sam.id: .loved], asked: true))
        book.set(Outing(place: Self.wood, day: "2027-04-04", who: [Self.sam.id], ratings: [Self.sam.id: .notForMe], asked: true))
        // Castles twice, so first; the farm once; the wood not at all.
        #expect(book.lovedKinds(for: Self.sam.id) == [.castle, .farm])
        #expect(book.lovedKinds(for: Self.percy.id).isEmpty)
        #expect(book.lovedKinds(for: Self.alex.id).isEmpty)
    }

    @Test func deletingSomeoneForgetsTheirRatings() throws {
        var book = OutingBook.empty
        book.set(Outing(place: Self.castle, day: "2027-04-01", who: [Self.alex.id, Self.sam.id], ratings: [Self.sam.id: .loved], asked: true))
        book.set(Outing(place: Self.farm, day: "2027-04-02", who: [Self.sam.id], ratings: [Self.sam.id: .loved], asked: true))
        book.forget(Self.sam.id)
        #expect(book.outings.map(\.place) == [Self.castle])
        #expect(!String(decoding: try JSONEncoder().encode(book), as: UTF8.self).contains(Self.sam.id.uuidString))
        #expect(try JSONDecoder().decode(OutingBook.self, from: JSONEncoder().encode(book)) == book)
        #expect(Vault.fresh.outings == .empty)
    }

    @Test func whoIsGoingStartsFromTheCalendar() {
        let match = FamilyEvent(id: "m", title: "Match", start: Self.at(10), end: Self.at(14), isAllDay: false, calendarID: "c",
                                calendarTitle: "Sam", person: "Sam")
        let short = FamilyEvent(id: "s", title: "Haircut", start: Self.at(10), end: Self.at(11), isAllDay: false, calendarID: "c",
                                calendarTitle: "Alex", person: "Alex")
        #expect(OutingScorer.free([Self.alex, Self.sam, Self.percy], events: [match, short], from: Self.at(10), to: Self.at(16)) == [Self.alex.id, Self.percy.id])
    }

    /// The words sent to Apple Maps are the kind of place and nothing else.
    @Test func aSearchSaysNothingAboutTheFamily() {
        for kind in OutingKind.allCases {
            #expect(!kind.search.contains { $0.isNumber } && kind.search == kind.search.lowercased())
        }
        let manifest = ConnectorManifest.manifest(for: .daysOut)
        #expect(manifest.maxCloudVisibility == .none && manifest.ownKeyMaxCloudVisibility == .none && manifest.hosts.isEmpty)
        #expect(Vault.fresh.policy.grant(for: .daysOut).access == .off)
    }
}
