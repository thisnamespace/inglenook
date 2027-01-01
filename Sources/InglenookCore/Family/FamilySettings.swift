import Foundation

// The family's settings (stage 3, switched off in this build; Michael's yes, 29 Dec 2026): a few
// settings any adult may set once for every adult's phone, each with who changed it and Undo.
//
// The list is closed. A record holds one `FamilySettingValue`, and there is no case for a token, a key,
// a grant, a lock, an AI choice, what shows outside the lock, money, health or gifts, so none can be
// put in one. Who is a child (`FamilyMember.role`) and who does each chore (`ChoreAssignment`) are the
// family's already, as records of their own.
//
// This file is what travels. `FamilySettingsHere.swift` is what a phone does with it.

/// One of the settings the family may share. A new one needs Michael's yes, a case here and one in
/// `FamilySettingValue`; a phone that doesn't know it yet holds it unread.
public enum FamilySettingKey: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Identifiable {
    case homeAddress, shops, cupboard, starChildren, rewards, choreStars, weekNames

    public var id: String { rawValue }

    /// How a phone takes it in.
    public enum Taking: Sendable, Equatable {
        /// Used here by itself, unless this phone has its own.
        case follows
        /// Shown here, and used only once the person says so.
        case offered
    }

    public var taking: Taking { self == .homeAddress ? .offered : .follows }

    public var title: String {
        switch self {
        case .homeAddress: "Home Assistant's address"
        case .shops: "Shops"
        case .cupboard: "In the cupboard"
        case .starChildren: "Who collects stars"
        case .rewards: "Rewards"
        case .choreStars: "Stars for each chore"
        case .weekNames: "Week names"
        }
    }
}

/// Home Assistant's address and nothing else: a host, its port, and https when it was typed. Anything
/// with a name, a password, a token or a page in it is refused, never trimmed to fit.
public struct SharedHomeAddress: Codable, Sendable, Hashable {
    public static let maxLength = 253

    public private(set) var address: String

    public init(typed: String) throws {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= Self.maxLength else { throw FamilyModelError.invalid("Not an address") }
        let whole = text.contains("://") ? text : "http://" + text
        guard let parts = URLComponents(string: whole), let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = HostName.hostAndPort(of: text) else { throw FamilyModelError.invalid("Not an address") }
        guard !text.contains("@"), parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              ["", "/"].contains(parts.path), !SharedFamilySetting.looksLikeASignIn(text) else {
            throw FamilyModelError.invalid("The address has more in it than an address")
        }
        guard HostName.problem(with: text) == nil else { throw FamilyModelError.invalid("Not an address on the family's own network") }
        address = (text.lowercased().hasPrefix("https://") ? "https://" : "") + host.lowercased()
    }

    func validate() throws {
        guard try SharedHomeAddress(typed: address) == self else { throw FamilyModelError.invalid("Not an address") }
    }
}

/// The shops the family uses, and which one each kind of thing comes from. Two kinds of rule stay on
/// each phone: an item moved by hand, and "cheapest", which decides what a price check sends.
public struct SharedShops: Codable, Sendable, Hashable {
    public struct Rule: Codable, Sendable, Hashable {
        public var subject: ShopRule.Subject
        public var value: String
        public var shop: ShopID

        public init(subject: ShopRule.Subject, value: String, shop: ShopID) {
            self.subject = subject
            self.value = value
            self.shop = shop
        }
    }

    public static let maxShops = 50
    static let maxNameLength = 60

    public var shops: [ShopID]
    public var rules: [Rule]

    public init(_ rules: ShopRules) {
        shops = rules.shops
        self.rules = rules.rules.filter { !Self.staysHere($0) }.compactMap { rule in
            rule.shops.first.map { Rule(subject: rule.subject, value: rule.value, shop: $0) }
        }
    }

    static func staysHere(_ rule: ShopRule) -> Bool { rule.subject == .item || rule.cheapest }

    /// These shops in place of a phone's, keeping the rules that are its own. Its own come last, where
    /// they win.
    func replacing(_ old: ShopRules) -> ShopRules {
        ShopRules(shops: shops, rules: rules.map { ShopRule(subject: $0.subject, value: $0.value, shops: [$0.shop]) }
            + old.rules.filter(Self.staysHere))
    }

    func validate() throws {
        guard shops.count <= Self.maxShops, Set(shops).count == shops.count, rules.count <= ShopRules.maxRules else {
            throw FamilyModelError.invalid("Too many shops or rules")
        }
        for shop in shops + rules.map(\.shop) { try FamilyLimits.text(shop.rawValue, max: Self.maxNameLength, what: "Shop") }
        for rule in rules {
            guard rule.subject != .item else { throw FamilyModelError.invalid("A rule for one item stays on its phone") }
            guard rule.value.count <= Self.maxNameLength else { throw FamilyModelError.invalid("A rule is too long") }
        }
    }
}

/// Whether chore stars are on, and which children collect them.
public struct SharedStarChildren: Codable, Sendable, Hashable {
    public var on: Bool
    public var children: [UUID]

    public init(on: Bool, children: [UUID]) {
        self.on = on
        self.children = children
    }
}

/// What stars can be traded for. Never what a child has earned or is saving for.
public struct SharedReward: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var stars: Int
    /// Whose it is, or nil for anyone who collects stars.
    public var childID: UUID?

    public init(id: String, name: String, stars: Int, childID: UUID? = nil) {
        self.id = id
        self.name = name
        self.stars = stars
        self.childID = childID
    }
}

/// A setting's value: one case for each `FamilySettingKey`, and nothing else can be said.
public enum FamilySettingValue: Sendable, Hashable {
    case homeAddress(SharedHomeAddress)
    case shops(SharedShops)
    /// Staples the family always keeps, which the meals never put on the shopping list.
    case cupboard([String])
    case starChildren(SharedStarChildren)
    case rewards([SharedReward])
    /// What a chore is worth, by the reminder's external identifier, never its title (rule 6). One
    /// that isn't listed is worth 1.
    case choreStars([String: Int])
    case weekNames(WeekCycle)

    public static let maxChores = 200
    static let maxStapleLength = 100

    public var key: FamilySettingKey {
        switch self {
        case .homeAddress: .homeAddress
        case .shops: .shops
        case .cupboard: .cupboard
        case .starChildren: .starChildren
        case .rewards: .rewards
        case .choreStars: .choreStars
        case .weekNames: .weekNames
        }
    }

    /// Every word someone typed.
    var texts: [String] {
        switch self {
        case .homeAddress(let address): [address.address]
        case .shops(let shops): shops.shops.map(\.name) + shops.rules.flatMap { [$0.value, $0.shop.name] }
        case .cupboard(let staples): staples
        case .starChildren: []
        case .rewards(let rewards): rewards.flatMap { [$0.id, $0.name] }
        // Identifiers are made by Reminders, not typed.
        case .choreStars: []
        case .weekNames(let cycle): cycle.names
        }
    }

    var children: Set<UUID> {
        switch self {
        case .starChildren(let stars): Set(stars.children)
        case .rewards(let rewards): Set(rewards.compactMap(\.childID))
        case .homeAddress, .shops, .cupboard, .choreStars, .weekNames: []
        }
    }

    /// Without anyone who has left the family since.
    func keeping(children: Set<UUID>) -> FamilySettingValue {
        switch self {
        case .starChildren(var stars):
            stars.children.removeAll { !children.contains($0) }
            return .starChildren(stars)
        case .rewards(let rewards):
            return .rewards(rewards.filter { $0.childID.map(children.contains) ?? true })
        case .homeAddress, .shops, .cupboard, .choreStars, .weekNames:
            return self
        }
    }

    func without(chores: Set<String>) -> FamilySettingValue {
        guard case .choreStars(let values) = self else { return self }
        return .choreStars(values.filter { !chores.contains($0.key) })
    }

    func validate() throws {
        switch self {
        case .homeAddress(let address): try address.validate()
        case .shops(let shops): try shops.validate()
        case .cupboard(let staples):
            guard staples.count <= MealBook.maxCupboardItems else { throw FamilyModelError.invalid("Too many staples") }
            for staple in staples { try FamilyLimits.text(staple, max: Self.maxStapleLength, what: "Staple") }
        case .starChildren(let stars):
            guard stars.children.count <= 30, Set(stars.children).count == stars.children.count else {
                throw FamilyModelError.invalid("A child is listed twice")
            }
        case .rewards(let rewards):
            guard rewards.count <= StarBook.maxRewards, Set(rewards.map(\.id)).count == rewards.count else {
                throw FamilyModelError.invalid("Too many rewards, or one listed twice")
            }
            for reward in rewards {
                try FamilyLimits.text(reward.id, max: 64, what: "Reward's id")
                try FamilyLimits.text(reward.name, max: StarGoal.maxNameLength, what: "Reward")
                guard (1...StarGoal.maxTarget).contains(reward.stars) else { throw FamilyModelError.invalid("A reward's stars are out of range") }
            }
        case .choreStars(let values):
            guard values.count <= Self.maxChores else { throw FamilyModelError.invalid("Too many chores") }
            for (chore, stars) in values {
                try FamilyLimits.text(chore, max: ChoreAssignment.maxIdentifierLength, what: "Reminder identifier")
                guard (1...StarBook.maxStarsPerChore).contains(stars) else { throw FamilyModelError.invalid("A chore's stars are out of range") }
            }
        // `WeekCycle` tidies itself as it is read.
        case .weekNames: break
        }
    }

    // MARK: On the wire

    fileprivate func encode<K>(into c: inout KeyedEncodingContainer<K>, forKey key: K) throws {
        switch self {
        case .homeAddress(let value): try c.encode(value, forKey: key)
        case .shops(let value): try c.encode(value, forKey: key)
        case .cupboard(let value): try c.encode(value, forKey: key)
        case .starChildren(let value): try c.encode(value, forKey: key)
        case .rewards(let value): try c.encode(value, forKey: key)
        case .choreStars(let value): try c.encode(value, forKey: key)
        case .weekNames(let value): try c.encode(value, forKey: key)
        }
    }

    fileprivate init<K>(_ setting: FamilySettingKey, from c: KeyedDecodingContainer<K>, forKey key: K) throws {
        switch setting {
        case .homeAddress: self = .homeAddress(try c.decode(SharedHomeAddress.self, forKey: key))
        case .shops: self = .shops(try c.decode(SharedShops.self, forKey: key))
        case .cupboard: self = .cupboard(try c.decode([String].self, forKey: key))
        case .starChildren: self = .starChildren(try c.decode(SharedStarChildren.self, forKey: key))
        case .rewards: self = .rewards(try c.decode([SharedReward].self, forKey: key))
        case .choreStars: self = .choreStars(try c.decode([String: Int].self, forKey: key))
        case .weekNames: self = .weekNames(try c.decode(WeekCycle.self, forKey: key))
        }
    }
}

/// One setting as the family shares it: what it is, and what it was before, for Undo on any adult's
/// phone. Who changed it and when are the record's (`FamilyRecord.author`).
public struct SharedFamilySetting: Codable, Sendable, Hashable {
    /// Raised when a value changes its form, so an older build holds it unread and never writes over it.
    public static let currentFormat = 1
    /// Room for the rest of the record under `FamilyRecord.maxEncodedBytes`.
    static let maxBytes = 56 * 1024

    public private(set) var value: FamilySettingValue
    public private(set) var previous: FamilySettingValue?
    public var key: FamilySettingKey { value.key }

    /// A value too long to go beside the one before it goes alone, and can't be undone.
    public init(_ value: FamilySettingValue, previous: FamilySettingValue? = nil) {
        self.value = value
        self.previous = previous?.key == value.key ? previous : nil
        if encodedSize > Self.maxBytes { self.previous = nil }
    }

    enum CodingKeys: String, CodingKey { case key, format, value, previous }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let key = try c.decode(FamilySettingKey.self, forKey: .key)
        guard try c.decode(Int.self, forKey: .format) == Self.currentFormat else {
            throw DecodingError.dataCorruptedError(forKey: .format, in: c, debugDescription: "A newer form")
        }
        value = try FamilySettingValue(key, from: c, forKey: .value)
        previous = c.contains(.previous) ? try FamilySettingValue(key, from: c, forKey: .previous) : nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(Self.currentFormat, forKey: .format)
        try value.encode(into: &c, forKey: .value)
        try previous?.encode(into: &c, forKey: .previous)
    }

    static func recordName(_ key: FamilySettingKey) -> String { "setting." + FamilyItem.hashed(key.rawValue) }

    private var encodedSize: Int { (try? JSONEncoder().encode(self).count) ?? .max }

    var everyChild: Set<UUID> { value.children }

    func names(anyOf chores: Set<String>) -> Bool { without(chores: chores) != self }

    func without(chores: Set<String>) -> SharedFamilySetting {
        SharedFamilySetting(value.without(chores: chores), previous: previous?.without(chores: chores))
    }

    var holdsASignIn: Bool { (value.texts + (previous?.texts ?? [])).contains(where: Self.looksLikeASignIn) }

    /// A long unbroken run of letters and digits together, as tokens and keys are and names of shops,
    /// staples and rewards aren't. A UUID's parts are shorter.
    static func looksLikeASignIn(_ text: String) -> Bool {
        text.split { !($0.isLetter || $0.isNumber) }.contains { run in
            run.count >= 24 && run.contains(where: \.isNumber) && run.contains(where: \.isLetter)
        }
    }

    func validate() throws {
        try value.validate()
        try previous?.validate()
        guard !holdsASignIn else { throw FamilyModelError.invalid("A sign-in is never shared") }
        let size = encodedSize
        guard size <= Self.maxBytes else { throw FamilyModelError.tooLarge(size) }
    }
}

/// A family setting as the screens show it.
public struct FamilySettingShown: Sendable, Equatable, Identifiable {
    public var setting: SharedFamilySetting
    /// "You", an adult's name, or "Someone who has left".
    public var changedBy: String
    public var at: Date?
    public var byMe: Bool
    /// The record's counter and the device that wrote it, so a later change is told from this one.
    var stamp: String

    public var key: FamilySettingKey { setting.key }
    public var id: FamilySettingKey { key }
}

extension FamilyReplica {
    /// The family's value for a setting, if an adult set one and this build can read it.
    public func familySetting(_ key: FamilySettingKey) -> FamilySettingShown? {
        guard phase == .member, let record = entries[SharedFamilySetting.recordName(key)]?.record, let author = record.author,
              case .familySetting(let setting)? = record.item, setting.key == key, !settingFromAChild(record) else { return nil }
        let name = author == memberID ? "You" : members.first { $0.id == author }?.name ?? "Someone who has left"
        return FamilySettingShown(setting: setting, changedBy: name, at: record.at, byMe: author == memberID,
                                  stamp: "\(record.counter)#\(record.deviceID.uuidString)")
    }

    /// Changed on a newer version, so this one can neither read nor change it.
    public func familySettingIsNewer(_ key: FamilySettingKey) -> Bool {
        newerVersion.contains(SharedFamilySetting.recordName(key))
    }

    /// Sets it for the family, after the user's tap. The value it replaces goes with it, for Undo.
    public mutating func setFamilySetting(_ value: FamilySettingValue, now: Date = Date()) throws {
        let old = familySetting(value.key)?.setting.value
        guard old != value else { return }
        try share(.familySetting(SharedFamilySetting(value, previous: old)), now: now)
    }

    /// Puts a setting back to what it was before the last change, whoever made it, or takes it back if it
    /// was the first. Undo again puts the change back.
    public mutating func undoFamilySetting(_ key: FamilySettingKey, now: Date = Date()) throws {
        guard me?.role == .adult else { throw FamilyReplicaError.refused(FamilySettingWords.adultsOnly) }
        guard let shown = familySetting(key) else { throw FamilyReplicaError.refused("There's nothing to undo.") }
        guard let previous = shown.setting.previous else {
            try unshare(.familySetting(shown.setting), now: now)
            return
        }
        let children = Set(children.map(\.id))
        try share(.familySetting(SharedFamilySetting(previous.keeping(children: children), previous: shown.setting.value)), now: now)
    }

    // MARK: A child never changes one

    func settingFromAChild(_ record: FamilyRecord) -> Bool {
        guard case .familySetting? = record.item, let author = record.author else { return false }
        return children.contains { $0.id == author }
    }

    /// A setting written in a child's name is never taken in: this phone's copy goes over it, still said
    /// to be by whoever set it. With no copy here, theirs is held unread.
    mutating func keepSetting(over incoming: FamilyRecord, record: FamilyCloudRecord) {
        guard let local = entries[incoming.name], let item = local.record.item, !settingFromAChild(local.record) else {
            held[incoming.name] = record
            return
        }
        let again = FamilyRecord(item: item, counter: max(local.record.counter, incoming.counter) + 1, deviceID: deviceID,
                                 author: local.record.author, at: local.record.at, revivedFrom: local.record.revivedFrom)
        entries[incoming.name] = Entry(record: again, serverTag: record.tag, pending: true, sealedEpoch: local.sealedEpoch)
    }
}

public enum FamilySettingWords {
    static let adultsOnly = "Only an adult can change the family's settings."
    public static let footer = "Any adult can set these for everyone, and anyone can undo it. Your own setting wins on your phone. Never shared: sign-ins, tokens and keys, what a source or an AI may see or do, Face ID, what shows on the Lock Screen, money, health, gifts and anything marked Only me."
    static let connected = "This phone already uses a Home Assistant. Disconnect it in Everyday, Shopping list, Add by voice before using another address."
    static func notMatched(_ name: String) -> String { "\(name) isn't matched to a child in the family on this phone. Do that in Family first, then share this." }
}
