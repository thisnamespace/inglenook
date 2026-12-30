import Foundation

// What a long run of statements says (Michael, 29 Dec 2026: "back fill it for as far as I can get statements to
// learn habits"). Worked out afresh each time from the monthly totals, so there is no habit to keep, and no
// payment is needed once a statement has been added up. It says what has been usual, never what should be.

public enum MoneyHabits {
    /// The fewest whole months that make a habit, and a year for anything about the time of year.
    static let fewest = 3
    static let aYear = 12
    /// A difference smaller than this isn't worth a line: a month.
    static let worthSaying = 2_000

    /// What is usual, the plainest first. Empty until there are three whole months.
    public static func lines(_ kept: MoneyMonths, today: StatementDay) -> [String] {
        let pages = Savings.wholeMonths(kept, today: today)
        guard pages.count >= fewest else { return [] }
        return ranges(pages) + trend(pages) + season(pages) + ahead(pages, today: today)
    }

    private static func pence(_ page: MoneyMonthPage, _ category: MoneyCategory) -> Int { page.rows.first { $0.category == category }?.pence ?? 0 }

    /// "Food shopping is usually £350 to £420 a month.": the middle half of the last year, for the three
    /// biggest categories, so one odd month doesn't stretch it.
    static func ranges(_ pages: [MoneyMonthPage]) -> [String] {
        let year = pages.prefix(aYear)
        return MoneyCategory.allCases.filter { $0.isSpending && $0 != .other }
            .map { category in (category, year.map { pence($0, category) }.sorted()) }
            .filter { $0.1[$0.1.count / 2] >= worthSaying }
            .sorted { $0.1[$0.1.count / 2] > $1.1[$1.1.count / 2] }.prefix(3)
            .map { category, amounts in
                let low = pounds(amounts[amounts.count / 4]), high = pounds(amounts[amounts.count - 1 - amounts.count / 4])
                return low == high ? "\(category.label) is usually about £\(low) a month." : "\(category.label) is usually £\(low) to £\(high) a month."
            }
    }

    /// The last three whole months against the same three a year before: "Eating out is £45 a month up on a year ago."
    static func trend(_ pages: [MoneyMonthPage]) -> [String] {
        let now = pages.prefix(3)
        let then = now.compactMap { page in pages.first { $0.month.month == page.month.month && $0.month.year == page.month.year - 1 && sameAccounts($0, page) } }
        guard now.count == 3, then.count == 3 else { return [] }
        return MoneyCategory.allCases.filter { $0.isSpending && $0 != .other }.compactMap { category -> (Int, String)? in
            let change = (now.reduce(0) { $0 + pence($1, category) } - then.reduce(0) { $0 + pence($1, category) }) / 3
            guard abs(change) >= worthSaying else { return nil }
            return (abs(change), "\(category.label) is about £\(pounds(abs(change))) a month \(change > 0 ? "up" : "down") on a year ago.")
        }
        .sorted { $0.0 > $1.0 }.prefix(3).map(\.1)
    }

    /// "December is your dearest month, about £600 more than most." Needs a whole year.
    static func season(_ pages: [MoneyMonthPage]) -> [String] {
        let year = Array(pages.prefix(aYear))
        guard year.count == aYear, Set(year.map(\.month.month)).count == aYear, let most = year.max(by: { $0.spent < $1.spent }) else { return [] }
        let usual = year.map(\.spent).sorted()[aYear / 2]
        guard usual > 0, (most.spent - usual) * 5 >= usual else { return [] }
        return ["\(name(most.month)) was your dearest month, about £\(pounds(most.spent - usual)) more than most."]
    }

    /// "Last January came to £2,140.": the month that is running, a year ago, so it isn't a surprise.
    static func ahead(_ pages: [MoneyMonthPage], today: StatementDay) -> [String] {
        let next = MoneyMonth(today).next
        guard let last = pages.first(where: { $0.month.month == next.month && $0.month.year == next.year - 1 }) else { return [] }
        return ["\(name(next)) is next. Last year it came to £\(pounds(last.spent))."]
    }

    private static func sameAccounts(_ one: MoneyMonthPage, _ other: MoneyMonthPage) -> Bool {
        Set(one.accounts.map { $0.name.lowercased() }) == Set(other.accounts.map { $0.name.lowercased() })
    }

    private static func name(_ month: MoneyMonth) -> String { Dates.months[month.month - 1].capitalized }

    /// Whole pounds, with a comma: a habit isn't true to the penny.
    private static func pounds(_ pence: Int) -> String { String(MoneyText.pounds((max(pence, 0) + 50) / 100 * 100).dropFirst()) }
}
