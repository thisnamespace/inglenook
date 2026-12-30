import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// One shape for a payment, wherever it was read: a statement line, or a bill or subscription the
// family entered. Matching, counting once and the month's breakdown all work on this. Held in
// memory for one sitting, never kept: only a month's totals may be.

/// Where a payment was read.
public enum PaymentOrigin: Sendable, Hashable {
    /// A line of a statement read in this sitting, by the statement's fingerprint and the line's id.
    case statement(StatementFingerprint, line: Int)
    /// A bill or subscription in Bills and renewals, by its reminder's id: what is expected to be paid.
    case bill(String)
    /// A payment kept in the locked store (`PaymentBook`), with the name of its account.
    case kept(UUID, account: String)
    /// A payment saved as it was spent, that no statement has yet (`SpentPayment`), with the card's name.
    case spent(UUID, card: String?)

    public var account: String? {
        if case let .kept(_, account) = self { return account }
        return nil
    }

    /// Not on a statement yet.
    public var isSpent: Bool {
        if case .spent = self { return true }
        return false
    }

    public var isStatement: Bool {
        if case .statement = self { return true }
        return false
    }
}

/// One payment, in or out.
public struct Payment: Sendable, Hashable, Identifiable {
    public let origin: PaymentOrigin
    public let day: StatementDay
    /// Who it was paid to or came from, as the statement or the bill says it. Any card number is
    /// already cut to its last four digits.
    public let payee: String
    /// Below zero for money out.
    public let pence: Int
    public let kind: PaymentKind
    /// The balance after it, when a statement gave one: two statements of one account agree on it.
    public let balance: Int?

    public init(origin: PaymentOrigin, day: StatementDay, payee: String, pence: Int, kind: PaymentKind, balance: Int? = nil) {
        self.origin = origin
        self.day = day
        self.payee = CardNumber.redact(payee)
        self.pence = pence
        self.kind = kind
        self.balance = balance
    }

    public var id: String {
        switch origin {
        case let .statement(fingerprint, line): "statement:\(fingerprint.value.prefix(16)):\(line)"
        case let .bill(id): "bill:\(id):\(day)"
        case let .kept(id, _): "kept:\(id)"
        case let .spent(id, _): "spent:\(id)"
        }
    }

    public var key: PaymentKey { PaymentKey(self) }

    /// Who it was to, as a screen says it (`PlaceName`).
    public var place: String { PlaceName.shown(payee) }

    /// Each line of a statement as a payment.
    public static func from(_ statement: Statement) -> [Payment] {
        let fingerprint = StatementFingerprint(statement)
        return statement.lines.map { line in
            Payment(origin: .statement(fingerprint, line: line.id), day: line.day, payee: line.description,
                    pence: line.pence, kind: line.kind, balance: line.balance)
        }
    }
}

/// What makes two payments the same one: who, which day and how much. The payee is reduced to its
/// plain words, so "DD HEARTHSTONE ENERGY REF 12345" and "Hearthstone Energy" agree.
public struct PaymentKey: Sendable, Hashable {
    public let payee: String
    public let day: StatementDay
    public let pence: Int

    public init(_ payment: Payment) {
        payee = PaymentKey.payee(payment.payee)
        day = payment.day
        pence = payment.pence
    }

    init(payee: String, day: StatementDay, pence: Int) {
        self.payee = PaymentKey.payee(payee)
        self.day = day
        self.pence = pence
    }

    /// Words that say how it was paid or which branch, not who: left out when comparing payees.
    static let noise: Set<String> = [
        "dd", "so", "deb", "pos", "fpo", "fpi", "bgc", "bacs", "tfr", "cpt", "atm", "vis", "chq",
        "direct", "debit", "standing", "order", "card", "payment", "payments", "to", "from", "ref", "reference",
        "ltd", "limited", "plc", "llp", "co", "uk", "gb", "gbr", "london", "www", "com", "the", "ending",
        "contactless", "online", "purchase", "on", "at", "and", "of", "for", "via", "))))"
    ]

    /// Words that say money came back, not who from: "GREENGROCER REFUND" is the greengrocer.
    static let refunds: Set<String> = ["refund", "refunds", "refunded"]

    /// "DD HEARTHSTONE ENERGY LTD REF 12345" → "hearthstone energy". Digits, punctuation and the
    /// words in `noise` go, and so does "refund", unless it is all there is. Empty when nothing is left.
    public static func payee(_ text: String) -> String {
        let said = plainWords(text), who = said.filter { !refunds.contains($0) }
        return (who.isEmpty ? said : who).prefix(4).joined(separator: " ")
    }

    /// The same with "refund" left in, as every fingerprint kept so far was made: a statement kept before is
    /// still known when it is read again.
    static func forFingerprint(_ text: String) -> String { plainWords(text).prefix(4).joined(separator: " ") }

    private static func plainWords(_ text: String) -> [String] {
        let letters = String(text.lowercased().map { (character: Character) -> Character in character.isLetter ? character : " " })
        return letters.split(separator: " ").map(String.init).filter { $0.count > 1 && !noise.contains($0) }
    }
}

/// A statement's fingerprint, so the same statement shared twice in one sitting is read once.
/// A hash of every line's day, amount and payee: it says nothing about them by itself. It lives
/// for the sitting only. When the month's totals are kept, a salted hash of it is kept with them.
public struct StatementFingerprint: Sendable, Hashable {
    public let value: String

    public init(_ statement: Statement) {
        let lines = statement.lines
            .map { "\($0.day)|\($0.pence)|\(PaymentKey.forFingerprint($0.description))" }
            .sorted()
            .joined(separator: "\n")
        let digest = SHA256.hash(data: Data(("inglenook-statement-v1\n" + lines).utf8))
        value = digest.map { byte in
            let hex = String(byte, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }.joined()
    }
}

/// The statements read since the sheet opened. Dropped with the sheet.
public struct StatementSitting: Sendable {
    public private(set) var statements: [Statement] = []
    private var seen: Set<StatementFingerprint> = []

    public init() {}

    /// Adds the statement unless the same one was read already in this sitting. True when added.
    @discardableResult
    public mutating func add(_ statement: Statement) -> Bool {
        guard seen.insert(StatementFingerprint(statement)).inserted else { return false }
        statements.append(statement)
        return true
    }

    /// Every statement's lines as payments, in the order they were added.
    public var payments: [Payment] { statements.flatMap(Payment.from) }

    public var isEmpty: Bool { statements.isEmpty }
}
