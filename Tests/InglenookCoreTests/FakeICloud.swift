import Foundation
@testable import InglenookCore

/// A fake of the family's iCloud zone: one owner, participants who accepted the invite, change
/// tags, change tokens, and phones that can go offline. Each phone talks to it through its own
/// `FakeICloud.Client`, as each real phone has its own CloudKit connection.
actor FakeICloud {
    struct Stored {
        var record: FamilyCloudRecord
        var sequence: Int
    }

    let owner: String
    private(set) var records: [String: Stored] = [:]
    private var deletedAt: [String: Int] = [:]
    private var sequence = 0
    private(set) var participants: Set<String> = []
    private(set) var invited: Set<String> = []
    private var offline: Set<String> = []
    private(set) var stopped = false
    /// Whether iCloud says the zone isn't there, with everything still in it.
    private var hidden = false
    /// Accounts iCloud wants to check first.
    private var unverified: Set<String> = []
    /// Whether reading the share fails, or comes back without its owner.
    private var shareUnreadable = false
    private var shareWithoutOwner = false
    /// Saves of records whose names start with these fail, as a lost connection does.
    private var failingSaves: [String] = []
    /// What happened, in order: "off alex", "save epoch.2".
    private(set) var log: [String] = []

    init(owner: String) {
        self.owner = owner
    }

    nonisolated func client(_ account: String) -> Client { Client(cloud: self, account: account) }

    /// The other adult taps the invite link and iOS accepts the share.
    func accept(_ account: String) {
        invited.remove(account)
        participants.insert(account)
    }

    /// Sent the invite, and not opened yet.
    func invite(_ account: String) { invited.insert(account) }
    func setHidden(_ value: Bool) { hidden = value }
    func setUnverified(_ account: String, _ value: Bool) {
        if value { unverified.insert(account) } else { unverified.remove(account) }
    }
    func setShareUnreadable(_ value: Bool) { shareUnreadable = value }
    func setShareWithoutOwner(_ value: Bool) { shareWithoutOwner = value }
    func failSaves(of prefixes: [String]) { failingSaves = prefixes }
    func clearLog() { log = [] }
    func setOffline(_ account: String, _ value: Bool) {
        if value { offline.insert(account) } else { offline.remove(account) }
    }

    /// Writes a record behind every phone's back, as a newer app or someone in the middle might.
    func plant(_ record: FamilyCloudRecord) {
        sequence += 1
        var stored = record
        stored.tag = "tag-\(sequence)"
        records[record.name] = Stored(record: stored, sequence: sequence)
    }

    var payloads: [Data] { records.values.map(\.record.payload) }

    private func check(_ account: String) throws {
        guard !unverified.contains(account) else { throw FamilyTransportError.needsVerification }
        guard !stopped, !hidden, account == owner || participants.contains(account) else { throw FamilyTransportError.familyEnded }
        guard !offline.contains(account) else { throw FamilyTransportError.offline }
    }

    func fetch(_ account: String, since token: Data?) throws -> FamilyChanges {
        try check(account)
        let after = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        let changed = records.values.filter { $0.sequence > after }.sorted { $0.sequence < $1.sequence }.map(\.record)
        let gone = deletedAt.filter { $0.value > after }.map(\.key)
        return FamilyChanges(records: changed, deletions: gone, token: Data(String(sequence).utf8))
    }

    func save(_ account: String, _ record: FamilyCloudRecord) throws -> FamilyCloudRecord {
        try check(account)
        guard !failingSaves.contains(where: { record.name.hasPrefix($0) }) else { throw FamilyTransportError.offline }
        if let existing = records[record.name], existing.record.tag != record.tag {
            throw FamilyTransportError.serverRecordChanged(existing.record)
        }
        sequence += 1
        var saved = record
        saved.tag = "tag-\(sequence)"
        // iCloud says who wrote a join request, whatever the request says.
        saved.creator = record.type == .joinRequest ? records[record.name]?.record.creator ?? account : nil
        log.append("save \(record.name)")
        records[record.name] = Stored(record: saved, sequence: sequence)
        deletedAt[record.name] = nil
        return saved
    }

    func delete(_ account: String, _ name: String) throws {
        try check(account)
        sequence += 1
        records[name] = nil
        deletedAt[name] = sequence
    }

    func share(_ account: String) throws -> [FamilyParticipant] {
        try check(account)
        guard account == owner, !shareUnreadable else { throw FamilyTransportError.offline }
        let others = participants.sorted().map { FamilyParticipant(account: $0, standing: .joined) }
            + invited.sorted().map { FamilyParticipant(account: $0, standing: .invited) }
        return shareWithoutOwner ? others : [FamilyParticipant(account: owner, standing: .owner)] + others
    }

    func takeOff(_ account: String, _ others: Set<String>) throws {
        try check(account)
        guard account == owner, !shareUnreadable else { throw FamilyTransportError.offline }
        for other in others.sorted() { log.append("off \(other)") }
        participants.subtract(others)
        invited.subtract(others)
    }

    func leave(_ account: String) throws {
        try check(account)
        participants.remove(account)
    }

    func stop(_ account: String) throws {
        try check(account)
        guard account == owner else { throw FamilyTransportError.familyEnded }
        stopped = true
        records = [:]
    }

    struct Client: FamilyTransport {
        let cloud: FakeICloud
        let account: String

        func fetchChanges(since token: Data?) async throws -> FamilyChanges { try await cloud.fetch(account, since: token) }
        func save(_ record: FamilyCloudRecord) async throws -> FamilyCloudRecord { try await cloud.save(account, record) }
        func delete(recordNamed name: String) async throws { try await cloud.delete(account, name) }
        func accountReference() async throws -> String { account }
        func participants() async throws -> [FamilyParticipant] { try await cloud.share(account) }
        func removeParticipants(_ accounts: Set<String>) async throws { try await cloud.takeOff(account, accounts) }
        func leave() async throws { try await cloud.leave(account) }
        func stop() async throws { try await cloud.stop(account) }
    }
}

/// One adult's phone: its copy of the family and its connection to the fake iCloud.
struct FakePhone {
    var replica: FamilyReplica
    let client: FakeICloud.Client

    @discardableResult
    mutating func sync(at date: Date = Date(timeIntervalSince1970: 1_800_000_000)) async -> FamilySyncReport {
        await FamilySync.run(&replica, over: client, now: date)
    }
}

extension FamilyReplica {
    /// These bytes as this phone would send them: signed by it, and sealed with the family's key.
    func planted(_ bytes: Data, named name: String, with key: FamilyKey? = nil) throws -> FamilyCloudRecord {
        let signed = try FamilySignedRecord(bytes, named: name, by: deviceKey(), deviceID: deviceID).encoded
        guard let key = key ?? currentKey else { throw FamilyCryptoError.badKey }
        return FamilyCloudRecord(name: name, type: .item, payload: try key.seal(signed, recordName: name, recordType: Self.itemType))
    }

    func planted(_ record: FamilyRecord, with key: FamilyKey? = nil) throws -> FamilyCloudRecord {
        try planted(record.encoded(), named: record.name, with: key)
    }
}
