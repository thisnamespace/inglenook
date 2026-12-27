import Foundation
@testable import InglenookCore

/// A fake of one person's private "Devices" zone: one Apple Account, several devices, change tags,
/// change tokens, a device that goes offline and an account that signs out. Each device talks to it
/// through its own `Client`. Only own-device record types are kept apart from anything planted.
actor FakePrivateZone {
    struct Stored {
        var record: FamilyCloudRecord
        var sequence: Int
    }

    let account: String
    private(set) var records: [String: Stored] = [:]
    private var deletedAt: [String: Int] = [:]
    private var sequence = 0
    private var offline: Set<String> = []
    private(set) var signedOut = false
    private(set) var deletedZone = false

    init(account: String) {
        self.account = account
    }

    nonisolated func client(device: String) -> Client { Client(zone: self, device: device) }

    func setOffline(_ device: String, _ value: Bool) {
        if value { offline.insert(device) } else { offline.remove(device) }
    }

    func signOut(_ value: Bool) { signedOut = value }

    /// The zone deleted from another device, or from iCloud settings.
    func deleteZone() {
        deletedZone = true
        records = [:]
    }

    /// Writes a record behind every device's back.
    func plant(_ record: FamilyCloudRecord) {
        sequence += 1
        var stored = record
        stored.tag = "tag-\(sequence)"
        records[record.name] = Stored(record: stored, sequence: sequence)
    }

    var payloads: [Data] { records.values.map(\.record.payload) }

    private func check(_ device: String) throws {
        guard !deletedZone else { throw FamilyTransportError.familyEnded }
        guard !signedOut, !offline.contains(device) else { throw FamilyTransportError.offline }
    }

    func fetch(_ device: String, since token: Data?) throws -> FamilyChanges {
        try check(device)
        let after = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        let changed = records.values.filter { $0.sequence > after }.sorted { $0.sequence < $1.sequence }.map(\.record)
        let gone = deletedAt.filter { $0.value > after }.map(\.key)
        return FamilyChanges(records: changed, deletions: gone, token: Data(String(sequence).utf8))
    }

    func save(_ device: String, _ record: FamilyCloudRecord) throws -> FamilyCloudRecord {
        try check(device)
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

    func delete(_ device: String, _ name: String) throws {
        try check(device)
        sequence += 1
        records[name] = nil
        deletedAt[name] = sequence
    }

    struct Client: SealedZoneTransport {
        let zone: FakePrivateZone
        let device: String

        func fetchChanges(since token: Data?) async throws -> FamilyChanges { try await zone.fetch(device, since: token) }
        func save(_ record: FamilyCloudRecord) async throws -> FamilyCloudRecord { try await zone.save(device, record) }
        func delete(recordNamed name: String) async throws { try await zone.delete(device, name) }
        func accountReference() async throws -> String { zone.account }
    }
}
