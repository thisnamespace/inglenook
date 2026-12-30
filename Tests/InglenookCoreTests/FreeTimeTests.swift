import Foundation
import Testing
@testable import InglenookCore

/// "What could we do on Saturday?" An invented family.
@Suite("Something to do")
struct FreeTimeTests {
    static let utc = DueTests.utc
    static let sam = FamilyProfile(name: "Sam"), ella = FamilyProfile(name: "Ella")
    static let percy = FamilyProfile(name: "Percy", stage: .child, birthMonth: 6, birthYear: 2021, likes: [ProfileTag(text: "baking")],
                                   dislikes: [ProfileTag(text: "football")])

    /// In May 2027, when the 12th is a Wednesday.
    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2027, month: 5, day: day, hour: hour, minute: minute)) ?? Date()
    }

    static func read(_ text: String, now: Date = at(12, 9)) -> FreeTimeQuestion? {
        FreeTimeQuestion.read(text, people: [sam, ella, percy], now: now, calendar: utc)
    }

    @Test func theTimeAskedAboutIsRead() {
        #expect(Self.read("What could we do on Saturday?") == FreeTimeQuestion(start: Self.at(15, 10), end: Self.at(15, 16), who: []))
        #expect(Self.read("what can we do on Saturday afternoon") == FreeTimeQuestion(start: Self.at(15, 13), end: Self.at(15, 17), who: []))
        #expect(Self.read("Where could we go this weekend?")?.start == Self.at(15, 10))
        #expect(Self.read("What shall we do with Percy tomorrow morning?") == FreeTimeQuestion(start: Self.at(13, 9), end: Self.at(13, 12), who: [Self.percy.id]))
    }

    @Test func todayStartsFromNow() {
        #expect(Self.read("What could we do today?", now: Self.at(12, 14, 7)) == FreeTimeQuestion(start: Self.at(12, 14, 15), end: Self.at(12, 18), who: []))
        // Too late to begin anything, and no other day was meant.
        #expect(Self.read("What could we do today?", now: Self.at(12, 17, 40)) == nil)
        #expect(Self.read("Give us something to do", now: Self.at(12, 17, 40))?.start == Self.at(13, 10))
        // A Sunday is the weekend that is left.
        #expect(Self.read("What can we do this weekend?", now: Self.at(16, 9))?.start == Self.at(16, 10))
    }

    @Test(arguments: ["What can we do?", "What can we do about the clash on Saturday?", "What is there to do today?", "What's on on Saturday?",
                      "What do we need to do tomorrow?", "Any ideas for dinner on Saturday?", "Ideas", "What could we do yesterday?"])
    func anythingElseGoesOnAsBefore(_ question: String) {
        #expect(Self.read(question) == nil)
    }

    @Test func theIdeasSuitWhoIsFreeAndTheWeather() throws {
        let question = try #require(Self.read("What could we do on Saturday?"))
        let people = [Self.sam, Self.ella, Self.percy]
        let dry = WeatherDay(date: Self.at(15, 0), symbol: "", words: "Sunny", high: 18, low: 9, rainChance: 0.1)
        let words = FreeTimeAnswer.words(question, people: people, free: [Self.sam.id, Self.percy.id], weather: dry, now: Self.at(12, 9), calendar: Self.utc)
        #expect(words.hasPrefix("Sam and Percy look free on Saturday, 10:00 to 16:00. Sunny, 18°. You could bake something together (Percy likes baking), "))
        #expect(!words.contains("ball to the park"), "Percy doesn't like football")
        #expect(words.hasSuffix("Days out has places to go."))
        let wet = WeatherDay(date: Self.at(15, 0), symbol: "", words: "Rain", high: 9, low: 4, rainChance: 0.8)
        let found = FreeTimeAnswer.ideas(for: people, start: question.start, end: question.end, weather: wet, calendar: Self.utc)
        #expect(found.count == FreeTimeAnswer.show)
        #expect(found.allSatisfy { idea in FreeTimeIdea.all.first { $0.words == idea.words }?.outdoors == false })
    }

    @Test func agesAndTimeAreKeptTo() {
        let baby = FamilyProfile(name: "Robin", stage: .child, birthMonth: 1, birthYear: 2026)
        func ideas(_ who: [FamilyProfile], hours: Int) -> [FreeTimeIdea] {
            FreeTimeAnswer.ideas(for: who, start: Self.at(15, 10), end: Self.at(15, 10 + hours), weather: nil, calendar: Self.utc)
                .compactMap { idea in FreeTimeIdea.all.first { $0.words == idea.words } }
        }
        #expect(ideas([Self.sam, baby], hours: 6).allSatisfy { $0.ages.contains(1) && !$0.adultsOnly })
        #expect(ideas([Self.percy], hours: 1).allSatisfy { $0.minutes <= 60 })
        #expect(!ideas([Self.sam, Self.ella], hours: 6).isEmpty)
    }

    @Test func notReadIsNotFree() throws {
        let question = try #require(Self.read("What could we do on Saturday?"))
        func words(_ free: [UUID]?, people: [FamilyProfile] = [Self.sam, Self.ella, Self.percy]) -> String {
            FreeTimeAnswer.words(question, people: people, free: free, weather: nil, now: Self.at(12, 9), calendar: Self.utc)
        }
        #expect(words(nil).hasPrefix("Inglenook can't see the calendar, so this is for Sam, Ella and Percy on Saturday"))
        #expect(words([]).hasPrefix("Everyone looks busy on Saturday, 10:00 to 16:00. For another time, you could "))
        #expect(words([Self.sam.id, Self.ella.id, Self.percy.id]).hasPrefix("Everyone looks free on Saturday"))
        #expect(words([], people: []).hasPrefix("Some ideas on Saturday, 10:00 to 16:00. You could "))
    }

    @Test func aDislikeIsOfferedAfterTwoAndOnlyOnce() {
        var book = OutingBook.empty
        func visit(_ day: Int, _ rating: OutingRating) {
            book.set(Outing(place: OutingPlace(name: "Hall \(day)", kind: .museum), day: "2027-04-0\(day)", who: [Self.sam.id],
                            ratings: [Self.sam.id: rating], asked: true))
        }
        visit(1, .notForMe)
        #expect(book.dislikeToOffer(profiles: [Self.sam]) == nil)
        visit(2, .notForMe)
        #expect(book.dislikeToOffer(profiles: [Self.sam])?.kind == .museum)
        #expect(book.likeToOffer(profiles: [Self.sam]) == nil)
        var knows = Self.sam
        knows.dislikes = [ProfileTag(text: "museums")]
        #expect(book.dislikeToOffer(profiles: [knows]) == nil)
        knows = Self.sam
        knows.likes = [ProfileTag(text: "museums")]
        #expect(book.dislikeToOffer(profiles: [knows]) == nil)
        book.declineDislike(.museum, for: Self.sam.id)
        #expect(book.dislikeToOffer(profiles: [Self.sam]) == nil)
        // A no to the dislike is not a no to a like, should they change their mind.
        #expect(book.declined.count == 1)
        visit(3, .loved)
        #expect(book.dislikeToOffer(profiles: [Self.sam]) == nil)
    }
}
