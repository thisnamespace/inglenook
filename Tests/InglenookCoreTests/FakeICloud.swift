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
    private var offline: Set<String> = []
    private(set) var stopped = false

    init(owner: String) {
        self.owner = owner
    }

    nonisolated func client(_ account: String) -> Client { Client(cloud: self, account: account) }

    /// The other adult taps the invite link and iOS accepts the share.
    func accept(_ account: String) { participants.insert(account) }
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
        guard !stopped, account == owner || participants.contains(account) else { throw FamilyTransportError.familyEnded }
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
        if let existing = records[record.name], existing.record.tag != record.tag {
            throw FamilyTransportError.serverRecordChanged(existing.record)
        }
        sequence += 1
        var saved = record
        saved.tag = "tag-\(sequence)"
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

    func removeParticipant(_ account: String, _ reference: String) throws {
        try check(account)
        guard account == owner else { throw FamilyTransportError.familyEnded }
        participants.remove(reference)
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
        func removeParticipant(_ accountReference: String) async throws { try await cloud.removeParticipant(account, accountReference) }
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
