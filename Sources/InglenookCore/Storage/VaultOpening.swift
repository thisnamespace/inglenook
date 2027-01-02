#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

// What happens to the sealed files as Inglenook opens (the audit of 28 Dec 2026). The rule is that what
// the family entered is never written over or deleted because one version couldn't read it. Everything
// here works on bytes in memory, so each case is tested; `VaultStore` only reads and writes the files.

/// Any JSON, kept as it is, so what this version can't read can be told apart and put back later.
enum JSONValue: Codable, Hashable, Sendable {
    case null, bool(Bool), int(Int64), double(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        // The commonest first: each wrong guess costs, and this runs over the whole vault at an unlock.
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(String.self) { self = .string(value) }
        else if let value = try? c.decode([String: JSONValue].self) { self = .object(value) }
        else if let value = try? c.decode([JSONValue].self) { self = .array(value) }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode(Int64.self) { self = .int(value) }
        else { self = .double(try c.decode(Double.self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .int(let value): try c.encode(value)
        case .double(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }

    var fields: [String: JSONValue]? { if case .object(let fields) = self { fields } else { nil } }

    /// True for a list or an object with nothing in it, and for null.
    var isEmpty: Bool {
        switch self {
        case .null: true
        case .array(let items): items.isEmpty
        case .object(let fields): fields.values.allSatisfy(\.isEmpty)
        default: false
        }
    }
}

/// What a version of Inglenook couldn't read of a vault it opened. Sections are read leniently, so that a
/// setting from a newer version doesn't lock the family out: this notices when that lost something.
enum VaultLoss {
    /// The parts that hold what the family entered, each with its name on screen.
    static let sections: [String: String] = [
        "profiles": "People", "memory": "What Inglenook knows", "checkIns": "Check-ins", "skills": "Skills", "stars": "Stars", "stickers": "Stickers", "aims": "Family aims",
        "meals": "Meals", "outings": "Days out", "gifts": "Gift ideas", "wishes": "Wish lists", "visitors": "People who visit", "collections": "Collections",
        "due": "Bills and renewals", "conversations": "Past conversations", "family": "Family", "ownDevices": "Your devices",
        "moneyMonths": "Monthly totals and budgets", "mail": "Gmail", "homeLink": "Your home",
        "house": "The house",
        "firsts": "Firsts and questions", "stories": "Memories", "nextWeek": "One question a week",
        "deletedEvents": "Recently deleted events",
        "deletedThings": "Recently deleted",
        "storyFriends": "Bedtime stories",
        "workouts": "Home workouts",
        "daysThatMatter": "Days that matter", "books": "My books", "ways": "How we get there",
        "emailWatch": "Emails that matter", "mornings": "Headlines and podcasts",
        "costs": "AI cost limits", "sizing": "Choosing the model", "placeWords": "Words that are places", "whatIUse": "What you use",
        "nextThings": "New things on Home"
    ]

    /// The sections with something in the file that isn't in the vault as it was read.
    static func lost(from file: JSONValue, read: JSONValue) -> [String] {
        guard let before = file.fields, let after = read.fields else { return [] }
        return sections.keys.filter { key in
            before[key].map { isLost($0, in: after[key] ?? .null) } ?? false
        }.sorted()
    }

    /// A list that got shorter, or a list or an object with something in it that has gone. A single value
    /// that changed is a default taking its place, or an older name for it, and isn't counted.
    private static func isLost(_ before: JSONValue, in after: JSONValue) -> Bool {
        switch (before, after) {
        case (.array(let old), .array(let new)):
            if new.count < old.count { return true }
            // In order, so each is compared with itself. A list kept as a set can change order, and holds
            // plain values, which are never counted.
            return zip(old, new).contains { isLost($0, in: $1) }
        case (.object(let old), .object(let new)):
            return old.contains { key, value in isLost(value, in: new[key] ?? .null) }
        case (.array, _), (.object, _):
            return !before.isEmpty
        default:
            return false
        }
    }

    /// What was put aside, added to what there is now. Nothing entered since is changed: something with an
    /// identifier is added where it is missing, and a section or list that is empty is filled.
    static func adding(_ kept: JSONValue, to now: JSONValue) -> JSONValue {
        if now.isEmpty { return kept }
        switch (kept, now) {
        case (.object(let old), .object(let new)):
            return .object(new.merging(old) { current, before in adding(before, to: current) })
        case (.array(let old), .array(let new)):
            let ids = Set(new.compactMap { $0.fields?["id"] })
            let missing = old.filter { item in
                guard let id = item.fields?["id"] else { return false }
                return !ids.contains(id)
            }
            return .array(new + missing)
        default:
            return now
        }
    }
}

/// Decides what a vault's files give when they are opened with a key, and what may be written after.
public enum VaultOpening {
    /// The sealed bytes there are, each nil when there is none.
    public struct Files: Sendable {
        /// The vault.
        public var current: Data?
        /// The vault as it was the last time it opened whole.
        public var previous: Data?
        /// A copy put aside because a version couldn't read all of it.
        public var setAside: Data?
        /// Sealed as Inglenook locked, when it couldn't be written to the disk. Held in memory only.
        public var unwritten: Data?

        public init(current: Data?, previous: Data? = nil, setAside: Data? = nil, unwritten: Data? = nil) {
            self.current = current
            self.previous = previous
            self.setAside = setAside
            self.unwritten = unwritten
        }
    }

    public struct Opened: Sendable {
        public var vault: Vault
        /// Put these bytes aside before anything is saved: this version couldn't read all of them.
        public var putAside: Data?
        /// Keep these bytes as the previous vault: they opened whole.
        public var keepAsPrevious: Data?
        /// What was put aside is all back, so its file can go.
        public var dropSetAside = false
        /// The vault must be saved now: it isn't what is on the disk.
        public var needsSaving = false
        /// The vault was damaged, and the one before it was opened.
        public var usedPrevious = false
    }

    /// - Throws: `VaultError.unreadable` when a newer version could open it, `.cannotOpen` when nothing can.
    public static func open(_ files: Files, key: Data) throws -> Opened {
        if let unwritten = files.unwritten, let read = try? VaultCrypto.read(unwritten, key: key) {
            return Opened(vault: read.vault, needsSaving: true)
        }
        guard let current = files.current else { return Opened(vault: .fresh) }
        let read: VaultCrypto.Read
        do {
            read = try VaultCrypto.read(current, key: key)
        } catch VaultError.cannotOpen {
            // Damaged, or sealed with another key. The one before opens only if the key is right.
            guard let previous = files.previous, let before = try? VaultCrypto.read(previous, key: key), before.lost.isEmpty else {
                throw VaultError.cannotOpen
            }
            return Opened(vault: before.vault, putAside: files.setAside == nil ? current : nil, needsSaving: true, usedPrevious: true)
        }
        var opened = Opened(vault: read.vault)
        if !read.lost.isEmpty {
            opened.vault.unreadSections = Array(Set(opened.vault.unreadSections + read.lost)).sorted()
            // The first one put aside holds the most, so a later one never takes its place.
            if files.setAside == nil { opened.putAside = current }
            return opened
        }
        opened.keepAsPrevious = current
        if !opened.vault.unreadSections.isEmpty, let setAside = files.setAside, let kept = try? VaultCrypto.read(setAside, key: key),
           Set(kept.lost).isDisjoint(with: opened.vault.unreadSections), let whole = bringBack(kept, into: opened.vault) {
            opened.vault = whole
            opened.dropSetAside = true
            opened.needsSaving = true
        }
        return opened
    }

    /// The vault with the sections it couldn't read before filled from the copy put aside. Nil unless all
    /// of it reads.
    private static func bringBack(_ kept: VaultCrypto.Read, into vault: Vault) -> Vault? {
        guard case .object(var now)? = try? JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(vault)),
              let before = kept.file.fields else { return nil }
        for section in vault.unreadSections {
            guard let old = before[section] else { continue }
            // With no people to read, Inglenook made an empty "Me": the real ones take its place.
            let onlyPlaceholder = section == "profiles" && vault.profiles.people.allSatisfy(ProfileBook.isUntouchedPlaceholder)
            now[section] = onlyPlaceholder ? old : VaultLoss.adding(old, to: now[section] ?? .null)
        }
        now["unreadSections"] = .array([])
        guard let data = try? JSONEncoder().encode(JSONValue.object(now)), let read = try? VaultCrypto.read(plain: data),
              read.lost.isEmpty else { return nil }
        return read.vault
    }
}
