import Foundation
import Testing
@testable import InglenookCore

/// Each month's counts from food photos, once the names and days have gone. Meals and dates are invented.
@Suite("Food photos by the month")
struct FoodMonthTests {
    static let utc = FoodPhotoTests.utc
    static let robin = UUID()

    static func day(_ stamp: String) -> Date { MealDay.date(stamp, calendar: utc)!.addingTimeInterval(9 * 3_600) }

    static func meal(_ day: String, _ mark: PhotoMealMark? = nil, person: UUID = robin) -> PhotoMeal {
        PhotoMeal(id: UUID(), person: person, day: day, title: "Gran's trifle", mark: mark, inHealth: false)
    }

    /// A meal every other day of December 2026: the 1st, the 3rd and so on, 16 in all. Every fifth is a takeaway
    /// and the one after it a snack.
    static let december: [PhotoMeal] = stride(from: 1, through: 31, by: 2).enumerated().map { place, day in
        meal("2026-12-" + (day < 10 ? "0" : "") + String(day), place % 5 == 0 ? .takeaway : place % 5 == 1 ? .snack : nil)
    }

    static func book(_ meals: [PhotoMeal]) -> FoodPhotoBook {
        var book = FoodPhotoBook()
        for meal in meals { book.keep(meal) }
        return book
    }

    static func lines(_ book: FoodPhotoBook, on day: String) -> [String] {
        book.months(now: Self.day(day), calendar: utc).map { $0.line(now: Self.day(day), calendar: utc) }
    }

    static let whole = "December: 4 takeaways, 3 snacks, from 16 meals you logged"

    @Test func aMonthIsCountedOnceHoweverOftenInglenookOpens() {
        var book = Self.book(Self.december)
        #expect(Self.lines(book, on: "2026-12-31").isEmpty)
        // Opened twice every day until long after the last has gone: the same count all the way.
        var day = Self.day("2027-01-01")
        while day < Self.day("2027-03-01") {
            for _ in 0..<2 {
                book.dropOld(now: day, calendar: Self.utc)
                #expect(book.months(now: day, calendar: Self.utc).map { $0.line(now: day, calendar: Self.utc) } == [Self.whole])
            }
            day = Self.utc.date(byAdding: .day, value: 1, to: day)!
        }
        #expect(book.meals.isEmpty)
    }

    @Test func aLongGapCountsEachMonthOnce() {
        var book = Self.book(Self.december + [Self.meal("2027-01-02", .snack), Self.meal("2027-01-09"), Self.meal("2027-01-16"), Self.meal("2027-01-30")])
        for _ in 0..<3 { book.dropOld(now: Self.day("2027-09-10"), calendar: Self.utc) }
        #expect(book.meals.isEmpty)
        #expect(Self.lines(book, on: "2027-09-10") == ["January: 1 snack, from 4 meals you logged", Self.whole])
        #expect(Self.lines(book, on: "2028-02-10").last?.hasPrefix("December 2026: ") == true)
    }

    @Test func aMonthLoggedInPartSaysSo() {
        // Two weeks of it, whether the meals are still here or have gone.
        var book = Self.book(Array(Self.december.prefix(7)))
        let line = "December, part of the month: 2 takeaways, 2 snacks, from 7 meals you logged"
        #expect(Self.lines(book, on: "2027-01-02") == [line])
        book.dropOld(now: Self.day("2027-06-01"), calendar: Self.utc)
        #expect(Self.lines(book, on: "2027-06-01") == [line])
        // Food photos off while some of it went: what went then isn't in it, so it is part of a month.
        var gap = Self.book(Self.december)
        gap.dropOld(now: Self.day("2027-01-06"), calendar: Self.utc, counting: false)
        #expect(gap.meals.count == 15)
        gap.dropOld(now: Self.day("2027-06-01"), calendar: Self.utc)
        #expect(gap.months(now: Self.day("2027-06-01"), calendar: Self.utc).map(\.isPart) == [true])
        #expect(gap.months(now: Self.day("2027-06-01"), calendar: Self.utc).map(\.meals) == [15])
    }

    @Test func withFoodPhotosOffNothingIsCounted() throws {
        var vault = try FoodPhotoTests.adults(on: false)
        let owner = try #require(vault.profiles.owner)
        vault.foodLog = Self.book([Self.meal("2026-12-03", .takeaway, person: owner)])
        var on = vault
        vault.dropOldFoodPhotos(now: Self.day("2027-06-01"), calendar: Self.utc)
        #expect(vault.foodLog == .empty)
        on.policy.set(Grant(access: .read), for: .foodPhotos)
        on.dropOldFoodPhotos(now: Self.day("2027-06-01"), calendar: Self.utc)
        #expect(on.foodLog.months(now: Self.day("2027-06-01"), calendar: Self.utc).map(\.takeaways) == [1])
    }

    @Test func oneMonthOrAllCanBeDeletedAndStaysDeleted() throws {
        var book = Self.book(Self.december)
        // Half of it gone and half still here when it is deleted.
        book.dropOld(now: Self.day("2027-01-20"), calendar: Self.utc)
        #expect(!book.meals.isEmpty && book.meals.count < Self.december.count)
        let month = try #require(book.months(now: Self.day("2027-01-20"), calendar: Self.utc).first)
        book.forgetMonth(month.id)
        #expect(Self.lines(book, on: "2027-01-20").isEmpty && !book.meals.isEmpty)
        book.dropOld(now: Self.day("2027-01-25"), calendar: Self.utc)
        book.dropOld(now: Self.day("2027-06-01"), calendar: Self.utc)
        #expect(Self.lines(book, on: "2027-06-01").isEmpty && book == .empty)

        var two = Self.book(Self.december + [Self.meal("2027-01-02")])
        two.dropOld(now: Self.day("2027-06-01"), calendar: Self.utc)
        two.forgetMonth(try #require(two.months(now: Self.day("2027-06-01"), calendar: Self.utc).first).id)
        #expect(Self.lines(two, on: "2027-06-01") == [Self.whole])
        two.forgetAllMonths(now: Self.day("2027-06-01"), calendar: Self.utc)
        #expect(two == .empty)
    }

    /// Past the most it holds, the oldest goes early, and is counted all the same.
    @Test func aMealPushedOutIsCounted() {
        var book = FoodPhotoBook()
        for number in 0..<(FoodPhotoBook.maxMeals + 10) { book.keep(Self.meal("2026-12-" + (number % 28 < 9 ? "0" : "") + String(number % 28 + 1))) }
        #expect(book.meals.count == FoodPhotoBook.maxMeals)
        #expect(book.months(now: Self.day("2027-01-02"), calendar: Self.utc).map(\.meals) == [FoodPhotoBook.maxMeals + 10])
    }

    @Test func eachAdultHasTheirOwn() {
        let ella = UUID()
        var book = Self.book([Self.meal("2026-12-03", .takeaway), Self.meal("2026-12-04", .snack, person: ella)])
        book.dropOld(now: Self.day("2027-06-01"), calendar: Self.utc)
        #expect(book.months(for: ella, now: Self.day("2027-06-01"), calendar: Self.utc).map(\.snacks) == [1])
        #expect(book.months(now: Self.day("2027-06-01"), calendar: Self.utc).count == 2)
    }

    @Test func onlyCountsAreKeptAndOnlyHere() throws {
        var vault = try FoodPhotoTests.adults()
        vault.foodLog = Self.book(Self.december)
        vault.foodLog.dropOld(now: Self.day("2027-06-01"), calendar: Self.utc)
        let kept = String(decoding: try JSONEncoder().encode(vault.foodLog), as: UTF8.self)
        for word in ["trifle", "2026-12-", "quarters", "title", "day"] { #expect(!kept.contains(word), "\(word)") }
        let fields = try #require(JSONSerialization.jsonObject(with: Data(kept.utf8)) as? [String: Any])
        let month = try #require((fields["months"] as? [[String: Any]])?.first)
        #expect(Set(month.keys) == ["person", "month", "meals", "takeaways", "snacks", "partOnly"])
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).foodLog == vault.foodLog)
        // As the meals are treated: no copy, no other device, nothing outside the lock.
        #expect(vault.forAnotherDevice().foodLog == .empty)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let travelling = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        for text in [outside, travelling] { #expect(!text.contains("takeaways")) }
    }

    @Test func anOlderBookOpensAndADamagedMonthIsDropped() throws {
        let person = UUID().uuidString
        let old = try JSONDecoder().decode(FoodPhotoBook.self, from: Data(#"{"meals":[]}"#.utf8))
        #expect(old == .empty)
        let text = #"{"months":[{"person":"\#(person)","month":"2026-11","meals":3,"snacks":-2},{"person":"\#(person)","month":"Tuesday"},7],"forgottenMonths":"later"}"#
        let read = try JSONDecoder().decode(FoodPhotoBook.self, from: Data(text.utf8))
        #expect(Self.lines(read, on: "2026-12-30") == ["November: 3 meals you logged"])
    }

    @Test func theWordsAreKindAndNoOtherScreenHasThem() throws {
        for words in [Self.whole, FoodPhotos.monthsFooter].map({ $0.lowercased() }) {
            for blame in ["junk", "unhealthy", "too much", "too many", "only had", "should", "more than", "fewer", "streak", "\u{2014}"] { #expect(!words.contains(blame), "\(words)") }
        }
        let files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "Shared/Briefing", "Shared/Intents", "Shared/Brain", "ShareExtension", "Sources/InglenookCore/Family",
                                                            "Sources/InglenookCore/Sync", "Sources/InglenookCore/Connector", "Sources/InglenookCore/Brain", "Sources/InglenookCore/HomeLink"])
        let board = try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]).filter { $0.path.contains("Board") }
        #expect(!files.isEmpty && !board.isEmpty)
        for file in files + board {
            for word in ["FoodMonth", "foodLog"] { #expect(!file.source.contains(word), "\(file.path) names \(word)") }
        }
    }
}
