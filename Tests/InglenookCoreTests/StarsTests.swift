import Foundation
import Testing
@testable import InglenookCore

/// Chore stars. Invented family: Sam and Ella collect stars, Alex doesn't.
@Suite("Chore stars")
struct StarsTests {
    var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    var book: StarBook { StarBook(on: true, people: ["Sam", "Ella"]) }

    @Test func aFreshBookIsOff() {
        var off = StarBook.off
        #expect(!off.on)
        let result1 = off.award(for: "bins", person: "Sam", on: date("2026-12-15T09:00:00Z"), calendar: london)

        #expect(result1 == nil)
        #expect(!Vault.fresh.stars.on)
    }

    @Test func oneAwardPerChorePerDay() {
        var book = book
        let morning = date("2026-12-15T08:00:00Z")
        let result2 = book.award(for: "bins", person: "Sam", on: morning, calendar: london)

        #expect(result2?.stars == 1)
        let result3 = book.award(for: "bins", person: "Sam", on: morning.addingTimeInterval(3600), calendar: london)

        #expect(result3 == nil)
        let result4 = book.award(for: "bins", person: "Sam", on: morning.addingTimeInterval(86_400), calendar: london)

        #expect(result4 != nil)
        #expect(book.total(for: "Sam") == 2)
    }

    @Test func eachChoreHasItsValue() {
        var book = book
        book.setValue(3, for: "dishes")
        book.setValue(9, for: "hoover")
        #expect(book.value(of: "hoover") == StarBook.maxStarsPerChore)
        #expect(book.value(of: "bins") == 1)
        book.award(for: "dishes", person: "Ella", on: date("2026-12-15T18:00:00Z"), calendar: london)
        #expect(book.total(for: "Ella") == 3)
    }

    @Test func undoTakesBackTheDaysAward() {
        var book = book
        let award = book.award(for: "bins", person: "Sam", on: date("2026-12-15T08:00:00Z"), calendar: london)
        #expect(award?.day == "2026-12-15")
        book.undoAward(choreID: "bins", day: "2026-12-15")
        #expect(book.total(for: "Sam") == 0)
        // And the chore can earn its star again that day.
        let result5 = book.award(for: "bins", person: "Sam", on: date("2026-12-15T09:00:00Z"), calendar: london)

        #expect(result5 != nil)
    }

    @Test func thisWeekAcrossAYearBoundary() {
        var book = book
        // Monday 28 December 2026 to Sunday 3 January 2027 is one week.
        book.award(for: "bins", person: "Sam", on: date("2026-12-27T10:00:00Z"), calendar: london)
        book.award(for: "bins", person: "Sam", on: date("2026-12-30T10:00:00Z"), calendar: london)
        book.award(for: "bins", person: "Sam", on: date("2027-01-02T10:00:00Z"), calendar: london)
        book.award(for: "bins", person: "Sam", on: date("2027-01-04T10:00:00Z"), calendar: london)
        #expect(book.thisWeek(for: "Sam", now: date("2027-01-01T12:00:00Z"), calendar: london) == 2)
        #expect(book.total(for: "Sam") == 4)
    }

    @Test func claimingSpendsTheTargetAndKeepsTheRest() {
        var book = book
        book.setGoal(StarGoal(person: "Sam", name: "Cinema trip", target: 3), for: "Sam")
        for day in 10...14 {
            book.award(for: "bins", person: "Sam", on: date("2026-12-\(day)T10:00:00Z"), calendar: london)
        }
        #expect(book.progress(for: "Sam") == "3 of 3")
        let claimed = book.claim(goalFor: "Sam")
        #expect(claimed)
        #expect(book.total(for: "Sam") == 2)
        #expect(book.progress(for: "Sam") == "2 of 3")
        let again = book.claim(goalFor: "Sam")
        #expect(!again)
        #expect(book.progress(for: "Ella") == nil)
    }

    @Test func goalsAreTidied() {
        let goal = StarGoal(person: "Ella", name: "  A very long name for a goal that goes on and on and on  ", target: 5000)
        #expect(goal.name.count <= StarGoal.maxNameLength)
        #expect(goal.target == StarGoal.maxTarget)
        var book = book
        book.setGoal(StarGoal(person: "Ella", name: "   ", target: 5), for: "Ella")
        #expect(book.goal(for: "Ella") == nil)
    }

    @Test func theOldestAwardsDropOffButTheTotalStays() {
        var book = book
        let start = date("2020-01-01T10:00:00Z")
        for index in 0..<(StarBook.maxAwards + 5) {
            book.award(for: "bins", person: "Sam", on: start.addingTimeInterval(Double(index) * 86_400), calendar: london)
        }
        #expect(book.awards.count == StarBook.maxAwards)
        #expect(book.total(for: "Sam") == StarBook.maxAwards + 5)
    }

    @Test func someoneNotCollectingGetsNone() {
        var book = book
        let result6 = book.award(for: "bins", person: "Alex", on: date("2026-12-15T08:00:00Z"), calendar: london)

        #expect(result6 == nil)
        let result7 = book.award(for: "bins", person: nil, on: date("2026-12-15T08:00:00Z"), calendar: london)

        #expect(result7 == nil)
        #expect(book.total(for: "Alex") == 0)
    }

    @Test func resetAndDelete() {
        var book = book
        let award = book.award(for: "bins", person: "Sam", on: date("2026-12-15T08:00:00Z"), calendar: london)
        book.award(for: "bins", person: "Ella", on: date("2026-12-15T08:00:00Z"), calendar: london)
        book.delete(award?.id ?? "")
        #expect(book.total(for: "Sam") == 0)
        book.reset("Ella")
        #expect(book.awards.isEmpty)
    }

    @Test func anAwardHasNoTitle() throws {
        var book = book
        book.award(for: "x-reminder-id", person: "Sam", on: date("2026-12-15T08:00:00Z"), calendar: london)
        let text = try #require(String(data: JSONEncoder().encode(book), encoding: .utf8))
        #expect(!text.contains("title"))
    }

    @Test func aVaultSavedBeforeStarsStillOpens() throws {
        var vault = Vault()
        vault.stars = book
        let key = VaultCrypto.newKey()
        #expect(try VaultCrypto.open(VaultCrypto.seal(vault, key: key), key: key).stars == book)
        #expect(vault.forAnotherDevice().stars == book)

        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault())) as? [String: Any])
        object.removeValue(forKey: "stars")
        let older = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder().decode(Vault.self, from: older).stars == .off)
    }
}
