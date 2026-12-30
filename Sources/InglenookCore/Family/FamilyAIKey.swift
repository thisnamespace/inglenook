import Foundation

// The family's AI key (Michael, 26 and 30 Dec 2026): a key for Claude, ChatGPT or Gemini that one adult makes for the
// family and enters once. It goes to the other approved adults' phones as every shared item does, sealed with the
// family's own key, so iCloud can't read it and a phone that hasn't compared the safety code can't open it. It is not
// anyone's own key: those are `FamilyRules.Content.brainKey`, which is never shared, and `addAIKey` refuses the same
// text as one. Each phone also shares one figure, what it has spent on the family key this month, so that the month's
// limit holds for the family: never what was asked, when, or with which model.

/// The key itself, and the limit whoever added it set.
public struct SharedAIKey: Codable, Sendable, Hashable, Identifiable {
    /// The family has one at a time, whichever company it is for.
    static let recordName = "aikey"
    static let keyLengths = 16...400

    /// New for each key, so spending on an old one is never counted towards the next.
    public var id: UUID
    public var kind: BrainKind
    /// Never shown, logged or said once it has been entered. `Vault.brainKey(for:)` is the only way out.
    var key: String
    public var addedBy: UUID
    public var addedAt: Date
    /// What the family may spend on it in a calendar month, in millionths of a dollar.
    public var month: Int

    init(id: UUID = UUID(), kind: BrainKind, key: String, addedBy: UUID, addedAt: Date, month: Int) {
        self.id = id
        self.kind = kind
        self.key = key
        self.addedBy = addedBy
        self.addedAt = addedAt
        self.month = month
    }

    func validate() throws {
        guard kind.usesYourKey else { throw FamilyModelError.invalid("Only Claude, ChatGPT or Gemini takes a key") }
        guard Self.looksRight(key) else { throw FamilyModelError.invalid("That isn't a key") }
        guard (1...CostLimits.most * 1_000_000).contains(month) else { throw FamilyModelError.invalid("The month's limit is out of range") }
    }

    /// One long word with no spaces, as every company's keys are.
    static func looksRight(_ key: String) -> Bool {
        keyLengths.contains(key.count) && key.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) }
    }
}

/// Printed, dumped or put in a message, it says what it is and never the key.
extension SharedAIKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "The family's AI key" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:] as KeyValuePairs<String, Any>) }
}

/// What one phone has spent on the family's key in one month, and nothing else.
public struct SharedAISpend: Codable, Sendable, Hashable {
    static let prefix = "aispend."
    static func recordName(_ device: UUID) -> String { prefix + device.uuidString }

    public var keyID: UUID
    /// The phone. One record for each, written over as the month goes on, so no history builds up.
    public var deviceID: UUID
    /// "2027-01".
    public var month: String
    /// In whole cents, rounded up, so it can't be read as the cost of one question.
    public var cents: Int

    init(keyID: UUID, deviceID: UUID, month: String, cents: Int) {
        self.keyID = keyID
        self.deviceID = deviceID
        self.month = month
        self.cents = cents
    }

    func validate() throws {
        guard CostDay(key: month + "-01") != nil else { throw FamilyModelError.invalid("Month is not yyyy-MM") }
        guard (0...100_000_000).contains(cents) else { throw FamilyModelError.invalid("The month's spending is out of range") }
    }
}

public enum SharedAIKeyItem: Codable, Sendable, Hashable {
    case key(SharedAIKey)
    case spent(SharedAISpend)

    var recordName: String {
        switch self {
        case .key: SharedAIKey.recordName
        case .spent(let spent): SharedAISpend.recordName(spent.deviceID)
        }
    }

    func validate() throws {
        switch self {
        case .key(let key): try key.validate()
        case .spent(let spent): try spent.validate()
        }
    }
}

extension FamilyShareGate {
    /// Only an adult, only their own, and never through the ordinary way of sharing (`FamilyReplica.addAIKey`).
    static func check(_ item: SharedAIKeyItem, me: UUID, members: [FamilyMember]) -> FamilyRuleDecision {
        guard let mine = members.first(where: { $0.id == me }), mine.role == .adult else { return .refused(FamilyKeyWords.adultsOnly) }
        switch item {
        case .key(let key):
            return key.addedBy == me ? .allowed : .refused(FamilyKeyWords.onlyWhoeverAdded)
        case .spent(let spent):
            return mine.devices.contains { $0.id == spent.deviceID } ? .allowed : .refused("Each phone says only what it spent itself.")
        }
    }
}

/// What a phone that has no copy of the family's key still knows of it, so that it can be taken back: never the key.
struct AIKeyNotHere: Codable, Sendable, Equatable {
    var id: UUID
    var kind: BrainKind
    /// The change of it that was here last.
    var counter: UInt64
}

extension FamilyReplica {
    /// The family's key, if this phone may use one: it is in the family, whoever added it still is, and iCloud can
    /// still be asked whether that is so. The adult who added it keeps it while the family's space is out of reach.
    var aiKey: SharedAIKey? {
        guard phase == .member, let record = entries[SharedAIKey.recordName]?.record, case .aiKey(.key(let key))? = record.item,
              record.author == key.addedBy, adults.contains(where: { $0.id == key.addedBy }) else { return nil }
        guard spaceGoneSince == nil || key.addedBy == memberID else { return nil }
        return key
    }

    /// The company of the family's key, whether or not this phone has a copy: what goes when an adult does.
    public var aiKeyCompany: BrainKind? {
        if case .aiKey(.key(let key))? = entries[SharedAIKey.recordName]?.record.item { return key.kind }
        return entries[SharedAIKey.recordName] == nil ? aiKeyNotHere?.kind : nil
    }

    /// Which key the family has, as far as this phone knows.
    var aiKeyID: UUID? {
        if case .aiKey(.key(let key))? = entries[SharedAIKey.recordName]?.record.item { return key.id }
        return entries[SharedAIKey.recordName] == nil ? aiKeyNotHere?.id : nil
    }

    /// The family's key was deleted for everyone, and none has taken its place.
    var aiKeyWasTakenBack: Bool { entries[SharedAIKey.recordName]?.record.deleted == true }

    /// What the other phones have spent on this key this month, in cents, by the adult whose phones they are.
    func aiSpendElsewhere(on key: UUID, in month: String) -> [UUID: Int] {
        var owners: [UUID: UUID] = [:]
        for adult in adults { for device in adult.devices { owners[device.id] = adult.id } }
        var totals: [UUID: Int] = [:]
        for (name, entry) in entries where name.hasPrefix(SharedAISpend.prefix) {
            guard case .aiKey(.spent(let spent))? = entry.record.item, spent.keyID == key, spent.month == month,
                  spent.deviceID != deviceID, let owner = owners[spent.deviceID] else { continue }
            totals[owner, default: 0] += spent.cents
        }
        return totals
    }

    /// What this phone has said it spent on this key this month, in cents.
    func aiSpendHere(on key: UUID, in month: String) -> Int {
        guard case .aiKey(.spent(let spent))? = entries[SharedAISpend.recordName(deviceID)]?.record.item, spent.keyID == key, spent.month == month else { return 0 }
        return spent.cents
    }

    /// Adds the family's key. The person typed it for the family, on Family's own screen.
    /// - Parameter personal: every key of this person's own on this phone. The same text is refused.
    @discardableResult
    mutating func addAIKey(_ typed: String, for kind: BrainKind, month: Int, personal: [String], now: Date) throws -> SharedAIKey {
        guard phase == .member, let me = memberID else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        guard spaceGoneSince == nil else { throw FamilyReplicaError.refused(FamilyRules.spaceGoneNotice) }
        guard aiKey == nil else { throw FamilyReplicaError.refused(FamilyKeyWords.oneAtATime) }
        let key = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SharedAIKey.looksRight(key) else { throw FamilyReplicaError.refused(FamilyKeyWords.notAKey) }
        guard !personal.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == key }) else {
            throw FamilyReplicaError.refused(FamilyKeyWords.sameAsYours)
        }
        let added = SharedAIKey(kind: kind, key: key, addedBy: me, addedAt: now, month: month)
        try writeAI(.key(added), now: now)
        return added
    }

    /// Only whoever added it changes the month's limit.
    mutating func setAIKeyMonth(_ month: Int, now: Date) throws {
        guard var key = aiKey else { throw FamilyReplicaError.notReady(FamilyKeyWords.none) }
        guard key.month != month else { return }
        key.month = month
        try writeAI(.key(key), now: now)
    }

    /// Whoever added it takes it back from everyone.
    mutating func removeAIKey(now: Date) throws {
        guard let key = aiKey else { throw FamilyReplicaError.notReady(FamilyKeyWords.none) }
        guard key.addedBy == memberID else { throw FamilyReplicaError.refused(FamilyKeyWords.onlyWhoeverAdded) }
        try guardNewer(SharedAIKey.recordName)
        takeBackAIKey(now: now)
    }

    /// An adult is leaving or was removed, and may have kept the key, so it goes from every phone, whoever added it, and
    /// whether or not this one has a copy.
    mutating func takeBackAIKey(now: Date) {
        guard phase == .member else { return }
        if let entry = entries[SharedAIKey.recordName] {
            if let item = entry.record.item { write(item, deleted: true, now: now) }
        } else if let gone = aiKeyNotHere {
            entries[SharedAIKey.recordName] = Entry(record: FamilyRecord(takenBack: SharedAIKey.recordName, counter: gone.counter + 1, deviceID: deviceID),
                                                    serverTag: nil, pending: true, sealedEpoch: nil)
        }
    }

    /// Deletes this phone's copy and nobody else's.
    mutating func dropAIKeyHere() {
        if let record = entries[SharedAIKey.recordName]?.record, case .aiKey(.key(let key))? = record.item {
            aiKeyNotHere = AIKeyNotHere(id: key.id, kind: key.kind, counter: record.counter)
        }
        entries[SharedAIKey.recordName] = nil
        held[SharedAIKey.recordName] = nil
        outbox[SharedAIKey.recordName] = nil
    }

    /// While the family's space is out of reach nobody can say whether this phone is still in the family, so a key
    /// someone else added goes. It comes again with everything else if the space is back.
    mutating func dropOthersAIKey() {
        guard case .aiKey(.key(let key))? = entries[SharedAIKey.recordName]?.record.item, key.addedBy != memberID else { return }
        dropAIKeyHere()
    }

    /// The next sync reads everything again, so a key deleted from this phone alone can come back.
    mutating func readEverythingAgain() { changeToken = nil }

    /// Says what this phone has spent this month, when that has changed. Nil takes back what it said.
    mutating func shareAISpend(_ spend: SharedAISpend?, now: Date) {
        guard phase == .member, !leaving else { return }
        let existing = entries[SharedAISpend.recordName(deviceID)]?.record.item
        guard let spend else {
            if let existing { write(existing, deleted: true, now: now) }
            return
        }
        guard existing != .aiKey(.spent(spend)), existing != nil || spend.cents > 0 else { return }
        try? writeAI(.spent(spend), now: now)
    }

    private mutating func writeAI(_ shared: SharedAIKeyItem, now: Date) throws {
        guard let me = memberID else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        let item = FamilyItem.aiKey(shared)
        if case .refused(let reason) = FamilyShareGate.check(item, me: me, members: members) { throw FamilyReplicaError.refused(reason) }
        do { try item.validate() } catch FamilyModelError.invalid(let why) { throw FamilyReplicaError.refused(why + ".") }
        try guardNewer(item.recordName)
        write(item, now: now)
    }
}
