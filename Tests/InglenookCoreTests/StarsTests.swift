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

    @Test func tradingTakesTheStarsAndKeepsTheRest() throws {
        var book = book
        let film = StarReward(name: "Choose the film", stars: 3)
        book.setReward(film)
        book.save("Sam", for: film)
        for day in 10...14 {
            book.award(for: "bins", person: "Sam", on: date("2026-12-\(day)T10:00:00Z"), calendar: london)
        }
        #expect(book.progress(for: "Sam") == "3 of 3")
        #expect(book.needed(for: film, by: "Sam") == 0)
        let made = book.trade(film.id, for: "Sam", on: date("2026-12-14T18:00:00Z"), calendar: london)
        let trade = try #require(made)
        #expect(trade.day == "2026-12-14")
        #expect(book.total(for: "Sam") == 2)
        #expect(book.progress(for: "Sam") == "2 of 3")
        #expect(book.trades(for: "Sam") == [trade])
        // Not enough now, so nothing is taken.
        let again = book.trade(film.id, for: "Sam", on: date("2026-12-14T18:01:00Z"), calendar: london)
        #expect(again == nil)
        #expect(book.total(for: "Sam") == 2)
        #expect(book.needed(for: film, by: "Sam") == 1)
        // Undo gives them back, once.
        book.undoTrade(trade.id)
        book.undoTrade(trade.id)
        #expect(book.total(for: "Sam") == 5)
        #expect(book.trades(for: "Sam").isEmpty)
        #expect(book.progress(for: "Ella") == nil)
    }

    @Test func whatIsLeftIsSaidFirst() {
        var book = book
        let trip = StarReward(name: "Cinema trip", stars: 5)
        book.setReward(trip)
        #expect(book.left(for: "Sam") == nil)
        book.save("Sam", for: trip)
        book.award(for: "bins", person: "Sam", on: date("2026-12-10T10:00:00Z"), calendar: london)
        book.award(for: "bins", person: "Sam", on: date("2026-12-11T10:00:00Z"), calendar: london)
        #expect(book.left(for: "Sam") == "3 more for Cinema trip")
        #expect(book.progress(for: "Sam") == "2 of 5")
        for day in 12...16 {
            book.award(for: "bins", person: "Sam", on: date("2026-12-\(day)T10:00:00Z"), calendar: london)
        }
        #expect(book.left(for: "Sam") == "Enough for Cinema trip")
    }

    @Test func whatTheyCanAffordComesFirst() {
        var book = book
        let film = StarReward(name: "Choose the film", stars: 2)
        let pizza = StarReward(name: "Pizza night", stars: 4)
        let trip = StarReward(name: "Cinema trip", stars: 20)
        [trip, pizza, film].forEach { book.setReward($0) }
        for day in 10...14 {
            book.award(for: "bins", person: "Sam", on: date("2026-12-\(day)T10:00:00Z"), calendar: london)
        }
        // Five stars: the film and pizza are within reach, the trip is not.
        #expect(book.rewardsAffordableFirst(for: "Sam").map(\.name) == ["Choose the film", "Pizza night", "Cinema trip"])
        #expect(book.rewardsAffordableFirst(for: "Ella").map(\.name) == ["Choose the film", "Pizza night", "Cinema trip"])
        book.setReward(StarReward(name: "Stay up late", stars: 30))
        #expect(book.rewardsAffordableFirst(for: "Sam").last?.name == "Stay up late")
    }

    @Test func aChildsScreenIsTheirStars() {
        #expect(StarBook.title(for: "Percy") == "Percy's stars")
        #expect(StarBook.title(for: "James") == "James's stars")
        #expect(Possessive.of(" Ella ") == "Ella's")
        #expect(Possessive.of("") == "")
        #expect(Possessive.of("Me") == "My", "You, before you have given your name.")
    }

    @Test func aRewardForOneChildIsNotTheOthers() {
        var book = book
        book.setReward(StarReward(name: "Later bedtime", stars: 5, person: "Ella"))
        book.setReward(StarReward(name: "Choose the film", stars: 2))
        #expect(book.rewards(for: "Ella").map(\.name) == ["Choose the film", "Later bedtime"])
        #expect(book.rewards(for: "Sam").map(\.name) == ["Choose the film"])
        let hers = book.rewards(for: "Ella")[1]
        for day in 10...16 {
            book.award(for: "bins", person: "Sam", on: date("2026-12-\(day)T10:00:00Z"), calendar: london)
        }
        let taken = book.trade(hers.id, for: "Sam", on: date("2026-12-16T18:00:00Z"), calendar: london)
        #expect(taken == nil)
        // Someone who doesn't collect stars can't trade, whatever is on the list.
        let alex = book.trade(book.rewards(for: "Alex")[0].id, for: "Alex", on: date("2026-12-16T18:00:00Z"), calendar: london)
        #expect(alex == nil)
    }

    @Test func changingARewardKeepsWhoIsSavingForIt() {
        var book = book
        var trip = StarReward(name: "Cinema trip", stars: 20)
        book.setReward(trip)
        book.save("Sam", for: trip)
        #expect(book.isSaving("Sam", for: trip))
        trip = StarReward(id: trip.id, name: "Cinema and popcorn", stars: 25)
        book.setReward(trip)
        #expect(book.goal(for: "Sam")?.name == "Cinema and popcorn")
        #expect(book.goal(for: "Sam")?.target == 25)
        #expect(book.rewards.count == 1)
        // Made Ella's, it is no longer what Sam is saving for.
        book.setReward(StarReward(id: trip.id, name: "Cinema and popcorn", stars: 25, person: "Ella"))
        #expect(book.goal(for: "Sam") == nil)
        book.save("Ella", for: book.rewards[0])
        book.deleteReward(trip.id)
        #expect(book.rewards.isEmpty)
        #expect(book.goal(for: "Ella") == nil)
        // A reward with no name isn't kept.
        book.setReward(StarReward(name: "  ", stars: 5))
        #expect(book.rewards.isEmpty)
    }

    /// A book saved before there were rewards: its goals become them, once.
    @Test func oldGoalsBecomeRewards() throws {
        let old = #"{"on":true,"people":["Sam"],"goals":[{"person":"Sam","name":"Cinema trip","target":20}],"spent":{"Sam":4}}"#
        let book = try JSONDecoder().decode(StarBook.self, from: Data(old.utf8))
        #expect(book.rewards(for: "Sam").map(\.name) == ["Cinema trip"])
        #expect(book.isSaving("Sam", for: book.rewards[0]))
        let again = try JSONDecoder().decode(StarBook.self, from: JSONEncoder().encode(book))
        #expect(again == book)
    }

    @Test func resettingAPersonForgetsTheirTrades() {
        var book = book
        let film = StarReward(name: "Choose the film", stars: 1)
        book.setReward(film)
        for person in ["Sam", "Ella"] {
            book.award(for: "bins-\(person)", person: person, on: date("2026-12-15T10:00:00Z"), calendar: london)
            book.trade(film.id, for: person, on: date("2026-12-15T11:00:00Z"), calendar: london)
        }
        book.reset("Sam")
        #expect(book.trades(for: "Sam").isEmpty)
        #expect(book.trades(for: "Ella").count == 1)
        #expect(book.rewards.count == 1)
    }

    @Test func aChildsListIsTodayThenLaterThisWeek() {
        let now = date("2026-12-15T16:00:00Z")
        func item(_ id: String, _ due: String?, person: String? = "Sam", done: Bool = false) -> FamilyReminder {
            FamilyReminder(id: id, title: id, due: due.map(date), listID: "list", person: person, repeats: .weekly, isDone: done)
        }
        let list = ChildChores.build([
            item("next week", "2026-12-22T09:00:00Z"), item("saturday", "2026-12-19T09:00:00Z"),
            item("tonight", "2026-12-15T19:00:00Z"), item("late", "2026-12-13T09:00:00Z"), item("any day", nil),
            item("tomorrow", "2026-12-16T00:00:00Z"), item("Ella's", "2026-12-15T09:00:00Z", person: "Ella"),
            item("done", "2026-12-15T09:00:00Z", done: true), item("no one's", "2026-12-15T09:00:00Z", person: nil),
        ], person: "Sam", now: now, calendar: london)
        #expect(list.today.map(\.id) == ["late", "tonight", "any day"])
        #expect(list.later.map(\.id) == ["tomorrow", "saturday"])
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
