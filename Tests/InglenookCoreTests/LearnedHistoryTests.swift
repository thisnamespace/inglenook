import Foundation
import Testing
@testable import InglenookCore

// "What have you noticed?": what a cloud brain is given and what is taken from its answer (Michael,
// 26 Dec 2026). Everything here is invented (rule 7).

@Suite("What have you noticed?")
struct LearnedHistoryTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    static let now = utc.date(from: DateComponents(year: 2027, month: 5, day: 15))!

    static let alex = FamilyProfile(name: "Alex")
    static let sam = FamilyProfile(name: "Sam", stage: .child, birthMonth: 3, birthYear: 2018,
                                   likes: [ProfileTag(text: "castles"), ProfileTag(text: "his friend Robin")])

    static func vault(on: Bool = true, outings: Int = 3) -> Vault {
        var vault = Vault()
        vault.profiles.people = [alex, sam]
        vault.policy.set(Grant(access: .read, cloudVisibility: .summary), for: .profiles)
        vault.outings.mayAskWhatWasNoticed = on
        for day in 0..<outings {
            vault.outings.set(Outing(place: OutingPlace(name: "Thornby Castle \(day)", kind: .castle), day: "2027-04-0\(day + 1)",
                                     who: [alex.id, sam.id], ratings: [alex.id: .fine, sam.id: .loved], goAgain: true, asked: true))
        }
        return vault
    }

    static func made(_ vault: Vault, brain: BrainKind = .claude) -> Result<LearnedHistory, LearnedHistory.Refusal> {
        do { return .success(try LearnedHistory.make(vault: vault, brain: brain, now: now, calendar: utc)) } catch { return .failure(error) }
    }

    @Test func noNamePlaceOrDateIsEverInIt() throws {
        let history = try Self.made(Self.vault()).get()
        for word in ["Alex", "Sam", "Robin", "Thornby", "2027", "2018", "April"] {
            #expect(!history.text.contains(word), "\(word)")
        }
        #expect(history.text.contains("child, 8 to 11"))
        #expect(history.text.contains("castles"))
        #expect(Set(history.names.values) == ["Alex", "Sam"])
        #expect(!LearnedHistory.instructions.contains("Alex"))
    }

    @Test func nothingGoesUntilEveryPartIsOn() {
        #expect(Self.made(Self.vault(on: false)) == .failure(.off))
        #expect(Self.made(Self.vault(outings: 2)) == .failure(.notEnough))
        #expect(Self.made(Self.vault(), brain: .onDevice) == .failure(.onlyOnDevice))
        var closed = Self.vault()
        closed.policy.set(Grant(access: .read, cloudVisibility: .none), for: .profiles)
        #expect(Self.made(closed) == .failure(.profilesNotShared))
        #expect(!Vault().outings.mayAskWhatWasNoticed)
    }

    @Test func aDayMarkedOnlyMeStaysOut() throws {
        var vault = Self.vault(outings: 4)
        #expect(try Self.made(vault).get().text.components(separatedBy: "castles: ").count == 5)
        let hidden = try #require(vault.outings.outings.first)
        vault.onlyMe.set(OnlyMeMark(kind: .outing, itemID: hidden.id.uuidString))
        #expect(try Self.made(vault).get().text.components(separatedBy: "castles: ").count == 4)
    }

    @Test func namesComeBackAndOddLinesAreDropped() {
        let history = LearnedHistory(text: "", names: [1: "Sam", 2: "Alex"])
        let reply = """
        Here is what I found:
        - Person 1 and Person 2 both enjoy castles together.
        - Person 7 likes the beach a great deal.
        - People like going out at weekends.
        - Person 1 should look at https://example.com for more.
        - None
        - Person 1 and Person 2 both enjoy castles together.
        """
        #expect(history.patterns(in: reply) == ["Sam and Alex both enjoy castles together."])
    }

    @Test func theSwitchIsKeptAndAnOlderVaultStartsOff() throws {
        let vault = Self.vault()
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).outings.mayAskWhatWasNoticed)
        #expect(try JSONDecoder().decode(OutingBook.self, from: Data("{}".utf8)).mayAskWhatWasNoticed == false)
    }
}
