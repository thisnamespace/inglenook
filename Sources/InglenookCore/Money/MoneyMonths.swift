import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Each month's totals and a budget for each category (Michael, 27 Dec 2026: "yes to keeping monthly
// totals and budgets, listed in Settings with delete and export. Not individual payments"). A statement
// is still read and dropped: what stays is one figure for each category in each month, never a payment,
// a shop or a number from the statement. In the vault as bills' prices are, and with the money lock on
// in its locked store (`MoneyStore.months`). No brain, widget, other device or person is given any of it.

/// The totals the person chose to keep, and their budgets.
public struct MoneyMonths: Codable, Sendable, Hashable {
    /// What one statement added to one month.
    public struct Part: Codable, Sendable, Hashable, Identifiable {
        public let id: UUID
        /// The account, by the name the person gave it.
        public let account: String
        let year: Int
        let monthNumber: Int
        /// The first and last day of the month it counts, so no day of an account is counted twice.
        public let first: Int
        public let last: Int
        /// Pence by `MoneyCategory`: spent, with refunds taken off, or for money in what came in. By raw
        /// value, so a category from a newer version stays.
        public let totals: [String: Int]
        /// The statement's salted fingerprint, to know the same one again.
        let statement: String

        init(id: UUID = UUID(), account: String, month: MoneyMonth, first: Int, last: Int, totals: [String: Int], statement: String) {
            self.id = id
            self.account = account
            year = month.year
            monthNumber = month.month
            self.first = first
            self.last = last
            self.totals = totals
            self.statement = statement
        }

        enum CodingKeys: String, CodingKey { case id, account, year, monthNumber, first, last, totals, statement }

        /// Days that can't be are refused, so nothing that adds up a month has to allow for them.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            account = try c.decode(String.self, forKey: .account)
            year = try c.decode(Int.self, forKey: .year)
            monthNumber = try c.decode(Int.self, forKey: .monthNumber)
            first = try c.decode(Int.self, forKey: .first)
            last = try c.decode(Int.self, forKey: .last)
            totals = try c.decode([String: Int].self, forKey: .totals)
            statement = try c.decode(String.self, forKey: .statement)
            guard first <= last, StatementDay(year: year, month: monthNumber, day: first) != nil,
                  StatementDay(year: year, month: monthNumber, day: last) != nil else {
                throw DecodingError.dataCorruptedError(forKey: .first, in: c, debugDescription: "Not days of a month")
            }
        }

        public var month: MoneyMonth { MoneyMonth(year: year, month: monthNumber) }

        func pence(_ category: MoneyCategory) -> Int { totals[category.rawValue] ?? 0 }

        /// The same days of the same account, or the same statement under another name.
        func repeats(_ other: Part) -> Bool {
            month == other.month && (statement == other.statement
                || MoneyMonths.isSame(account, other.account) && first <= other.last && other.first <= last)
        }
    }

    public private(set) var parts: [Part] = []
    /// Pence a month, by `MoneyCategory`'s raw value.
    private var budgets: [String: Int] = [:]
    /// Random, made with the first statement kept, so a fingerprint here matches nothing anywhere else.
    /// More than one only after two sets of totals came together (`merge`).
    private var salts: [Data] = []
    /// Payments the person said aren't regular, each as a salted fingerprint, so they aren't asked again.
    private var settled: Set<String> = []
    /// The person's own category for a place, by a salted fingerprint of its name: the name isn't here.
    private var sorted: [String: String] = [:]

    public init() {}

    public static let empty = MoneyMonths()

    enum CodingKeys: String, CodingKey { case parts, budgets, salts, settled, sorted }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One part this version can't read is left out, not every month (`VaultLoss` keeps the file).
        parts = (try c.decodeIfPresent([Lenient<Part>].self, forKey: .parts) ?? []).compactMap(\.value)
        budgets = try c.decodeIfPresent([String: Int].self, forKey: .budgets) ?? [:]
        salts = try c.decodeIfPresent([Data].self, forKey: .salts) ?? []
        settled = try c.decodeIfPresent(Set<String>.self, forKey: .settled) ?? []
        sorted = try c.decodeIfPresent([String: String].self, forKey: .sorted) ?? [:]
    }

    public var isEmpty: Bool { parts.isEmpty && budgets.isEmpty && settled.isEmpty && sorted.isEmpty }

    /// Every account with something in, by name.
    public var accounts: [String] { Self.names(parts) }

    /// The months with something in, newest first.
    public var months: [MoneyMonth] { Set(parts.map(\.month)).sorted(by: >) }

    /// What is in for a month, no day of an account more than once.
    public func parts(in month: MoneyMonth) -> [Part] { Self.once(parts.filter { $0.month == month }) }

    // MARK: Keeping a statement

    public enum Problem: Error, Equatable, LocalizedError {
        case noName, longName, numberInName
        /// The statement was kept before, under this name.
        case alreadyIn(String)
        /// Every day of it is in for this account.
        case nothingNew(String)

        public var errorDescription: String? {
            switch self {
            case .noName: "Give the account a name first, such as Puffin card."
            case .longName: "That name is long. Up to \(MoneyMonths.longestName) characters is enough."
            case .numberInName: "Leave the account number out. A name such as Puffin card is enough."
            case .alreadyIn(let name): "This statement is already in, as \(name), so it isn't counted again."
            case .nothingNew(let name): "\(name) already has every day of this statement, so it isn't counted again."
            }
        }
    }

    /// What keeping a statement did.
    public struct Kept: Sendable, Equatable {
        public let account: String
        public let months: [MoneyMonth]
        /// The same statement was in already, and its totals were worked out again.
        public let again: Bool
        /// It has every day of something kept before for the account, so that went.
        public let tookPlace: Bool
        /// Some of its days were in already, and only the others were counted.
        public let newDaysOnly: Bool

        /// The first for this account, beside others already in.
        public let joinsOthers: Bool
        /// The days its totals were kept for.
        let covered: [ClosedRange<StatementDay>]

        /// "Kept November 2026 and December 2026 for Puffin card." Statements kept before the account had a
        /// name may have counted a payment to it as spent, and only sharing them again puts that right.
        public var text: String {
            "Kept \(MoneyMonths.list(months.map(\.label))) for \(account)."
                + (joinsOthers ? " If you pay money into it from an account kept earlier, share that statement again so the payment isn't counted as spending." : "")
        }

        /// Before it is kept: what is already in, so nothing is replaced without a word. Nil with nothing to say.
        public var notice: String? {
            if again { return "This statement is already in as \(account). Keeping it again doesn't count it twice." }
            if tookPlace { return "\(account) already has some of these days. This statement has them too, so its totals take their place." }
            if newDaysOnly { return "\(account) already has some of these days, so only the others are added." }
            return nil
        }
    }

    public static let longestName = 40

    /// Adds a statement's totals to each month it touches, under the account's name. `corrections` are the
    /// categories the person changed on the statement's screen, by `PaymentKey.payee`. `others` are names given
    /// to other statements read beside it, so a payment to one of those accounts isn't counted as spent.
    ///
    /// The days it covers run from its first line to its last. For an account already in, a statement with
    /// all the days of an earlier one takes its place, and one that shares some days adds only the others.
    @discardableResult
    public mutating func keep(_ statement: Statement, as account: String, beside others: [String] = [],
                              corrections: [String: MoneyCategory] = [:]) throws -> Kept {
        let name = try accountName(account)
        guard let first = statement.lines.map(\.day).min(), let last = statement.lines.map(\.day).max() else { throw Problem.nothingNew(name) }
        let marks = Set(salts.map { Self.fingerprint(statement, salt: $0) })
        if let other = parts.first(where: { marks.contains($0.statement) && !Self.isSame($0.account, name) }) { throw Problem.alreadyIn(other.account) }

        let joinsOthers = !accounts.isEmpty && !accounts.contains { Self.isSame($0, name) }
        var next = self
        if next.salts.isEmpty { next.salts = [VaultCrypto.newKey()] }
        let mark = Self.fingerprint(statement, salt: next.salts[0])
        next.parts.removeAll { marks.contains($0.statement) }
        let again = next.parts.count < parts.count
        let payments = Payment.from(Self.markingOwn(statement, accounts: accounts + others + [name]))
        var added: [MoneyMonth] = [], covered: [ClosedRange<StatementDay>] = [], tookPlace = false, newDaysOnly = false
        var month = MoneyMonth(first)
        while month <= MoneyMonth(last) {
            var from = month == MoneyMonth(first) ? first.day : 1
            var to = month == MoneyMonth(last) ? last.day : month.days
            let whole = to - from
            let mine = next.parts.filter { $0.month == month && Self.isSame($0.account, name) }
            let inside = Set(mine.filter { from <= $0.first && $0.last <= to }.map(\.id))
            if !inside.isEmpty {
                next.parts.removeAll { inside.contains($0.id) }
                tookPlace = true
            }
            for other in mine where !inside.contains(other.id) {
                if other.first <= from { from = max(from, other.last + 1) } else { to = min(to, other.first - 1) }
            }
            if to - from < whole { newDaysOnly = true }
            if from <= to {
                var totals: [String: Int] = [:]
                for payment in payments where month.contains(payment.day) && (from...to).contains(payment.day.day) {
                    let category = corrections[PaymentKey.payee(payment.payee)] ?? PayeeRules.guess(payment)
                    // Moving money between your own accounts is neither spent nor earned: not kept.
                    guard category != .transfers else { continue }
                    totals[category.rawValue, default: 0] += category == .moneyIn ? payment.pence : -payment.pence
                }
                next.parts.append(Part(account: name, month: month, first: from, last: to, totals: totals.filter { $0.value != 0 }, statement: mark))
                added.append(month)
                if let start = StatementDay(year: month.year, month: month.month, day: from), let end = StatementDay(year: month.year, month: month.month, day: to) {
                    covered.append(start...end)
                }
            }
            guard month.next > month else { break }
            month = month.next
        }
        guard !added.isEmpty else { throw Problem.nothingNew(name) }
        self = next
        return Kept(account: name, months: added, again: again, tookPlace: tookPlace, newDaysOnly: newDaysOnly,
                    joinsOthers: joinsOthers, covered: covered)
    }

    /// What `keep` would say, before anything is kept: a clash with what is in, or why it can't be. Nil for
    /// a statement and a name with nothing to say about them, and until a name is typed.
    public func notice(keeping statement: Statement, as account: String) -> String? {
        var trial = self
        do {
            return try trial.keep(statement, as: account).notice
        } catch Problem.noName {
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// The name tidied, spelt as it was the first time. Never one that holds an account or card number.
    func accountName(_ text: String) throws -> String {
        let name = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty else { throw Problem.noName }
        guard name.count <= Self.longestName else { throw Problem.longName }
        // Four digits are how a card is told from another. More are a sort code or a number.
        guard name.count(where: \.isNumber) <= 4 else { throw Problem.numberInName }
        return accounts.first { Self.isSame($0, name) } ?? name
    }

    /// The statement with money moved between these accounts marked as a transfer, on top of the words any
    /// statement uses (`TransferRule.standard`), so paying off a card isn't counted beside what was spent on it.
    ///
    /// A line counts when it has the account's whole name and besides it only words for how it was paid:
    /// "PUFFIN CARD PAYMENT" is Puffin card, and "HEARTHSTONE ENERGY" isn't Hearthstone.
    public static func markingOwn(_ statement: Statement, accounts: [String]) -> Statement {
        let names = accounts.map(words).filter { name in
            // One word a shop also goes by, such as a supermarket's, says too little.
            !name.isEmpty && (name.count > 1 || PayeeRules.guess(payee: name[0]) == .other)
        }
        var marked = TransferRule.standard.apply(to: statement)
        marked.lines = marked.lines.map { line in
            guard line.kind != .transfer else { return line }
            let said = words(line.description)
            let isOwn = names.contains { name in
                guard let at = said.indices.first(where: { said[$0...].starts(with: name) }) else { return false }
                return (said[..<at] + said[(at + name.count)...]).allSatisfy(paidBy.contains)
            }
            guard isOwn else { return line }
            var line = line
            line.kind = .transfer
            return line
        }
        return marked
    }

    /// What a statement says round an account's name, besides `PaymentKey.noise`.
    private static let paidBy = PaymentKey.noise.union(["transfer", "account", "acct", "bank", "bill", "repayment", "mobile", "credit", "thank", "you"])

    /// Its words in lower case, without numbers.
    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !$0.allSatisfy(\.isNumber) }
    }

    static func fingerprint(_ statement: Statement, salt: Data) -> String {
        let code = HMAC<SHA256>.authenticationCode(for: Data(StatementFingerprint(statement).value.utf8), using: SymmetricKey(data: salt))
        return Data(code).base64EncodedString()
    }

    /// Each month's totals from its payments, where those are kept, in the categories as they are now. A month
    /// kept before payments were stays as it was.
    mutating func addUpAgain(_ payments: [Payment], bills: [DueItem]) {
        let categories = SpendingMonth.categories(for: payments, bills: bills, kept: self)
        let byAccount = Dictionary(grouping: payments) { ($0.origin.account ?? "").lowercased() }
        parts = parts.map { part in
            let theirs = (byAccount[part.account.lowercased()] ?? []).filter { part.month.contains($0.day) && (part.first...part.last).contains($0.day.day) }
            guard !theirs.isEmpty else { return part }
            var totals: [String: Int] = [:]
            for payment in theirs {
                let category = categories[PaymentKey.payee(payment.payee)] ?? PayeeRules.guess(payment)
                guard category != .transfers else { continue }
                totals[category.rawValue, default: 0] += category == .moneyIn ? payment.pence : -payment.pence
            }
            return Part(id: part.id, account: part.account, month: part.month, first: part.first, last: part.last, totals: totals.filter { $0.value != 0 }, statement: part.statement)
        }
    }

    // MARK: Payments that aren't regular

    public var settledCount: Int { settled.count }

    public func isSettled(_ regular: RegularPayment) -> Bool { salts.contains { settled.contains(Self.mark(regular, salt: $0)) } }

    /// "It isn't regular": it isn't asked about again. Only a salted fingerprint of it is kept.
    public mutating func settle(_ regular: RegularPayment) {
        if salts.isEmpty { salts = [VaultCrypto.newKey()] }
        settled.insert(Self.mark(regular, salt: salts[0]))
    }

    /// Ask about every one of them again.
    public mutating func forgetSettled() {
        settled = []
        dropUnusedSalts()
    }

    private mutating func dropUnusedSalts() {
        if parts.isEmpty, settled.isEmpty, sorted.isEmpty { salts = [] }
    }

    private static func mark(_ regular: RegularPayment, salt: Data) -> String { mark("regular:" + regular.id, salt: salt) }

    private static func mark(_ text: String, salt: Data) -> String {
        Data(HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: SymmetricKey(data: salt))).base64EncodedString()
    }

    // MARK: Categories the person chose

    public var sortedCount: Int { sorted.count }

    /// "The Hub is Eating out": the next statement's payments there are too. `place` is its plain words
    /// (`PaymentKey.payee`), and only a salted fingerprint of them is kept.
    public mutating func sort(_ place: String, as category: MoneyCategory) {
        guard !place.isEmpty else { return }
        if salts.isEmpty { salts = [VaultCrypto.newKey()] }
        for salt in salts { sorted[Self.mark("place:" + place, salt: salt)] = nil }
        sorted[Self.mark("place:" + place, salt: salts[0])] = category.rawValue
    }

    /// The categories chosen before, for the places these payments were to.
    public func learned(for payments: [Payment]) -> [String: MoneyCategory] {
        guard !sorted.isEmpty else { return [:] }
        return Set(payments.map { PaymentKey.payee($0.payee) }).reduce(into: [:]) { known, place in
            for salt in salts { if let category = sorted[Self.mark("place:" + place, salt: salt)].flatMap(MoneyCategory.init) { known[place] = category } }
        }
    }

    /// The person's own choice for one place, by its plain words.
    func chosenKind(_ place: String) -> MoneyCategory? {
        salts.lazy.compactMap { sorted[Self.mark("place:" + place, salt: $0)].flatMap(MoneyCategory.init) }.first
    }

    public mutating func forgetSorted() {
        sorted = [:]
        dropUnusedSalts()
    }

    // MARK: Budgets

    /// What the person plans to spend on it in a month. Nil with no budget.
    public func budget(_ category: MoneyCategory) -> Int? { budgets[category.rawValue] }

    /// The categories with a budget, in the order they are listed.
    public var budgeted: [MoneyCategory] { MoneyCategory.allCases.filter { budget($0) != nil } }

    /// Nil or nothing takes it away.
    public mutating func setBudget(_ pence: Int?, for category: MoneyCategory) {
        guard category.isSpending else { return }
        budgets[category.rawValue] = pence.flatMap { $0 > 0 ? $0 : nil }
    }

    // MARK: Deleting, joining and exporting

    /// Deletes a month: every account's totals in it. Its statements can be read and kept again.
    public mutating func delete(_ month: MoneyMonth) {
        parts.removeAll { $0.month == month }
        dropUnusedSalts()
    }

    /// Takes in another set, as the money lock opens or comes off: neither may be lost, and no day of an
    /// account is counted twice. Where both have the same days the one with more of them stays, then the
    /// newcomer's.
    public mutating func merge(_ other: MoneyMonths) {
        guard other != self else { return }
        parts = Self.once(other.parts + parts)
        budgets.merge(other.budgets) { $1 }
        salts += other.salts.filter { !salts.contains($0) }
        settled.formUnion(other.settled)
        sorted.merge(other.sorted) { $1 }
    }

    /// The totals and budgets as a spreadsheet, for the person to send where they like.
    public func exportCSV(today: StatementDay) -> String {
        func amount(_ pence: Int) -> String {
            let whole = abs(pence)
            return (pence < 0 ? "-" : "") + "\(whole / 100)." + (whole % 100 < 10 ? "0" : "") + "\(whole % 100)"
        }
        var lines = ["Month,Accounts,So far,Category,Amount in pounds,Budget in pounds"]
        for month in months {
            let page = MoneyMonthPage(self, month: month, today: today)
            let start = [month.label, Self.list(page.accounts.map(\.name)), page.isSoFar ? "Yes" : ""].map(GiftBook.csvField)
            for row in page.rows where row.pence != 0 {
                lines.append((start + [GiftBook.csvField(row.category.label), amount(row.pence), ""]).joined(separator: ","))
            }
            if page.moneyIn != 0 {
                lines.append((start + [GiftBook.csvField(MoneyCategory.moneyIn.label), amount(page.moneyIn), ""]).joined(separator: ","))
            }
        }
        for category in budgeted {
            lines.append(["Every month", "", "", GiftBook.csvField(category.label), "", amount(budget(category) ?? 0)].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Helpers

    static func isSame(_ account: String, _ other: String) -> Bool { account.lowercased() == other.lowercased() }

    static func names(_ parts: [Part]) -> [String] {
        parts.reduce(into: [String]()) { names, part in
            if !names.contains(where: { isSame($0, part.account) }) { names.append(part.account) }
        }
        .sorted { $0.lowercased() < $1.lowercased() }
    }

    /// Without any that repeats another: the one with the most days stays, then the earlier in the list.
    private static func once(_ parts: [Part]) -> [Part] {
        let ordered = parts.enumerated().sorted {
            ($1.element.last - $1.element.first, $0.offset) < ($0.element.last - $0.element.first, $1.offset)
        }
        var kept: [(offset: Int, part: Part)] = []
        for (offset, part) in ordered where !kept.contains(where: { $0.part.repeats(part) }) { kept.append((offset, part)) }
        return kept.sorted { $0.offset < $1.offset }.map(\.part)
    }

    /// "Joint", "Joint and Puffin card", "Joint, Puffin card and Savings".
    static func list(_ names: [String]) -> String {
        names.count < 2 ? names.first ?? "" : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}

/// One month as its screen shows it: each category against the month before and its budget, and whether
/// that is all of it. Plain code: it states figures and never says what to do about them.
public struct MoneyMonthPage: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public let category: MoneyCategory
        /// Spent, with refunds taken off: below zero when more came back than went out.
        public let pence: Int
        /// The same category the month before, when anything is in for it.
        public let before: Int?
        public let budget: Int?
        public var id: String { category.rawValue }
    }

    /// An account with something in this month.
    public struct Account: Sendable, Equatable, Identifiable {
        public let name: String
        /// The days it is in for, each run in order.
        public let days: [ClosedRange<Int>]
        public var id: String { name }
    }

    public let month: MoneyMonth
    public let rows: [Row]
    public let spent: Int
    public let moneyIn: Int
    public let accounts: [Account]
    /// Accounts in for a month near this one, and not for this one.
    public let missing: [String]
    /// The month isn't over.
    public let isRunning: Bool
    /// Accounts with more than half a month at its start or its end not in.
    public let partly: [String]
    public let spentBefore: Int?
    /// Both months are whole and have the same accounts, so a difference between them means something.
    public let isLikeForLike: Bool
    /// Payments saved as they were spent, on no statement yet, and what they come to. Counted in every figure here.
    public let notOnStatement: Int
    public let notOnStatementPence: Int
    private let today: StatementDay
    private let isSaving: Bool

    /// Nothing is in for the month.
    public var isEmpty: Bool { accounts.isEmpty && notOnStatement == 0 }
    /// More is still to come, so every figure is "so far".
    public var isSoFar: Bool { isRunning || !missing.isEmpty || !partly.isEmpty || (accounts.isEmpty && notOnStatement > 0) }

    public init(_ kept: MoneyMonths, month: MoneyMonth, today: StatementDay, soFar: SpentSoFar = SpentSoFar.nothing) {
        let now = Cover(kept, month: month, today: today), before = Cover(kept, month: month.previous, today: today)
        func total(_ cover: Cover, _ category: MoneyCategory) -> Int {
            cover.parts.reduce(0) { $0 + $1.pence(category) } + soFar.pence(category, in: cover.month)
        }
        let spending = MoneyCategory.allCases.filter(\.isSpending)
        let waiting = soFar.counts[month] ?? 0
        let hasBefore = !before.parts.isEmpty || soFar.counts[month.previous] != nil
        self.month = month
        self.today = today
        isSaving = soFar.isSaving
        notOnStatement = waiting
        notOnStatementPence = soFar.pence(in: month)
        rows = now.parts.isEmpty && waiting == 0 ? [] : spending.compactMap { category in
            let row = Row(category: category, pence: total(now, category),
                          before: hasBefore ? total(before, category) : nil, budget: kept.budget(category))
            return row.pence != 0 || row.before ?? 0 != 0 || row.budget != nil ? row : nil
        }
        .sorted { $0.pence != $1.pence ? $0.pence > $1.pence : $0.category.label < $1.category.label }
        spent = spending.reduce(0) { $0 + total(now, $1) }
        moneyIn = total(now, .moneyIn)
        accounts = now.accounts
        missing = now.missing
        isRunning = now.isRunning
        partly = now.partly
        spentBefore = hasBefore ? spending.reduce(0) { $0 + total(before, $1) } : nil
        isLikeForLike = hasBefore && !now.accounts.isEmpty && now.isWhole && before.isWhole
            && now.accounts.map { $0.name.lowercased() } == before.accounts.map { $0.name.lowercased() }
    }

    /// Which accounts are in for a month, and for how much of it.
    private struct Cover {
        let month: MoneyMonth
        let parts: [MoneyMonths.Part]
        let accounts: [Account]
        let missing: [String]
        let isRunning: Bool
        let partly: [String]
        var isWhole: Bool { !isRunning && missing.isEmpty && partly.isEmpty }

        init(_ kept: MoneyMonths, month: MoneyMonth, today: StatementDay) {
            let parts = kept.parts(in: month)
            self.month = month
            self.parts = parts
            let accounts = MoneyMonths.names(parts).map { name in
                var runs: [ClosedRange<Int>] = []
                for part in parts.filter({ MoneyMonths.isSame($0.account, name) }).sorted(by: { $0.first < $1.first }) {
                    if let run = runs.last, part.first == run.upperBound + 1 {
                        runs[runs.count - 1] = run.lowerBound...part.last
                    } else {
                        runs.append(part.first...part.last)
                    }
                }
                return Account(name: name, days: runs)
            }
            self.accounts = accounts
            // Two months either side: an account that was closed, or not yet opened, stops being looked for.
            let near = [month.previous.previous, month.previous, month.next, month.next.next].flatMap { kept.parts(in: $0) }
            missing = MoneyMonths.names(near).filter { name in !accounts.contains { MoneyMonths.isSame($0.name, name) } }
            isRunning = month.contains(today)
            // Statements often start and end a few days in, and a quiet account has days with nothing on them.
            partly = accounts.filter { account in
                guard let first = account.days.first?.lowerBound, let last = account.days.last?.upperBound else { return false }
                return first - 1 > month.days / 2 || month.days - last > month.days / 2
            }
            .map(\.name)
        }
    }

    // MARK: Words

    /// "£512.30 spent so far, £2,500 came in."
    public var headline: String {
        let out = spent < 0 ? "\(MoneyText.pounds(spent)) more came back than was spent" : "\(MoneyText.pounds(spent)) spent"
        return out + (isSoFar ? " so far" : "") + (moneyIn == 0 ? "." : ", \(MoneyText.pounds(moneyIn)) came in.")
    }

    /// The whole month against the one before. Nil when nothing is in for that one.
    public var against: String? { spentBefore.map { Self.against(spent, $0, month.previous, isLikeForLike) } }

    /// Why it is only so far, a line for each reason.
    public var whySoFar: [String] {
        guard !isEmpty else { return [] }
        var lines: [String] = []
        if isRunning { lines.append("\(month.label) isn't over yet.") }
        if !missing.isEmpty { lines.append("\(MoneyMonths.list(missing)) \(missing.count == 1 ? "has" : "have") no statement in for \(month.label) yet.") }
        if !isRunning, !partly.isEmpty { lines.append("\(MoneyMonths.list(partly)) \(partly.count == 1 ? "is" : "are") in for only part of the month.") }
        return lines
    }

    /// "Up to date to today, 30 Dec. £35.20 of it isn't on a statement yet (4 payments)." Nil when nothing is saved
    /// as it is spent. Only card payments are: a Direct Debit shows once its statement is in.
    public var upToDate: String? {
        let count = notOnStatement == 1 ? "1 payment" : "\(notOnStatement) payments"
        let part = notOnStatement == 0 ? nil : notOnStatementPence > 0
            ? "\(MoneyText.pounds(notOnStatementPence)) of it isn't on a statement yet (\(count))." : "\(count) not on a statement yet."
        let isCurrent = isRunning && (isSaving || notOnStatement > 0)
        let lines = [isCurrent ? "Up to date to today, \(MonthBreakdown.dayText(today))." : nil, part].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// From this much of a budget, in hundredths, it is said to be near.
    static let nearly = 80

    /// While the month runs, a line for each budget that is nearly spent or gone over, the furthest along first. Shown
    /// in Inglenook only: never in a notification, a widget or a briefing.
    public var budgetLines: [String] {
        guard isRunning, !isEmpty else { return [] }
        let days = month.days - today.day
        let left = days == 0 ? "on the last day" : "with \(days) \(days == 1 ? "day" : "days") to go"
        return rows.compactMap { row -> (share: Double, text: String)? in
            guard let budget = row.budget, budget > 0, row.pence * 100 >= budget * Self.nearly else { return nil }
            let share = Double(row.pence) / Double(budget)
            if row.pence > budget { return (share, "\(row.category.label) is \(MoneyText.pounds(row.pence - budget)) over the \(MoneyText.pounds(budget)) you planned, \(left).") }
            return (share, "\(row.category.label) is near its budget: \(MoneyText.pounds(row.pence)) of \(MoneyText.pounds(budget)), \(left).")
        }
        .sorted { $0.share > $1.share }.map { $0.text }
    }

    /// "Puffin card, 1 to 14 Dec".
    public func text(_ account: Account) -> String {
        let name = Dates.months[month.month - 1].prefix(3).capitalized
        let days = account.days.map { $0.lowerBound == $0.upperBound ? "\($0.lowerBound)" : "\($0.lowerBound) to \($0.upperBound)" }
        return "\(account.name), \(MoneyMonths.list(days)) \(name)"
    }

    /// "£312.40", or "£1.25 came back".
    public func amount(_ row: Row) -> String {
        row.pence < 0 ? "\(MoneyText.pounds(row.pence)) came back" : MoneyText.pounds(row.pence)
    }

    /// "£20.10 more than November 2026", or only what it was when the two months aren't alike.
    public func against(_ row: Row) -> String? {
        guard let before = row.before, before != 0 || isLikeForLike else { return nil }
        return Self.against(row.pence, before, month.previous, isLikeForLike)
    }

    private static func against(_ now: Int, _ before: Int, _ month: MoneyMonth, _ alike: Bool) -> String {
        guard alike else { return "\(before < 0 ? "-" : "")\(MoneyText.pounds(before)) in \(month.label)" }
        return now == before ? "The same as \(month.label)" : "\(MoneyText.pounds(now - before)) \(now > before ? "more" : "less") than \(month.label)"
    }

    /// "£87.60 left of £400", with "so far" while more is to come. Plain about going over, and no more than that.
    public func left(_ row: Row) -> String? {
        guard let budget = row.budget else { return nil }
        let left = budget - row.pence
        let text = left < 0 ? "\(MoneyText.pounds(left)) over the \(MoneyText.pounds(budget)) you planned"
            : left == 0 ? "All of the \(MoneyText.pounds(budget)) you planned" : "\(MoneyText.pounds(left)) left of \(MoneyText.pounds(budget))"
        return text + (isSoFar ? " so far" : "")
    }

    // MARK: Bills

    /// A bill or renewal due in the month, as Bills has it now. No price when it has none.
    public struct Due: Sendable, Equatable, Identifiable {
        public let id: String
        public let title: String
        public let day: StatementDay
        public let pence: Int?

        /// "Council tax, 5 Dec, £182.50".
        public var text: String { ([title, MonthBreakdown.dayText(day)] + (pence.map { [MoneyText.pounds($0)] } ?? [])).joined(separator: ", ") }
    }

    /// What falls in the month, soonest first. One with a price comes round as often as it is paid; one
    /// without is there only on its own date. A free trial costs nothing until it is a subscription.
    public static func due(_ items: [DueItem], in month: MoneyMonth, calendar: Calendar) -> [Due] {
        Bills.only(items).filter { $0.kind != .trial }.flatMap { item -> [Due] in
            guard let date = item.due else { return [] }
            let anchor = StatementDay(date, calendar: calendar)
            let days = item.extras.price.map { PaymentMatch.occurrences(of: anchor, every: $0.period, from: month.first, to: month.last) }
                ?? [anchor].filter(month.contains)
            return days.map { Due(id: "\(item.id) \($0)", title: item.title, day: $0, pence: item.extras.price?.pence) }
        }
        .sorted { ($0.day, $0.title, $0.id) < ($1.day, $1.title, $1.id) }
    }
}

/// The quiet line "Time to share a statement", on a day of the month the person chose. Off to start with.
/// It shows inside Inglenook only and is never a notification. It holds a day and no money, so it is kept
/// in the vault even with the money lock on, and can show while money is locked.
public struct StatementReminder: Codable, Sendable, Hashable {
    /// The day of the month, 1 to 28. Nil is off.
    public private(set) var day: Int?
    /// When the line was last put away, by Not now or by keeping a statement.
    private var answered: StatementDay?

    public init() {}

    public static let off = StatementReminder()
    public static let days = 1...28
    /// How many days the line stays when it isn't answered.
    static let stays = 7
    public static let line = "Time to share a statement"

    public mutating func set(_ day: Int?, today: StatementDay) {
        self.day = day.map { min(max($0, Self.days.lowerBound), Self.days.upperBound) }
        // Chosen after this month's day has gone: it starts next month.
        answered = began(by: today).flatMap { $0 < today ? today : nil }
    }

    public func shows(on today: StatementDay) -> Bool {
        guard let began = began(by: today), began.days(to: today) < Self.stays else { return false }
        return answered.map { $0 < began } ?? true
    }

    public mutating func answer(on today: StatementDay) {
        if day != nil { answered = today }
    }

    /// The last time its day came round, up to today.
    private func began(by today: StatementDay) -> StatementDay? {
        guard let day, let this = StatementDay(year: today.year, month: today.month, day: day) else { return nil }
        return this > today ? this.adding(months: -1) : this
    }

    /// "On the 3rd".
    public static func label(_ day: Int) -> String { "On the " + ordinal(day) }

    /// "3rd".
    static func ordinal(_ day: Int) -> String {
        let ending = switch day {
        case 1, 21, 31: "st"
        case 2, 22: "nd"
        case 3, 23: "rd"
        default: "th"
        }
        return "\(day)\(ending)"
    }
}
