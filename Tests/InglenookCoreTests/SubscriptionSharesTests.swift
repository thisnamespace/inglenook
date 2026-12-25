import Foundation
import Testing
@testable import InglenookCore

/// Who each subscription is for, and what each person's come to (Michael, 24 Dec 2026). The
/// services are real names; the family is invented.
@Suite("Subscription shares")
struct SubscriptionSharesTests {
    static let ella = UUID()
    static let sam = UUID()
    static let gone = UUID()

    static func subscription(_ id: String, _ service: String, pence: Int?, _ period: BillingPeriod = .monthly,
                             for people: [UUID] = []) -> DueItem {
        DueItem(id: id, title: service, due: nil,
                extras: DueExtras(kind: .subscription, price: pence.map { Price(pence: $0, period: period) },
                                  service: service, people: people))
    }

    static let items = [
        subscription("1", "Spotify", pence: 1_199, for: [ella]),
        subscription("2", "Strava", pence: 5_499, .yearly, for: [ella]),
        subscription("3", "Xbox Game Pass", pence: nil, for: [sam]),
        subscription("4", "Netflix", pence: 1_099),
        subscription("5", "Disney+", pence: 899, for: [ella, sam]),
        subscription("6", "The Times", pence: 2_600, for: [gone]),
        DueItem(id: "7", title: "Car insurance", due: nil, extras: DueExtras(kind: .renewal, people: [ella]))
    ]

    @Test func eachPersonThenTheSharedOnes() {
        let shares = SubscriptionReview.shares(Self.items, people: [Self.ella, Self.sam])
        #expect(shares.map(\.person) == [Self.ella, Self.sam, nil])
        #expect(shares.map(\.count) == [2, 1, 3])
        #expect(shares[0].yearlyPence == 1_199 * 12 + 5_499)
        #expect(shares[1].yearlyPence == 0)
        #expect(shares[1].missingPrice == 1)
        // For everyone, for two people, and for someone who has left: each counted once, never split.
        #expect(shares[2].yearlyPence == (1_099 + 899 + 2_600) * 12)
    }

    @Test func theSharesAddUpToTheWholeHousehold() {
        let shares = SubscriptionReview.shares(Self.items, people: [Self.ella, Self.sam])
        let all = Self.items.filter { $0.kind == .subscription }.compactMap(\.extras.price).reduce(0) { $0 + $1.yearlyPence }
        #expect(shares.reduce(0) { $0 + $1.yearlyPence } == all)
        #expect(shares.reduce(0) { $0 + $1.count } == 6)
    }

    @Test func someoneWithNoneIsLeftOut() {
        let shares = SubscriptionReview.shares([Self.subscription("1", "Netflix", pence: 1_099)], people: [Self.ella, Self.sam])
        #expect(shares.map(\.person) == [nil])
        #expect(SubscriptionReview.shares([], people: [Self.ella]).isEmpty)
    }

    @Test func aShareSaysWhatItComesTo() {
        let shares = SubscriptionReview.shares(Self.items, people: [Self.ella, Self.sam])
        let yearly = 1_199 * 12 + 5_499
        #expect(shares[0].text == "2 subscriptions, about \(Price.pounds((yearly + 6) / 12)) a month, \(Price.pounds(yearly)) a year.")
        #expect(shares[1].text == "1 subscription. 1 has no price yet.")
        #expect(shares[0].id == Self.ella.uuidString)
        #expect(shares[2].id == "shared")
    }

    @Test func whoItIsForIsKeptAsIdsAndAnOlderNoteHasNone() throws {
        let extras = DueExtras(kind: .subscription, service: "Spotify", people: [Self.ella])
        let back = try JSONDecoder().decode(DueExtras.self, from: JSONEncoder().encode(extras))
        #expect(back.people == [Self.ella])
        let older = try JSONDecoder().decode(DueExtras.self, from: Data(#"{"kind":"subscription","service":"Spotify"}"#.utf8))
        #expect(older.people.isEmpty)
    }

    /// The question for a brain carries each service and price, and nothing about who it is for.
    @Test func noBrainIsToldWhoASubscriptionIsFor() throws {
        let question = try #require(SubscriptionReview.question(Self.items))
        #expect(!question.contains(Self.ella.uuidString))
        #expect(!question.contains(Self.sam.uuidString))
    }
}
