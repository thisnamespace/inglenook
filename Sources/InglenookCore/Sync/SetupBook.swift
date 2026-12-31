import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// The setup one person's devices share (Michael's yes, 31 Dec 2026): each setting with when it was last changed
// and on which device. The newest change of each setting wins, so every device ends with the same setup whatever
// order the changes arrive in. It travels as one record in the private "Devices" zone, sealed with the key only
// the approved devices hold. What is in it is `Vault.setupValues()`.

/// One setting, as last changed.
struct SetupEntry: Codable, Sendable, Equatable {
    var value: JSONValue
    /// Milliseconds since 1970. 0 and 1 are a device's starting setup, which any real change beats.
    var at: Int64
    var device: UUID

    /// Whether this is the change to keep. The same answer whichever of the two is asked.
    func beats(_ other: SetupEntry) -> Bool {
        if at != other.at { return at > other.at }
        if device != other.device { return device.uuidString > other.device.uuidString }
        return value.text > other.value.text
    }
}

extension JSONValue {
    /// The same contents as the same words, for comparing and for a fingerprint.
    var text: String { data.map { String(decoding: $0, as: UTF8.self) } ?? "" }
}

/// Every setting the group has, and when each of its devices was last used.
struct SetupBook: Codable, Sendable, Equatable {
    static let keyPrefix = "key."
    static let shareKeys = "shareKeys"

    var entries: [String: SetupEntry] = [:]
    /// Each device's last use, in milliseconds, by its id.
    var seen: [String: Int64] = [:]

    var latest: Int64 { entries.values.map(\.at).max() ?? 0 }

    mutating func merge(_ other: SetupBook) {
        for (name, entry) in other.entries {
            if let mine = entries[name], !entry.beats(mine) { continue }
            entries[name] = entry
        }
        seen.merge(other.seen) { max($0, $1) }
        prune()
    }

    /// With sharing AI keys off, no key is carried at all.
    mutating func prune() {
        guard entries[Self.shareKeys]?.value == .bool(false) else { return }
        entries = entries.filter { !$0.key.hasPrefix(Self.keyPrefix) }
    }

    var digest: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return Data(SHA256.hash(data: (try? encoder.encode(self)) ?? Data()))
    }
}

/// What is sealed into the zone's "setup" record.
struct SetupRecord: Codable, Sendable {
    static let name = "setup"
    static let currentVersion = 1

    var version = SetupRecord.currentVersion
    /// The device that wrote this copy, which must be an approved one.
    var from: UUID
    var book: SetupBook
}

/// Where one device stands with the group's setup. Kept in `OwnDeviceState`.
struct SetupState: Codable, Sendable, Equatable {
    enum Stage: String, Codable, Sendable {
        /// Joining: nothing here is changed or sent until the group's setup has been seen.
        case waiting
        /// Both this device and the group were set up: the person chooses which to keep.
        case choosing
        /// The same setup as the group.
        case settled
    }

    var stage = Stage.waiting
    var book = SetupBook()
    /// What this device held when each setting was last noted or taken in.
    var mine: [String: JSONValue] = [:]
    var serverTag: String?
    /// The book as the zone was last known to hold it, and the key's epoch then.
    var sentDigest: Data?
    var sentEpoch: UInt32?
    /// Taking the group's setup for the first time, which isn't announced as a change.
    var arriving = false

    static func milliseconds(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }

    /// A starting setup: each setting not in the book yet, or held more weakly.
    private mutating func seed(_ name: String, _ value: JSONValue, fresh: [String: JSONValue], by device: UUID) {
        // A key nobody has is nothing to say, so it can never take another device's away.
        if name.hasPrefix(SetupBook.keyPrefix), value == .null { return }
        let entry = SetupEntry(value: value, at: value == fresh[name] ? 0 : 1, device: device)
        if let held = book.entries[name], !entry.beats(held) { return }
        book.entries[name] = entry
    }

    private mutating func stamp(_ name: String, _ value: JSONValue, by device: UUID, now: Date) {
        let after = (book.entries[name]?.at ?? 0) + 1
        book.entries[name] = SetupEntry(value: value, at: max(Self.milliseconds(now), after), device: device)
    }

    /// The settings this device has changed away from how a new install has them, that the group holds otherwise.
    func conflicts(_ local: [String: JSONValue], fresh: [String: JSONValue]) -> [String] {
        local.keys.filter { name in
            guard let theirs = book.entries[name]?.value, let value = local[name] else { return false }
            if name.hasPrefix(SetupBook.keyPrefix), value == .null { return false }
            return value != fresh[name] && value != theirs
        }.sorted()
    }

    /// Notes what was changed here since it was last noted. A device still joining decides first whether
    /// there is anything to ask.
    mutating func note(_ local: [String: JSONValue], fresh: [String: JSONValue], by device: UUID, now: Date) {
        switch stage {
        case .choosing:
            return
        case .waiting:
            if !book.entries.isEmpty {
                guard conflicts(local, fresh: fresh).isEmpty else {
                    stage = .choosing
                    return
                }
                arriving = true
            }
            stage = .settled
            fallthrough
        case .settled:
            // Keys no longer shared are forgotten here, not deleted anywhere.
            for name in mine.keys where name.hasPrefix(SetupBook.keyPrefix) && local[name] == nil { mine[name] = nil }
            for (name, value) in local {
                if let held = mine[name] {
                    guard held != value else { continue }
                    stamp(name, value, by: device, now: now)
                } else {
                    seed(name, value, fresh: fresh, by: device)
                }
                mine[name] = value
            }
            book.prune()
            let time = Self.milliseconds(now)
            if time - (book.seen[device.uuidString] ?? 0) > 86_400_000 { book.seen[device.uuidString] = time }
        }
    }

    /// Settles which setup is kept. Returns the one not kept.
    mutating func choose(keepMine: Bool, local: [String: JSONValue], by device: UUID, now: Date) -> [String: JSONValue] {
        let theirs = book.entries.filter { local[$0.key] != nil }.mapValues(\.value)
        let newest = max(Self.milliseconds(now), book.latest + 1)
        for (name, value) in local {
            mine[name] = value
            let isKey = name.hasPrefix(SetupBook.keyPrefix)
            if isKey, value == .null { continue }
            let held = book.entries[name]?.value
            // A key only one side has is kept and shared, whichever setup is chosen.
            let onlyMine = isKey && (held == nil || held == .null)
            if (keepMine && held != value) || onlyMine {
                book.entries[name] = SetupEntry(value: value, at: newest, device: device)
            } else if held == nil {
                book.entries[name] = SetupEntry(value: value, at: 1, device: device)
            }
        }
        book.prune()
        book.seen[device.uuidString] = Self.milliseconds(now)
        stage = .settled
        arriving = true
        return keepMine ? theirs : local
    }

    /// The settings the book holds that this device hasn't taken in.
    func incoming(_ local: [String: JSONValue]) -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for (name, entry) in book.entries where local[name] != nil && mine[name] != entry.value {
            // Never takes a key away from a device that hasn't yet held it in common.
            if name.hasPrefix(SetupBook.keyPrefix), entry.value == .null, mine[name] == nil { continue }
            out[name] = entry.value
        }
        return out
    }

    /// Whether the zone doesn't hold this book, under this key.
    func needsSend(epoch: UInt32?) -> Bool {
        stage == .settled && !book.entries.isEmpty && epoch != nil && (sentEpoch != epoch || sentDigest != book.digest)
    }
}
