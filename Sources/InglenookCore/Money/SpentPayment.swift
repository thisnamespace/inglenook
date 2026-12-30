import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Payments as you spend (Michael, 26 Dec 2026: "capture Apple Pay as it happens, then statements fill the gaps").
// Inglenook can't read Wallet. The Shortcuts app's Transaction automation runs as a card is tapped and hands the
// "Save a payment" action the amount, the place and the card.
//
// - The action runs while everything is locked. It seals the payment to Capture's public key in the quiet inbox, and
//   can't read it back.
// - As Inglenook unlocks, each is opened and goes into the money lock's file (`PaymentBook.spent`). With money locked,
//   it is sealed again at once, to a key whose private half is in that file, and waits in the vault. So nothing in
//   the vault can read it, and three days pass without losing it.
// - It is kept until a statement has it (`SpentMatch.swift`), or the person deletes it.

/// One payment that isn't on a statement yet.
public struct SpentPayment: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let at: Date
    /// The day where it was spent, by the device's calendar then.
    public let day: StatementDay
    /// As Wallet or the person names it. Empty when neither did.
    public let place: String
    /// Below zero for money out. Nought when it was in another currency, which counts only once a statement has it.
    public let pence: Int
    /// An amount that isn't pounds, as it was written.
    public let written: String?
    /// The card's name in Wallet.
    public let card: String?
    public let byHand: Bool
    public internal(set) var note: String?
    /// "Keep it", when asked whether it was refunded.
    var stays: Bool?
    /// Statement lines the person said are another payment.
    var isnt: [UUID]?

    public init(id: UUID = UUID(), at: Date, day: StatementDay, place: String, pence: Int, written: String? = nil, card: String? = nil, byHand: Bool = false) {
        self.id = id
        // Whole seconds, as it is sealed.
        self.at = Date(timeIntervalSince1970: at.timeIntervalSince1970.rounded(.down))
        self.day = day
        self.place = place
        self.pence = pence
        self.written = written
        self.card = card
        self.byHand = byHand
    }

    /// What an automation handed over. Nothing in it is trusted to be short, or free of a card number or a code.
    public static func tapped(amount: String?, place: String?, card: String?, now: Date, calendar: Calendar) -> Result<SpentPayment, QuietInbox.Refusal> {
        guard let amount = amount.flatMap(SpentAmount.read) else { return .failure(.noAmount) }
        let place = tidy(place ?? "")
        guard !SecurityCodes.isSecurityMessage(place) else { return .failure(.securityCode) }
        let card = cardName(card ?? "")
        let day = StatementDay(now, calendar: calendar)
        switch amount {
        case .pounds(0): return .failure(.noAmount)
        case let .pounds(pence): return .success(SpentPayment(at: now, day: day, place: place, pence: -pence, card: card))
        case let .other(written): return .success(SpentPayment(at: now, day: day, place: place, pence: 0, written: written, card: card))
        }
    }

    static let longest = 80

    /// One line, not long, with any card number cut to its last four digits.
    static func tidy(_ text: String) -> String {
        String(CardNumber.redact(text.split(whereSeparator: \.isWhitespace).joined(separator: " ")).prefix(longest))
    }

    /// Never an account number: more than four digits, and they all go, as for an account's name.
    private static func cardName(_ text: String) -> String? {
        var name = String(tidy(text).prefix(MoneyMonths.longestName))
        if name.count(where: \.isNumber) > 4 { name = tidy(name.filter { !$0.isNumber }) }
        return name.isEmpty ? nil : name
    }

    public static let noPlace = "No place given"
    public var placeName: String { place.isEmpty ? Self.noPlace : place }

    /// "£4.99", "£4.99 back" or "€12.00".
    public var amountText: String { written ?? (MoneyText.pounds(pence) + (pence > 0 ? " back" : "")) }

    /// An automation that runs twice for one tap hands over the same things within moments.
    static let repeatWithin: TimeInterval = 120

    func isRepeat(of other: SpentPayment) -> Bool {
        !byHand && !other.byHand && pence == other.pence && written == other.written && place == other.place && card == other.card
            && abs(at.timeIntervalSince(other.at)) <= Self.repeatWithin
    }

    /// As a payment to add up. Nil when it isn't in pounds.
    var payment: Payment? {
        pence == 0 ? nil : Payment(origin: .spent(id, card: card), day: day, payee: placeName, pence: pence, kind: pence > 0 ? .refund : .card)
    }

    // MARK: Sealing

    /// A key pair of its own for what waits in the vault, so neither can be opened as the other.
    private static let waitingInfo = Data("inglenook.payments.v1".utf8)

    private func plain() throws -> Data { try JSONEncoder().encode(self) }

    /// For the quiet inbox: Capture's key.
    func sealed(to key: Curve25519.KeyAgreement.PublicKey) throws -> Data { try CaptureInbox.seal(plain: plain(), to: key) }

    static func open(_ data: Data, with key: Curve25519.KeyAgreement.PrivateKey) throws -> SpentPayment {
        try JSONDecoder().decode(SpentPayment.self, from: CaptureInbox.open(sealed: data, with: key))
    }

    /// For the vault: the money lock's key.
    func waiting(to key: Curve25519.KeyAgreement.PublicKey) throws -> Data { try CaptureInbox.seal(plain: plain(), to: key, info: Self.waitingInfo) }

    static func openWaiting(_ data: Data, with key: Curve25519.KeyAgreement.PrivateKey) throws -> SpentPayment {
        try JSONDecoder().decode(SpentPayment.self, from: CaptureInbox.open(sealed: data, with: key, info: waitingInfo))
    }
}

extension QuietInboxFolder {
    // MARK: The action's side

    /// Seals a payment and keeps it, without opening the app. Nil when kept.
    public func savePayment(amount: String?, place: String?, card: String?, now: Date, calendar: Calendar = .current) -> QuietInbox.Refusal? {
        let limits = limits()
        guard limits.payments, let key = capture.publicKey() else { return .paymentsOff }
        let payment: SpentPayment
        switch SpentPayment.tapped(amount: amount, place: place, card: card, now: now, calendar: calendar) {
        case let .success(ready): payment = ready
        case let .failure(refusal): return refusal
        }
        deleteExpired(now: now)
        guard ownWaiting < limits.maxItems else {
            countMissed(in: missedPaymentsURL)
            return .full
        }
        do {
            let sealed = try payment.sealed(to: key)
            makePlace(within: limits)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            CaptureInboxFolder.excludeFromBackup(folder)
            let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(QuietInbox.paymentExtension)
            try CaptureInboxFolder.write(sealed, to: url, whileLocked: true)
            return nil
        } catch {
            countMissed(in: missedPaymentsURL)
            return .notWritten
        }
    }

    // MARK: The app's side, after Face ID

    /// The payments waiting, with the files they came from: those are deleted once the payments are safely saved
    /// (`removePayments`). One that can't be opened, or is out of date, is deleted here.
    public func payments(with privateKey: Curve25519.KeyAgreement.PrivateKey, now: Date) -> (payments: [SpentPayment], files: [URL]) {
        deleteExpired(now: now)
        var payments: [SpentPayment] = [], files: [URL] = []
        for file in paymentsWaiting() {
            guard let data = try? Data(contentsOf: file.url) else { continue }
            guard let payment = try? SpentPayment.open(data, with: privateKey), !isExpired(payment.at, now: now, limits: limits()) else {
                try? FileManager.default.removeItem(at: file.url)
                countMissed(in: missedPaymentsURL)
                continue
            }
            payments.append(payment)
            files.append(file.url)
        }
        return (payments.sorted { $0.at < $1.at }, files)
    }

    public func removePayments(_ files: [URL]) {
        for file in files { try? FileManager.default.removeItem(at: file) }
    }
}

extension MoneyLock {
    /// The most that wait in the vault for money to be opened. Past it the oldest go: a statement has those by then.
    static let mostWaiting = 1_000

    public var paymentsWaitingCount: Int { paymentsWaiting?.count ?? 0 }
    public var hasPaymentsWaiting: Bool { paymentsWaitingCount > 0 || (paymentsMissed ?? 0) > 0 }

    /// Seals payments that came while money is locked, so only the locked file can open them.
    public mutating func wait(_ payments: [SpentPayment], missed: Int) throws {
        guard let raw = paymentsKey else { throw LockedStoreError.badKey }
        let key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: raw)
        let all = try (paymentsWaiting ?? []) + payments.map { try $0.waiting(to: key) }
        let over = max(all.count - Self.mostWaiting, 0)
        paymentsWaiting = Array(all.dropFirst(over))
        paymentsMissed = (paymentsMissed ?? 0) + missed + over
    }

    /// Once they are in the locked file, or when the person deletes them unread.
    public mutating func clearPaymentsWaiting() {
        paymentsWaiting = nil
        paymentsMissed = nil
    }
}

extension MoneyStore {
    /// The public half of the key payments wait under, made the first time saving them is switched on.
    public mutating func makePaymentsKey() -> Data {
        if let raw = paymentsKey, let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) { return key.publicKey.rawRepresentation }
        let key = Curve25519.KeyAgreement.PrivateKey()
        paymentsKey = key.rawRepresentation
        return key.publicKey.rawRepresentation
    }

    /// As the store opens: what waited in the vault, sealed.
    public mutating func takeIn(_ lock: MoneyLock) {
        guard lock.hasPaymentsWaiting else { return }
        let sealed = lock.paymentsWaiting ?? []
        let key = paymentsKey.flatMap { try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: $0) }
        let opened = key.map { key in sealed.compactMap { try? SpentPayment.openWaiting($0, with: key) } } ?? []
        takeIn(opened, missed: (lock.paymentsMissed ?? 0) + sealed.count - opened.count)
    }

    /// Payments straight from the quiet inbox or typed, matched at once to any statement that has them already.
    public mutating func takeIn(_ spent: [SpentPayment], missed: Int = 0) {
        guard !spent.isEmpty || missed > 0 else { return }
        var book = payments ?? .empty
        book.take(spent, missed: missed)
        book.match(accounts: months?.accounts ?? [])
        payments = book
    }

    /// Changes one that isn't on a statement yet, or every payment's note. Nothing when none is kept.
    public mutating func changePayments(_ change: (inout PaymentBook) -> Void) {
        guard var book = payments else { return }
        change(&book)
        payments = book
    }
}
