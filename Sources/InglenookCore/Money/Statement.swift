import Foundation

// A bank or card statement the person shares, read on the device and dropped when the sheet that
// read it closes. Nothing here is kept in the vault (a month's totals may be) or sent
// anywhere, and no brain sees an amount.
// Plain values only, so it is tested without PDFKit and builds on Linux.

/// A day on a statement, with no time and no time zone: a statement's dates are days.
public struct StatementDay: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), (1...StatementDay.days(in: month, year: year)).contains(day), (1900...2999).contains(year) else {
            return nil
        }
        self.year = year
        self.month = month
        self.day = day
    }

    public static func < (lhs: StatementDay, rhs: StatementDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// "2026-12-02".
    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// The start of the day in this calendar.
    public func date(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    /// The day from this calendar date.
    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)!
    }

    /// Days from this one to `other`: above zero when `other` is later.
    public func days(to other: StatementDay) -> Int { other.dayNumber - dayNumber }

    public func adding(days: Int) -> StatementDay { StatementDay(dayNumber: dayNumber + days) }

    /// The same day so many months on, or the month's last day when it is shorter: 31 January
    /// and a month is 28 February.
    public func adding(months: Int) -> StatementDay {
        let index = year * 12 + (month - 1) + months
        let newYear = index / 12, newMonth = index % 12 + 1
        return StatementDay(year: newYear, month: newMonth, day: min(day, StatementDay.days(in: newMonth, year: newYear)))
            ?? self
    }

    /// Days since a fixed day long ago, by the civil calendar: plain arithmetic, no time zone.
    var dayNumber: Int {
        let shifted = month <= 2 ? year - 1 : year
        let era = (shifted >= 0 ? shifted : shifted - 399) / 400
        let yearOfEra = shifted - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra
    }

    init(dayNumber: Int) {
        let era = (dayNumber >= 0 ? dayNumber : dayNumber - 146_096) / 146_097
        let dayOfEra = dayNumber - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        self.year = year
        self.month = month
        self.day = day
    }

    static func days(in month: Int, year: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }
}

/// What kind of line it is, from the statement's own type code or words.
public enum PaymentKind: String, Sendable, Hashable, Codable, CaseIterable {
    case card
    case directDebit
    case standingOrder
    /// Between accounts: a bank transfer, or paying off a card.
    case transfer
    case cash
    case refund
    case fee
    /// Money coming in that isn't a refund: pay, a transfer in, interest.
    case moneyIn
    case other

    public var label: String {
        switch self {
        case .card: "Card"
        case .directDebit: "Direct Debit"
        case .standingOrder: "Standing order"
        case .transfer: "Transfer"
        case .cash: "Cash"
        case .refund: "Refund"
        case .fee: "Fee or interest"
        case .moneyIn: "Money in"
        case .other: "Other"
        }
    }
}

/// One line of a statement.
public struct StatementLine: Codable, Sendable, Hashable, Identifiable {
    /// Its place on the statement, from 0, so two lines alike in every way are still two.
    public let id: Int
    public let day: StatementDay
    /// As the statement says it, with any card number cut to its last four digits.
    public let description: String
    /// Pence: below zero for money out, above zero for money in.
    public let pence: Int
    /// The balance the statement gives after this line, when it gives one.
    public let balance: Int?
    public var kind: PaymentKind

    public init(id: Int, day: StatementDay, description: String, pence: Int, balance: Int? = nil, kind: PaymentKind) {
        self.id = id
        self.day = day
        self.description = CardNumber.redact(description)
        self.pence = pence
        self.balance = balance
        self.kind = kind
    }

    public var isMoneyOut: Bool { pence < 0 }
}

/// A statement as it was read: its lines in date order, oldest first.
public struct Statement: Codable, Sendable, Hashable {
    /// How the columns were read, said to the person so they can check it.
    public let layout: String
    public var lines: [StatementLine]
    /// The balance before the first line and after the last, when the statement gives them.
    public let opening: Int?
    public let closing: Int?
    /// True for a credit card's statement, where a spend raises what is owed.
    public let isCard: Bool

    public init(layout: String, lines: [StatementLine], opening: Int? = nil, closing: Int? = nil, isCard: Bool = false) {
        self.layout = layout
        self.lines = lines
        self.opening = opening
        self.closing = closing
        self.isCard = isCard
    }

    public var first: StatementDay? { lines.first?.day }
    public var last: StatementDay? { lines.last?.day }

    /// What went out, transfers between the family's own accounts left out: pence, above zero.
    public var moneyOut: Int {
        -lines.filter { $0.isMoneyOut && $0.kind != .transfer }.reduce(0) { $0 + $1.pence }
    }

    /// What came in, transfers left out.
    public var moneyIn: Int {
        lines.filter { !$0.isMoneyOut && $0.kind != .transfer }.reduce(0) { $0 + $1.pence }
    }
}

/// Whether a statement's own figures agree with each other, so a misread line shows before anyone
/// relies on it. Plain arithmetic on what was read: nothing is guessed.
public enum StatementCheck {
    public enum Result: Sendable, Equatable {
        /// Every balance follows from the one before.
        case addsUp
        /// The statement gives no balances to check against.
        case nothingToCheck
        /// The line where the balance stops following, by its id, and what it should have been.
        case breaks(lineID: Int, expected: Int, found: Int)

        public var text: String {
            switch self {
            case .addsUp: "The balances add up, so every line was read."
            case .nothingToCheck: "This statement gives no balances, so Inglenook can't check it adds up. Check the totals against it."
            case .breaks: "The balances don't add up from one line, so something may have been misread. Check it against the statement."
            }
        }
    }

    /// Each running balance from the one before, then the closing balance from the opening one and
    /// every line in between. A card's statement owes more for a spend, so its sign is turned round.
    public static func addsUp(_ statement: Statement) -> Result {
        let sign = statement.isCard ? -1 : 1
        var running = statement.opening
        var checked = false
        for line in statement.lines {
            if let before = running, let after = line.balance {
                let expected = before + sign * line.pence
                if expected != after { return .breaks(lineID: line.id, expected: expected, found: after) }
                checked = true
            }
            if let after = line.balance {
                running = after
            } else {
                running = running.map { $0 + sign * line.pence }
            }
        }
        if let opening = statement.opening, let closing = statement.closing {
            let expected = opening + sign * statement.lines.reduce(0) { $0 + $1.pence }
            if expected != closing { return .breaks(lineID: statement.lines.last?.id ?? -1, expected: expected, found: closing) }
            checked = true
        }
        return checked ? .addsUp : .nothingToCheck
    }
}

/// Lines that only move money between the family's own accounts, such as paying off a card from
/// the bank account. They are marked as transfers so the same pound isn't counted as spent twice.
public struct TransferRule: Sendable, Hashable {
    /// Words in a line's description that mark it, in lower case.
    public let words: [String]

    public init(words: [String]) {
        self.words = words.map { $0.lowercased() }.filter { !$0.isEmpty }
    }

    /// What most UK statements say for a card repayment or a move between accounts.
    public static let standard = TransferRule(words: [
        "payment received", "payment thank you", "thank you for your payment", "card payment received",
        "transfer to own account", "transfer from own account", "own account transfer", "to savings", "from savings"
    ])

    /// The standard words and the names of the family's own accounts or cards, as they appear on a
    /// statement, such as "Puffin Card".
    public static func standard(and own: [String]) -> TransferRule {
        TransferRule(words: standard.words + own)
    }

    public func isTransfer(_ line: StatementLine) -> Bool {
        let text = line.description.lowercased()
        return words.contains { text.contains($0) }
    }

    /// The statement with each matching line marked as a transfer.
    public func apply(to statement: Statement) -> Statement {
        var marked = statement
        marked.lines = statement.lines.map { line in
            var line = line
            if isTransfer(line) { line.kind = .transfer }
            return line
        }
        return marked
    }
}
