import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// What this phone does with the family's AI key (Michael, 26 and 30 Dec 2026): which key pays, a person's own or the
// family's, and what this phone has spent on the family's this month. The key itself is only in the family's sealed
// store (`SharedAIKey`), so it goes when that goes. Having it switches nothing on: the brain, the model, what it may
// see and the consent are this person's own, as they were, and consent is asked for again the first time the family's
// key would make a brain work that had no key here.

/// Whose key pays for a brain.
public enum KeyPayer: String, Codable, Sendable, CaseIterable {
    case family, own
}

/// In the vault, on this device only: never in an encrypted copy or on another of this person's devices. Listed in What
/// Inglenook knows with the key.
public struct FamilyKeyHere: Codable, Sendable, Equatable {
    /// Whose key pays, by brain, once it has been settled. A brain the family's key paid for never moves to a person's
    /// own by itself, whatever becomes of the family's.
    var pays: [String: KeyPayer] = [:]
    /// The day the family's key pays again, by brain, after "Use my own key" at the month's limit.
    var ownUntil: [String: String] = [:]
    /// The key this phone has taken in. One it hasn't, just come, isn't used.
    var taken: UUID?
    /// Its company, to say which one went.
    var takenKind: BrainKind?
    /// One deleted from this phone, so it isn't taken in again unless asked for.
    var declined: UUID?
    /// The family's key this person has said yes to using here. Any other isn't sent with, whoever added it.
    var agreed: UUID?
    /// The person asked for that one back, and it hasn't come yet.
    public private(set) var asksAgain = false
    /// This month's spending and last month's, by "2027-01", on the key in `spentOn`.
    var spent: [String: String] = [:]
    var spentOn: UUID?
    /// The day its company last refused it for having run out.
    public private(set) var ranOut: String?
    /// The company of one that went from the family while it was here, until the person has read what to do.
    public private(set) var gone: BrainKind?

    public static let none = FamilyKeyHere()

    init() {}

    enum CodingKeys: String, CodingKey { case pays, ownUntil, taken, takenKind, declined, agreed, asksAgain, spent, spentOn, ranOut, gone }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pays = ((try? c.decodeIfPresent([String: Lenient<KeyPayer>].self, forKey: .pays)) ?? [:]).compactMapValues(\.value)
        ownUntil = (try? c.decodeIfPresent([String: String].self, forKey: .ownUntil)) ?? [:]
        taken = try? c.decodeIfPresent(UUID.self, forKey: .taken)
        takenKind = try? c.decodeIfPresent(BrainKind.self, forKey: .takenKind)
        declined = try? c.decodeIfPresent(UUID.self, forKey: .declined)
        agreed = try? c.decodeIfPresent(UUID.self, forKey: .agreed)
        asksAgain = (try? c.decodeIfPresent(Bool.self, forKey: .asksAgain)) ?? false
        spent = (try? c.decodeIfPresent([String: String].self, forKey: .spent)) ?? [:]
        spentOn = try? c.decodeIfPresent(UUID.self, forKey: .spentOn)
        ranOut = try? c.decodeIfPresent(String.self, forKey: .ranOut)
        gone = try? c.decodeIfPresent(BrainKind.self, forKey: .gone)
    }

    /// "2027-01".
    static func month(_ now: Date, _ calendar: Calendar) -> String { String(CostDay(now, calendar: calendar).key.prefix(7)) }

    /// The first day of the next calendar month.
    static func next(_ now: Date, _ calendar: Calendar) -> CostDay { CostMonth(holding: CostDay(now, calendar: calendar), startDay: 1).next }

    func total(on key: UUID, in month: String) -> CostSum {
        guard spentOn == key else { return CostSum() }
        return spent[month].flatMap(CostSum.init(kept:)) ?? CostSum()
    }

    mutating func add(_ sum: CostSum, on key: UUID, in month: String) {
        if spentOn != key {
            spentOn = key
            spent = [:]
        }
        spent[month] = (total(on: key, in: month) + sum).kept
        // Nothing reads an older month.
        for old in spent.keys.sorted().dropLast(2) { spent[old] = nil }
    }

    mutating func noteRanOut(_ day: String?) { ranOut = day }

    /// This person deleted the family's key from this phone, and may ask for it again.
    public var wasDeletedHere: Bool { declined != nil }

    /// - Parameter key: the one deleted from this phone, or nil once there is nothing to get back.
    mutating func decline(_ key: UUID?) {
        declined = key
        asksAgain = false
    }

    mutating func askAgain() { asksAgain = declined != nil }

    /// The person has read that the family's key went.
    public mutating func hasReadItWent() { gone = nil }

    /// Takes in a key that has just come, or notes that the one here has gone.
    mutating func take(_ key: SharedAIKey?) {
        guard let key else {
            guard taken != nil || spentOn != nil else { return }
            taken = nil
            takenKind = nil
            spentOn = nil
            spent = [:]
            ranOut = nil
            ownUntil = [:]
            return
        }
        taken = key.id
        takenKind = key.kind
        decline(nil)
        ranOut = nil
        gone = nil
    }

    mutating func wentAway(_ kind: BrainKind) { gone = kind }
}

/// The family's key as the screens show it. There is no field for the key.
public struct FamilyAIKey: Sendable, Equatable {
    public struct Spender: Sendable, Equatable, Identifiable {
        public var id: UUID
        public var name: String
        public var isYou: Bool
        /// In millionths of a dollar.
        public var cost: Int
    }

    public var kind: BrainKind
    public var addedBy: String
    public var isMine: Bool
    public var addedAt: Date
    /// The month's limit, in millionths of a dollar.
    public var month: Int
    /// Each adult's total this month, you first, then by name.
    public var spenders: [Spender]
    /// Some of what this phone used has no known price, so it isn't in the figures.
    public var unpriced: Int
    /// The first day of the next month.
    public var next: CostDay

    public var spent: Int { spenders.reduce(0) { $0 + $1.cost } }
}

/// Why a brain couldn't be asked, when it is about whose key pays. Nothing moved to another key or another company.
public struct FamilyKeyStopped: Error, Equatable, LocalizedError {
    public enum Why: Sendable, Equatable {
        /// The company refused the family's key because its credit or its own limit is used up.
        case ranOut
        /// The family's key paid for this brain, and there is none now. This person's own waits to be chosen.
        case gone
    }

    public var kind: BrainKind
    public var why: Why
    /// This person has a key of their own for the same company.
    public var hasOwn: Bool

    public init(kind: BrainKind, why: Why, hasOwn: Bool) {
        self.kind = kind
        self.why = why
        self.hasOwn = hasOwn
    }

    public var errorDescription: String? {
        let name = PriceCheck.searcher(kind) ?? kind.name, company = PriceCheck.provider(kind) ?? kind.name
        switch why {
        case .ranOut:
            return "The family's \(name) key has run out at \(company), so it didn't answer. "
                + (hasOwn ? "Your own key can answer instead if you choose it, in Settings, Brain. What it costs is yours."
                    : "Whoever added it can top it up there, or you can add a key of your own in Settings, Brain.")
        case .gone:
            return "The family's \(name) key has gone, so nothing was sent. Your own key isn't used until you choose it, in Settings, Brain."
        }
    }
}

public enum KeyRunOut {
    /// Whether a company refused a key for want of credit or at a spending limit, and not because it is busy. Read from
    /// the start of what it said, and only the fact is kept. Checked against each company's own pages, 30 Dec 2026.
    public static func isWhy(_ error: Error, kind: BrainKind) -> Bool {
        guard case BrainError.provider(let status, let message) = error else { return false }
        if status == 402 { return true }
        guard [400, 403, 429].contains(status) else { return false }
        let said = message.lowercased()
        // Google says "exceeded your current quota" for its limit by the minute too.
        let words = signs + (kind == .gemini ? [] : ["exceeded your current quota"])
        return words.contains { said.contains($0) }
    }

    private static let signs = [
        "credit balance", "credit_balance", "billing_error", "insufficient_quota", "billing_hard_limit", "specified api usage limits",
        "workspace api usage limits", "spend limit", "spend_limit", "spending limit", "spend cap", "spending cap", "usage_limit_exceeded",
        "prepayment credits", "prepaid credits"
    ]
}

extension BrainRequest {
    /// The key a request goes with, so what it costs is counted against the one that paid.
    static func key(in request: URLRequest, kind: BrainKind) -> String? {
        switch kind {
        case .claude: request.value(forHTTPHeaderField: "x-api-key")
        case .openAI: request.value(forHTTPHeaderField: "Authorization").map { $0.hasPrefix("Bearer ") ? String($0.dropFirst(7)) : $0 }
        case .gemini: request.value(forHTTPHeaderField: "x-goog-api-key")
        case .onDevice, .privateCloud, .ollama: nil
        }
    }
}

extension Vault {
    // MARK: Which key

    /// The family's key, where it may be used: Family is on, this phone is in it and an adult's, and the key has been
    /// taken in here. Never on a child's phone.
    private var usableAIKey: SharedAIKey? {
        guard policy.allows(.read, on: .family), costAsker != .child, let key = family?.replica?.aiKey,
              familyKey.taken == key.id, familyKey.declined != key.id else { return nil }
        return key
    }

    private func aiKeyHere(for kind: BrainKind) -> SharedAIKey? { usableAIKey.flatMap { $0.kind == kind ? $0 : nil } }

    /// Whose key pays for this brain now, or nil with none to use. The family's to start with, for someone with none of
    /// their own; their own, for someone who has one. A brain the family's key paid for waits when that key goes: it
    /// never moves to one that costs this person money unless they say so.
    public func keyPayer(for kind: BrainKind, now: Date = Date(), calendar: Calendar = .current) -> KeyPayer? {
        guard kind.needsAPIKey else { return nil }
        let hasOwn = ownBrainKey(for: kind) != nil, hasFamily = aiKeyHere(for: kind) != nil
        if familyKey.pays[kind.rawValue] == .family {
            if hasOwn, hasFamily, let until = familyKey.ownUntil[kind.rawValue], CostDay(now, calendar: calendar).key < until { return .own }
            return hasFamily ? .family : nil
        }
        return hasOwn ? .own : hasFamily ? .family : nil
    }

    /// The key to send with: the person's own or the family's, as `keyPayer` says. Nil with none to use, and while this
    /// person hasn't said yes to the family's (`asksBeforeFamilyKey`).
    public func brainKey(for kind: BrainKind, now: Date = Date(), calendar: Calendar = .current) -> String? {
        switch keyPayer(for: kind, now: now, calendar: calendar) {
        case .own: ownBrainKey(for: kind)
        case .family: aiKeyHere(for: kind).flatMap { $0.id == familyKey.agreed ? $0.key : nil }
        case nil: nil
        }
    }

    /// True when the family's key would pay for this brain and this person hasn't said yes to using it: one they haven't
    /// used before, or one that would take over from a key of their own.
    public func asksBeforeFamilyKey(_ kind: BrainKind, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let key = aiKeyHere(for: kind), key.id != familyKey.agreed else { return false }
        return keyPayer(for: kind, now: now, calendar: calendar) == .family
    }

    /// The person said yes to using the family's key: on the consent sheet, which says whose account it goes through, or
    /// where keys are chosen.
    public mutating func agreeToFamilyKey(for kind: BrainKind) {
        guard let key = aiKeyHere(for: kind) else { return }
        familyKey.agreed = key.id
    }

    /// Why there is no key to send with, for a brain that needs one.
    public func missingKey(for kind: BrainKind) -> Error {
        if waitsForOwnKey(kind) { return FamilyKeyStopped(kind: kind, why: .gone, hasOwn: true) }
        return BrainError.missingAPIKey
    }

    /// True when the family's key paid for this brain and has gone, and this person's own waits to be chosen.
    public func waitsForOwnKey(_ kind: BrainKind) -> Bool {
        kind.needsAPIKey && ownBrainKey(for: kind) != nil && keyPayer(for: kind) == nil
    }

    /// True when there is a choice to make: a key of each kind here for the same brain.
    public func hasKeyChoice(for kind: BrainKind) -> Bool { ownBrainKey(for: kind) != nil && aiKeyHere(for: kind) != nil }

    /// The person chose whose key pays, on the screen for keys.
    public mutating func choosePayer(_ payer: KeyPayer, for kind: BrainKind) {
        guard kind.needsAPIKey else { return }
        familyKey.ownUntil[kind.rawValue] = nil
        familyKey.pays[kind.rawValue] = payer
        if payer == .family { agreeToFamilyKey(for: kind) }
    }

    /// "Use my own key", said where the family's couldn't answer: until the family's month starts again, or from now on
    /// if the family has no key any more. False with no key of their own.
    @discardableResult
    public mutating func useOwnKeyForNow(for kind: BrainKind, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard ownBrainKey(for: kind) != nil else { return false }
        if aiKeyHere(for: kind) != nil {
            familyKey.pays[kind.rawValue] = .family
            familyKey.ownUntil[kind.rawValue] = FamilyKeyHere.next(now, calendar).key
        } else {
            choosePayer(.own, for: kind)
        }
        return true
    }

    /// The day the family's key pays again, while this person's own stands in for it.
    public func ownKeyStandsInUntil(_ kind: BrainKind, now: Date = Date(), calendar: Calendar = .current) -> CostDay? {
        guard familyKey.pays[kind.rawValue] == .family, keyPayer(for: kind, now: now, calendar: calendar) == .own else { return nil }
        return familyKey.ownUntil[kind.rawValue].flatMap(CostDay.init(key:))
    }

    /// Whether this text is the family's key, which is nobody's own.
    public func isFamilyAIKey(_ typed: String) -> Bool {
        guard case .aiKey(.key(let key))? = family?.replica?.entries[SharedAIKey.recordName]?.record.item else { return false }
        return key.key == typed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Before a person's own key is saved where there was none: a brain the family's key pays for, with their yes, stays with
    /// it. Otherwise theirs does.
    mutating func settlePayer(beforeOwnKeyFor kind: BrainKind) {
        guard ownBrainKey(for: kind) == nil else { return }
        familyKey.pays[kind.rawValue] = aiKeyHere(for: kind).flatMap { $0.id == familyKey.agreed ? .family : nil }
    }

    /// Before a person's own key is deleted while it pays: the family's takes over only once they have said yes to that.
    mutating func settlePayer(beforeDeletingOwnKeyFor kind: BrainKind) {
        guard keyPayer(for: kind) == .own, aiKeyHere(for: kind) != nil else { return }
        familyKey.agreed = nil
        withdrawConsent(for: kind)
    }

    // MARK: The key itself

    /// The family's key as the screens show it, or nil with none to use here.
    public func familyAIKey(now: Date = Date(), calendar: Calendar = .current) -> FamilyAIKey? {
        guard let key = usableAIKey, let replica = family?.replica, let me = replica.memberID else { return nil }
        let month = FamilyKeyHere.month(now, calendar), here = familyKey.total(on: key.id, in: month)
        let elsewhere = replica.aiSpendElsewhere(on: key.id, in: month)
        let spenders = replica.adults.map { adult in
            FamilyAIKey.Spender(id: adult.id, name: adult.name, isYou: adult.id == me,
                                cost: (elsewhere[adult.id] ?? 0) * 10_000 + (adult.id == me ? here.cost : 0))
        }.sorted { ($0.isYou ? 0 : 1, $0.name, $0.id.uuidString) < ($1.isYou ? 0 : 1, $1.name, $1.id.uuidString) }
        return FamilyAIKey(kind: key.kind, addedBy: replica.adults.first { $0.id == key.addedBy }?.name ?? "", isMine: key.addedBy == me,
                           addedAt: key.addedAt, month: key.month, spenders: spenders, unpriced: here.unpriced,
                           next: FamilyKeyHere.next(now, calendar))
    }

    /// The person typed a key made for the family, on Family's own screen. Refused when it is one of their own here.
    public mutating func addFamilyAIKey(_ typed: String, for kind: BrainKind, month: Int, now: Date = Date()) throws {
        guard policy.allows(.read, on: .family), family?.replica != nil else { throw FamilyReplicaError.notReady(FamilyKeyWords.notInFamily) }
        guard costAsker != .child else { throw FamilyReplicaError.refused(FamilyKeyWords.adultsOnly) }
        guard familyKey.declined == nil else { throw FamilyReplicaError.refused(FamilyKeyWords.oneAtATime) }
        let personal = Array(brainKeys.values)
        let added = try family?.replica?.addAIKey(typed, for: kind, month: month, personal: personal, now: now)
        settleFamilyAIKey(now: now)
        // They made it and typed it, and pay for it.
        familyKey.agreed = added?.id
    }

    /// Whoever added it changes what the family may spend in a month.
    public mutating func setFamilyAIKeyMonth(_ month: Int, now: Date = Date()) throws {
        guard costAsker != .child else { throw FamilyReplicaError.refused(FamilyKeyWords.adultsOnly) }
        try family?.replica?.setAIKeyMonth(month, now: now)
    }

    /// Delete. Whoever added it takes it from everyone, at the next sync; anyone else deletes it from this phone.
    public mutating func deleteFamilyAIKey(now: Date = Date()) throws {
        guard let key = usableAIKey else { throw FamilyReplicaError.notReady(FamilyKeyWords.none) }
        if key.addedBy == family?.replica?.memberID {
            try family?.replica?.removeAIKey(now: now)
            settleFamilyAIKey(now: now)
        } else {
            family?.replica?.dropAIKeyHere()
            settlePayers(without: key.kind)
            familyKey.take(nil)
            familyKey.decline(key.id)
        }
    }

    /// The person wants the key they deleted from this phone back: the next sync brings it, if the family still has it.
    public mutating func askForFamilyAIKeyAgain() {
        familyKey.askAgain()
        family?.replica?.readEverythingAgain()
    }

    /// After each sync, after a key is added, and once this phone is out of the family: takes in a key that has come, and
    /// notes one that has gone. A key that has just come switches no brain on: where this phone had no key for that brain,
    /// what was agreed to before is asked again.
    public mutating func settleFamilyAIKey(now: Date = Date(), calendar: Calendar = .current) {
        guard let replica = family?.replica, policy.allows(.read, on: .family) else {
            if family?.replica == nil { loseFamilyAIKey(forGood: true) }
            return
        }
        guard let key = replica.aiKey else {
            // Out of reach isn't gone: what this phone spent this month still counts if the key comes back.
            if replica.spaceGoneSince == nil { loseFamilyAIKey(forGood: replica.aiKeyWasTakenBack || replica.phase != .member) }
            return
        }
        if costAsker == .child || (familyKey.declined == key.id && !familyKey.asksAgain) {
            family?.replica?.dropAIKeyHere()
            if costAsker == .child {
                familyKey.take(nil)
                familyKey.decline(key.id)
            }
            return
        }
        guard familyKey.taken != key.id else { return }
        familyKey.take(key)
        // One that was here before, and was deleted from this phone alone: what it had spent this month still counts.
        let month = FamilyKeyHere.month(now, calendar), said = replica.aiSpendHere(on: key.id, in: month)
        if familyKey.spentOn != key.id, said > 0 { familyKey.add(CostSum(cost: said * 10_000), on: key.id, in: month) }
        if ownBrainKey(for: key.kind) == nil { withdrawConsent(for: key.kind) }
    }

    /// - Parameter forGood: it was deleted for everyone, or this phone is out of the family. One deleted from this phone
    ///   alone isn't here either, and may still be asked for.
    private mutating func loseFamilyAIKey(forGood: Bool) {
        if familyKey.taken != nil {
            let kinds = BrainKind.allCases.filter { familyKey.pays[$0.rawValue] == .family }
            for kind in kinds { settlePayers(without: kind) }
            if let kind = familyKey.takenKind { familyKey.wentAway(kind) }
        }
        familyKey.take(nil)
        if forGood {
            familyKey.decline(nil)
            familyKey.agreed = nil
        }
    }

    /// With no key of their own to hold back, there is nothing to remember.
    private mutating func settlePayers(without kind: BrainKind) {
        if ownBrainKey(for: kind) == nil { familyKey.pays[kind.rawValue] = nil }
    }

    // MARK: What it costs

    /// What stops a send from going, or nil. On the family's key it is the family's month, over every phone, and never
    /// this person's own limits.
    public func costStop(_ job: CostJob, now: Date, calendar: Calendar) -> CostStop? {
        guard keyPayer(for: job.kind, now: now, calendar: calendar) == .family, let key = familyAIKey(now: now, calendar: calendar) else {
            return CostGate.stop(job, book: costs, asker: costAsker, now: now, calendar: calendar)
        }
        var book = CostBook.empty
        book.setLimits(CostLimits(month: key.month), for: job.kind)
        book.setPrice(costs.typedPrice(job.model, kind: job.kind), for: job.model, kind: job.kind)
        book.carriedOn = costs.carriedOn
        let stop = CostGate.stop(job, book: book, asker: costAsker, elsewhere: key.spent, daily: false, now: now, calendar: calendar)
        guard case .month(let amount, let next)? = stop else { return stop }
        return .familyMonth(amount: amount, next: next, isMine: key.isMine, hasOwn: ownBrainKey(for: job.kind) != nil)
    }

    /// The family's key a request goes with, or nil for a person's own.
    public func familyAIKeyID(in request: URLRequest, kind: BrainKind) -> UUID? {
        guard let key = aiKeyHere(for: kind), BrainRequest.key(in: request, kind: kind) == key.key else { return nil }
        return key.id
    }

    /// Counts one use, against the key that paid for it. On the family's, only the month's sum is kept.
    /// - Parameter familyKeyID: from `familyAIKeyID(in:kind:)`, taken before it went. One that has gone since counts for nothing.
    public mutating func countUse(_ use: CostUse, familyKeyID: UUID?, keyMark: String?, deviceName: String) {
        guard let familyKeyID else { return costs.record(use, keyMark: keyMark, deviceName: deviceName) }
        guard familyKey.taken == familyKeyID else { return }
        familyKey.add(CostSum(uses: 1, cost: use.cost ?? 0, estimates: use.isEstimate ? 1 : 0, unpriced: use.cost == nil ? 1 : 0),
                      on: familyKeyID, in: String(use.day.prefix(7)))
        if familyKey.ranOut != nil { familyKey.noteRanOut(nil) }
    }

    /// What to say when a send on the family's key failed: that it has run out, if that is why, or the error as it was.
    public mutating func familyKeyError(_ error: Error, familyKeyID: UUID?, kind: BrainKind, now: Date = Date(), calendar: Calendar = .current) -> Error {
        guard let familyKeyID, KeyRunOut.isWhy(error, kind: kind) else { return error }
        if familyKey.taken == familyKeyID { familyKey.noteRanOut(CostDay(now, calendar: calendar).key) }
        return FamilyKeyStopped(kind: kind, why: .ranOut, hasOwn: ownBrainKey(for: kind) != nil)
    }
}

extension FamilyState {
    /// Before a sync: this phone's total for the month on the family's key, in whole cents, so the limit holds across the
    /// phones. Taken back when the key goes.
    public mutating func shareAISpend(_ here: FamilyKeyHere, now: Date = Date(), calendar: Calendar = .current) {
        guard let replica else { return }
        guard let key = replica.aiKey, here.taken == key.id else {
            // One that is out of reach, or was deleted from this phone alone, may come back, and what was spent still counts.
            if replica.aiKeyWasTakenBack { self.replica?.shareAISpend(nil, now: now) }
            return
        }
        let month = FamilyKeyHere.month(now, calendar), cost = here.total(on: key.id, in: month).cost
        self.replica?.shareAISpend(SharedAISpend(keyID: key.id, deviceID: replica.deviceID, month: month, cents: (cost + 9_999) / 10_000), now: now)
    }
}

#if DEBUG
/// An invented family with a key, for a UI test's seed (rule 7): Sam's phone, with Robin the other adult.
public enum FamilyKeyInvented {
    public enum Which: Sendable, Equatable {
        /// Sam added it, and both have used it.
        case sams
        /// Robin added it.
        case robins(used: Bool)
        /// Robin added one, and it has gone from the family.
        case gone
    }

    public static func add(_ which: Which?, to vault: inout Vault, now: Date) {
        let phone = FamilyDevice(name: "Robin's iPhone", publicKey: FamilyDeviceKey().publicKey)
        let robin = FamilyMember(name: "Robin", colour: .teal, devices: [phone])
        guard var replica = try? FamilyReplica.start(memberName: "Sam", colour: .orange, deviceName: "Sam's iPhone", now: now),
              let sam = replica.memberID else { return }
        try? replica.share(.member(robin), now: now)
        if let which {
            let adder = which == .sams ? sam : robin.id, month = FamilyKeyHere.month(now, .current)
            let key = SharedAIKey(kind: .claude, key: "an-invented-key-for-the-family", addedBy: adder, addedAt: now, month: 20_000_000)
            replica.invent(.key(key), by: adder, on: which == .sams ? replica.deviceID : phone.id, now: now)
            let theirs = which == .robins(used: true) ? 1_880 : 240
            replica.invent(.spent(SharedAISpend(keyID: key.id, deviceID: phone.id, month: month, cents: theirs)), by: robin.id, on: phone.id, now: now)
            vault.family = FamilyState(replica: replica)
            vault.settleFamilyAIKey(now: now)
            vault.choosePayer(.family, for: .claude)
            vault.familyKey.add(CostSum(uses: 4, cost: 1_340_000), on: key.id, in: month)
            guard which == .gone else { return }
            vault.family?.replica?.dropAIKeyHere()
            vault.settleFamilyAIKey(now: now)
        } else {
            vault.family = FamilyState(replica: replica)
        }
    }
}

extension FamilyReplica {
    fileprivate mutating func invent(_ shared: SharedAIKeyItem, by member: UUID, on device: UUID, now: Date) {
        let item = FamilyItem.aiKey(shared)
        entries[item.recordName] = Entry(record: FamilyRecord(item: item, counter: 1, deviceID: device, author: member, at: now),
                                         serverTag: nil, pending: false, sealedEpoch: epoch)
    }
}
#endif
