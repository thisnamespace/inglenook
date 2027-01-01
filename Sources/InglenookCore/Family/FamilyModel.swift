import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// What a family shares, as plain data (docs/plans/family.md, section 2). Each item is one record,
// sealed before it leaves the phone. Nothing here holds calendar, reminder, email or photo
// contents (rule 6): a chore is named by the reminder's external identifier, never its title.

public enum FamilyModelError: Error, Equatable, Sendable {
    case tooLarge(Int)
    case unsupportedVersion(Int)
    case unknownKind(String)
    case invalid(String)
}

/// A member's colour, by its system colour name. The app maps it to the matching SwiftUI colour.
public enum FamilyColour: String, Codable, Sendable, CaseIterable {
    case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown
}

/// One of a member's phones, iPads or Macs. Only the public half of its key is shared.
public struct FamilyDevice: Codable, Sendable, Hashable, Identifiable {
    /// A Curve25519 public key, raw.
    public static let publicKeyLength = 32
    public static let maxNameLength = 60

    public var id: UUID
    /// What the owner calls it, such as "Sam's iPhone".
    public var name: String
    public var publicKey: Data
    /// What its records are checked against (`FamilySignature.swift`).
    public var signingKey: Data?
    /// The iCloud account that wrote its join request, as iCloud told the phone that approved it, so
    /// the organiser's phone knows whom to take off the share. Opaque, sealed, and never shown.
    public var account: String?

    public init(id: UUID = UUID(), name: String, publicKey: Data, signingKey: Data? = nil, account: String? = nil) {
        self.id = id
        self.name = name
        self.publicKey = publicKey
        self.signingKey = signingKey
        self.account = account
    }

    func validate() throws {
        try FamilyLimits.text(name, max: Self.maxNameLength, what: "Device name")
        guard publicKey.count == Self.publicKeyLength else { throw FamilyModelError.invalid("Device key is not \(Self.publicKeyLength) bytes") }
        if let signingKey, signingKey.count != Self.publicKeyLength { throw FamilyModelError.invalid("Signing key is not \(Self.publicKeyLength) bytes") }
        if let account, account.count > FamilyMember.maxAccountReferenceLength { throw FamilyModelError.invalid("Account reference is too long") }
    }
}

/// Someone in the family: a name, a colour, adult or child, and an adult's devices. Never a
/// profile, an allergy, a health detail or an age: those stay on each phone.
public struct FamilyMember: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 40
    public static let maxDevices = 6

    public var id: UUID
    public var name: String
    public var colour: FamilyColour
    /// An adult uses Inglenook on their own phone. A child has no phone or account in Inglenook:
    /// an adult adds them once, and they are never sent an invite, a request or a safety code.
    public var role: FamilyRules.Role
    public var devices: [FamilyDevice]
    /// The organiser's own iCloud account, as their phone names it. The other adults' accounts are on
    /// their devices (`FamilyDevice.account`). Opaque, sealed with the rest of the record, and never shown.
    public var accountReference: String?

    public static let maxAccountReferenceLength = 200

    public init(id: UUID = UUID(), name: String, colour: FamilyColour, role: FamilyRules.Role = .adult,
                devices: [FamilyDevice] = [], accountReference: String? = nil) {
        self.id = id
        self.name = name
        self.colour = colour
        self.role = role
        self.devices = devices
        self.accountReference = accountReference
    }

    enum CodingKeys: String, CodingKey { case id, name, colour, role, devices, accountReference }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        colour = try c.decode(FamilyColour.self, forKey: .colour)
        role = try c.decodeIfPresent(FamilyRules.Role.self, forKey: .role) ?? .adult
        devices = try c.decodeIfPresent([FamilyDevice].self, forKey: .devices) ?? []
        accountReference = try c.decodeIfPresent(String.self, forKey: .accountReference)
    }

    public var isChild: Bool { role == .child }

    func validate() throws {
        try FamilyLimits.text(name, max: Self.maxNameLength, what: "Name")
        guard role == .adult || (devices.isEmpty && accountReference == nil) else {
            throw FamilyModelError.invalid("A child has no devices or account in the family")
        }
        if let accountReference, accountReference.count > Self.maxAccountReferenceLength {
            throw FamilyModelError.invalid("Account reference is too long")
        }
        guard devices.count <= Self.maxDevices else { throw FamilyModelError.invalid("More than \(Self.maxDevices) devices") }
        guard Set(devices.map(\.id)).count == devices.count else { throw FamilyModelError.invalid("A device is listed twice") }
        for device in devices { try device.validate() }
    }
}

/// A shared calendar or reminders list, and whose it is. Identifiers differ between phones, so the
/// tag names the collection by its title and account, and each phone confirms the match once.
public struct SharedPersonTag: Codable, Sendable, Hashable, Identifiable {
    public enum Collection: String, Codable, Sendable { case calendar, reminderList }
    public static let maxTitleLength = 100

    public var id: UUID
    public var memberID: UUID
    public var collection: Collection
    public var title: String
    /// The account the collection lives in, such as "iCloud".
    public var account: String

    public init(id: UUID = UUID(), memberID: UUID, collection: Collection, title: String, account: String) {
        self.id = id
        self.memberID = memberID
        self.collection = collection
        self.title = title
        self.account = account
    }

    /// True when a calendar or list on this phone has the same kind, title and account.
    /// Case, accents and spaces at either end are ignored.
    public func matches(_ local: LocalCollection) -> Bool {
        local.collection == collection
            && Self.folded(local.title) == Self.folded(title)
            && Self.folded(local.account) == Self.folded(account)
    }

    /// The calendars or lists on this phone that could be this tag, for the user to confirm.
    public func candidates(in locals: [LocalCollection]) -> [LocalCollection] {
        locals.filter(matches)
    }

    static func folded(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    func validate() throws {
        try FamilyLimits.text(title, max: Self.maxTitleLength, what: "Title")
        try FamilyLimits.text(account, max: Self.maxTitleLength, what: "Account")
    }
}

/// A calendar or reminders list as this phone sees it. Never shared: its identifier only means
/// something on this device.
public struct LocalCollection: Sendable, Hashable {
    public var identifier: String
    public var collection: SharedPersonTag.Collection
    public var title: String
    public var account: String

    public init(identifier: String, collection: SharedPersonTag.Collection, title: String, account: String) {
        self.identifier = identifier
        self.collection = collection
        self.title = title
        self.account = account
    }
}

/// Which shared tags this phone has confirmed, and the calendar or list each one is here.
/// Kept on this phone only.
public struct PersonTagConfirmations: Codable, Sendable, Hashable {
    public static let currentVersion = 1

    public var version: Int
    /// Shared tag id to this phone's calendar or list identifier.
    public private(set) var localIdentifiers: [UUID: String]

    public init() {
        version = Self.currentVersion
        localIdentifiers = [:]
    }

    /// Confirms a tag as one of this phone's calendars or lists. The user may pick one whose title
    /// differs, but never one of another kind.
    public mutating func confirm(_ tag: SharedPersonTag, as local: LocalCollection) throws {
        guard local.collection == tag.collection else {
            throw FamilyModelError.invalid("A calendar tag can't be confirmed as a list, or the other way round")
        }
        localIdentifiers[tag.id] = local.identifier
    }

    public mutating func forget(_ tagID: UUID) {
        localIdentifiers[tagID] = nil
    }

    /// The person tags these confirmations add, in the vault's form: local identifier to name.
    /// Tags for members no longer in the family are left out.
    public func personTags(tags: [SharedPersonTag], members: [FamilyMember]) -> [String: String] {
        let names = Dictionary(members.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var result: [String: String] = [:]
        for tag in tags {
            guard let identifier = localIdentifiers[tag.id], let name = names[tag.memberID] else { continue }
            result[identifier] = name
        }
        return result
    }
}

/// Who does a chore. Keyed on the reminder's external identifier, which is the same on every
/// phone, and never its title (rule 6). Apple's Reminders app can assign a reminder, but
/// EventKit can't read that, so Inglenook keeps its own.
public struct ChoreAssignment: Codable, Sendable, Hashable {
    public static let maxIdentifierLength = 256

    public var reminderExternalID: String
    public var memberID: UUID

    public init(reminderExternalID: String, memberID: UUID) {
        self.reminderExternalID = reminderExternalID
        self.memberID = memberID
    }

    func validate() throws {
        try FamilyLimits.text(reminderExternalID, max: Self.maxIdentifierLength, what: "Reminder identifier")
    }
}

/// A fact the user chose to share, such as "Ella's swimming kit goes in on Tuesdays".
/// Personal memory stays on the phone; only facts marked shared become one of these.
public struct SharedFact: Codable, Sendable, Hashable, Identifiable {
    public static let maxTextLength = 500

    public var id: UUID
    public var text: String
    public var sharedBy: UUID

    public init(id: UUID = UUID(), text: String, sharedBy: UUID) {
        self.id = id
        self.text = text
        self.sharedBy = sharedBy
    }

    func validate() throws {
        try FamilyLimits.text(text, max: Self.maxTextLength, what: "Fact")
    }
}

/// "Please add this": one parent asks another to add an event or reminder. It reaches the other
/// phone as a proposal and waits for their tap (rule 4).
public struct FamilyRequest: Codable, Sendable, Hashable, Identifiable {
    /// Only adding. A request can't delete, complete or send anything.
    public static let allowedTools: Set<String> = ["calendar.create", "reminders.create"]
    public static let maxArgumentLength = 500

    public var id: UUID
    public var from: UUID
    public var to: UUID
    /// The action asked for: one of `allowedTools`, with its arguments.
    public var tool: String
    public var arguments: [String: String]
    public var createdAt: Date
    /// Who it is for, when that isn't the person asked: such as a child's swimming lesson.
    public var forMember: UUID?

    public init(id: UUID = UUID(), from: UUID, to: UUID, tool: String, arguments: [String: String], createdAt: Date,
                forMember: UUID? = nil) {
        self.id = id
        self.from = from
        self.to = to
        self.tool = tool
        self.arguments = arguments
        self.createdAt = createdAt
        self.forMember = forMember
    }

    /// The proposal it becomes on the receiving phone, with the request's id.
    public var proposedAction: ProposedAction {
        ProposedAction(id: id, tool: tool, arguments: arguments)
    }

    func validate() throws {
        guard from != to else { throw FamilyModelError.invalid("A request must go to someone else") }
        guard Self.allowedTools.contains(tool), let descriptor = ToolDescriptor.descriptor(tool) else {
            throw FamilyModelError.invalid("A request can't ask for \(tool)")
        }
        for (key, value) in arguments {
            guard descriptor.arguments[key] != nil else { throw FamilyModelError.invalid("Unknown argument \(key)") }
            guard value.count <= Self.maxArgumentLength else { throw FamilyModelError.invalid("\(key) is too long") }
        }
    }
}

/// The answer to a "please add this" request, written only by the person it went to. Requests are
/// append-only, so the answer is its own record and the request is never changed.
public struct FamilyRequestAnswer: Codable, Sendable, Hashable {
    public var requestID: UUID
    public var state: FamilyRules.RequestState
    /// The member who answered: always the request's `to`.
    public var by: UUID

    public init(requestID: UUID, state: FamilyRules.RequestState, by: UUID) {
        self.requestID = requestID
        self.state = state
        self.by = by
    }

    func validate() throws {
        guard state != .pending else { throw FamilyModelError.invalid("An answer can't be waiting") }
    }
}

/// A child's star for a chore, on one day (Michael, 26 Dec 2026). The record is named after the
/// chore and the day, so a chore ticked on both phones is one record and earns one star. No title:
/// the reminder's external identifier, which is the same on every phone.
public struct SharedStarAward: Codable, Sendable, Hashable {
    public var childID: UUID
    public var choreExternalID: String
    /// "yyyy-MM-dd", as `StarBook.stamp` writes it.
    public var day: String
    public var stars: Int

    public init(childID: UUID, choreExternalID: String, day: String, stars: Int) {
        self.childID = childID
        self.choreExternalID = choreExternalID
        self.day = day
        self.stars = stars
    }

    func validate() throws {
        try FamilyLimits.text(choreExternalID, max: ChoreAssignment.maxIdentifierLength, what: "Reminder identifier")
        try FamilyLimits.day(day)
        guard (1...StarBook.maxStarsPerChore).contains(stars) else {
            throw FamilyModelError.invalid("Stars must be 1 to \(StarBook.maxStarsPerChore)")
        }
    }
}

/// A child's collection, if an adult switches sharing on for it: what they have and want. There is
/// no field for "Bought" or a price, so a present can't reach the family by accident.
public struct SharedCollection: Codable, Sendable, Hashable, Identifiable {
    public static let maxItems = 500
    public static let maxNameLength = 100

    public struct Item: Codable, Sendable, Hashable, Identifiable {
        public var id: UUID
        public var name: String
        /// The product code, as typed or scanned.
        public var code: String?
        public var state: CollectionItem.State

        public init(id: UUID, name: String, code: String? = nil, state: CollectionItem.State) {
            self.id = id
            self.name = name
            self.code = code
            self.state = state
        }
    }

    /// The collection's own id, the same on every phone.
    public var id: UUID
    public var childID: UUID
    public var name: String
    public var items: [Item]

    public init(id: UUID, childID: UUID, name: String, items: [Item]) {
        self.id = id
        self.childID = childID
        self.name = name
        self.items = items
    }

    /// The family's copy of a collection: names, codes and have or want, never "Bought".
    public init(_ collection: ItemCollection, childID: UUID) {
        let shared = collection.forSharing
        self.init(id: shared.id, childID: childID, name: shared.name,
                  items: shared.items.prefix(Self.maxItems).map {
                      Item(id: $0.id, name: $0.name, code: $0.code?.value, state: $0.state)
                  })
    }

    func validate() throws {
        try FamilyLimits.text(name, max: Self.maxNameLength, what: "Collection name")
        guard items.count <= Self.maxItems else { throw FamilyModelError.invalid("More than \(Self.maxItems) items") }
        guard Set(items.map(\.id)).count == items.count else { throw FamilyModelError.invalid("An item is listed twice") }
        for item in items { try FamilyLimits.text(item.name, max: CollectionItem.maxNameLength, what: "Item name") }
    }
}

/// Who an event is for, chosen because its calendar is no one's: the choice, never the event
/// (rule 6). Named by the event's external identifier, which is the same on every phone, and the
/// day for one day of a repeating event.
public struct SharedEventOwner: Codable, Sendable, Hashable {
    public var eventExternalID: String
    /// For one day of a repeating event, the day as `EventOccurrenceRef` writes it after the "#":
    /// "2027-01-14", or "2027-01-14T16:00:00Z" for a timed one. Nil for all of it.
    public var day: String?
    public var memberID: UUID

    public init(eventExternalID: String, day: String? = nil, memberID: UUID) {
        self.eventExternalID = eventExternalID
        self.day = day
        self.memberID = memberID
    }

    func validate() throws {
        try FamilyLimits.text(eventExternalID, max: ChoreAssignment.maxIdentifierLength, what: "Event identifier")
        if let day {
            guard (10...25).contains(day.count), EventOccurrenceRef(token: "x#" + day).day != nil else {
                throw FamilyModelError.invalid("Day is not a date")
            }
        }
    }
}

public enum FamilyItemKind: String, Codable, Sendable, CaseIterable {
    case member, personTag, chore, fact, request
    // Added 26 Dec 2026 with Michael's yes: the answer to a request, children's stars, a child's
    // collection and who an event is for.
    case answer, star, collection, eventOwner
    // Added 26 Dec 2026 with Michael's yes: shared meals and recipes, and who eats elsewhere.
    case recipe, meal, eatsElsewhere
    // Added 27 Dec 2026 with Michael's yes (question 89): the organiser's voice, as a recipe.
    case voicePick
    // Added 27 Dec 2026 with Michael's yes (question 88): a conversation's answered turns.
    case conversation
    // Added 29 Dec 2026 with Michael's yes: one of the family's settings, from a closed list (`FamilySettingKey`).
    case familySetting
    // Added 29 Dec 2026 with Michael's yes: a child's stickers, theme and path, and stickers drawn for the family.
    case stickers
    // Agreed by Michael, 28 Dec 2026 (health plan, H5): a family aim, and each day it was done.
    case aims
    // Agreed by Michael, 30 Dec 2026: a child's firsts, and questions to ask, between the parents.
    case firsts
    // Asked for by Michael, 30 Dec 2026: a child's story, between the parents, and one an adult shares themselves.
    case stories
    // Agreed by Michael, 26 and 30 Dec 2026: an AI key made for the family, and what each phone has spent on it.
    case aiKey
    // Asked for by Michael, 26 and 30 Dec 2026: a chat both adults write in (`SharedChat`).
    case chat
}

/// One shared item. Each is stored as its own record, so two phones editing different
/// items never conflict.
public enum FamilyItem: Sendable, Hashable {
    case member(FamilyMember)
    case personTag(SharedPersonTag)
    case chore(ChoreAssignment)
    case fact(SharedFact)
    case request(FamilyRequest)
    case answer(FamilyRequestAnswer)
    case star(SharedStarAward)
    case collection(SharedCollection)
    case eventOwner(SharedEventOwner)
    case recipe(SharedRecipe)
    case meal(SharedMeal)
    case eatsElsewhere(SharedEatsElsewhere)
    case voicePick(SharedVoicePick)
    case conversation(SharedConversation)
    case familySetting(SharedFamilySetting)
    case stickers(SharedStickers)
    case aims(SharedAims)
    case firsts(SharedFirsts)
    case stories(SharedStories)
    case aiKey(SharedAIKeyItem)
    case chat(SharedChat)

    public var kind: FamilyItemKind {
        switch self {
        case .member: .member
        case .personTag: .personTag
        case .chore: .chore
        case .fact: .fact
        case .request: .request
        case .answer: .answer
        case .star: .star
        case .collection: .collection
        case .eventOwner: .eventOwner
        case .recipe: .recipe
        case .meal: .meal
        case .eatsElsewhere: .eatsElsewhere
        case .voicePick: .voicePick
        case .conversation: .conversation
        case .familySetting: .familySetting
        case .stickers: .stickers
        case .aims: .aims
        case .firsts: .firsts
        case .stories: .stories
        case .aiKey: .aiKey
        case .chat: .chat
        }
    }

    static func hashed(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The record's name, the same on every phone. A chore's is a hash of the reminder's external
    /// identifier, so both parents assigning the same chore edit one record and Apple doesn't see it.
    public var recordName: String {
        switch self {
        case .member(let member): "member.\(member.id.uuidString)"
        case .personTag(let tag): "tag.\(tag.id.uuidString)"
        case .chore(let chore): "chore." + Self.hashed(chore.reminderExternalID)
        case .fact(let fact): "fact.\(fact.id.uuidString)"
        case .request(let request): "request.\(request.id.uuidString)"
        case .answer(let answer): "answer.\(answer.requestID.uuidString)"
        // The chore and the day, not the child or the phone: ticked on both phones, it is one star.
        case .star(let star): "star." + Self.hashed(star.choreExternalID + "|" + star.day)
        case .collection(let collection): "collection.\(collection.id.uuidString)"
        case .eventOwner(let owner): "owner." + Self.hashed(owner.eventExternalID + "|" + (owner.day ?? ""))
        case .recipe(let recipe): Self.recipeName(recipe.id)
        case .meal(let meal): Self.mealName(day: meal.day, slot: meal.slot)
        case .eatsElsewhere(let entry): Self.elsewhereName(entry.id)
        // One for each adult who shares one: sharing again changes it.
        case .voicePick(let pick): "voice.\(pick.from.uuidString)"
        case .conversation(let conversation): Self.conversationName(conversation.id)
        // One for each setting, so two adults changing it edit one record.
        case .familySetting(let setting): SharedFamilySetting.recordName(setting.key)
        case .stickers(let shared): shared.recordName
        case .aims(let shared): shared.recordName
        case .firsts(let shared): shared.recordName
        case .stories(let shared): shared.recordName
        case .aiKey(let shared): shared.recordName
        case .chat(let shared): shared.recordName
        }
    }

    // A taken-back meal, recipe or entry comes with only its name, so a phone finds its own copy by it.
    static func recipeName(_ id: UUID) -> String { "recipe.\(id.uuidString)" }
    /// The day and the slot, so both parents planning one dinner edit one record.
    static func mealName(day: String, slot: MealSlot) -> String { "meal." + hashed(SharedMeal.nameKey(day: day, slot: slot)) }
    static func elsewhereName(_ id: UUID) -> String { "elsewhere.\(id.uuidString)" }

    func validate() throws {
        switch self {
        case .member(let member): try member.validate()
        case .personTag(let tag): try tag.validate()
        case .chore(let chore): try chore.validate()
        case .fact(let fact): try fact.validate()
        case .request(let request): try request.validate()
        case .answer(let answer): try answer.validate()
        case .star(let star): try star.validate()
        case .collection(let collection): try collection.validate()
        case .eventOwner(let owner): try owner.validate()
        case .recipe(let recipe): try recipe.validate()
        case .meal(let meal): try meal.validate()
        case .eatsElsewhere(let entry): try entry.validate()
        case .voicePick(let pick): try pick.validate()
        case .conversation(let conversation): try conversation.validate()
        case .familySetting(let setting): try setting.validate()
        case .stickers(let shared): try shared.validate()
        case .aims(let shared): try shared.validate()
        case .firsts(let shared): try shared.validate()
        case .stories(let shared): try shared.validate()
        case .aiKey(let shared): try shared.validate()
        case .chat(let shared): try shared.validate()
        }
    }
}

/// An item with what the sync needs to settle conflicts: the higher counter wins, a tie goes
/// to the device id, and a delete beats an edit. This is the plain text that gets sealed.
public struct FamilyRecord: Sendable, Hashable {
    public static let currentVersion = 1
    /// Most records are a few hundred bytes, and a shared collection of 500 items about 50 KB.
    /// Anything over this is refused unread.
    public static let maxEncodedBytes = 64 * 1024

    /// Far more changes than anyone makes. A higher counter would leave no room for the next change.
    static let maxCounter = UInt64.max / 2

    /// The kind a taken-back item is sealed as.
    static let tombstoneKind = "gone"

    public var version: Int
    /// The record's name, the same on every phone (`FamilyItem.recordName`).
    public private(set) var name: String
    /// What is shared. Nil once it has been taken back: the record then holds only its name and stamp,
    /// so nothing of the item is kept or sent again.
    public private(set) var item: FamilyItem?
    public var counter: UInt64
    public var deviceID: UUID
    public private(set) var deleted: Bool
    /// The member who shared or last changed it, and when: "Shared by Sam, 14 January".
    public var author: UUID?
    public var at: Date?
    /// Set when this edit brings back an item deleted at this counter, so its writer had seen the
    /// delete. Without it, a delete beats an edit (`FamilyMerge`).
    public var revivedFrom: UInt64?

    public init(item: FamilyItem, counter: UInt64, deviceID: UUID, deleted: Bool = false,
                author: UUID? = nil, at: Date? = nil, revivedFrom: UInt64? = nil) {
        self.init(takenBack: item.recordName, counter: counter, deviceID: deviceID)
        guard !deleted else { return }
        self.item = item
        self.deleted = false
        self.author = author
        self.at = at
        self.revivedFrom = revivedFrom
    }

    /// The record that says an item has been taken back.
    init(takenBack name: String, counter: UInt64, deviceID: UUID) {
        version = Self.currentVersion
        self.name = name
        item = nil
        self.counter = counter
        self.deviceID = deviceID
        deleted = true
        author = nil
        at = nil
        revivedFrom = nil
    }

    /// What `FamilyMerge` compares.
    public var stamp: FamilyMerge.Stamp {
        FamilyMerge.Stamp(counter: counter, deviceID: deviceID, deleted: deleted, revivedFrom: revivedFrom)
    }

    /// The bytes to seal. Refuses an item that breaks a limit, so a bad one never leaves the phone.
    public func encoded() throws -> Data {
        let data: Data
        if let item {
            try item.validate()
            data = try Self.encoder.encode(Wire(self, item: item))
        } else {
            try FamilyLimits.text(name, max: Tombstone.maxNameLength, what: "Record name")
            data = try Self.encoder.encode(Tombstone(self))
        }
        guard data.count <= Self.maxEncodedBytes else { throw FamilyModelError.tooLarge(data.count) }
        return data
    }

    /// Reads bytes another phone sent. Oversized data, a newer version, an unknown kind or an
    /// item that breaks a limit is refused, never half read.
    public static func decode(_ data: Data) throws -> FamilyRecord {
        guard data.count <= maxEncodedBytes else { throw FamilyModelError.tooLarge(data.count) }
        let header: Header
        do { header = try decoder.decode(Header.self, from: data) } catch { throw FamilyModelError.invalid("Not a family record") }
        guard header.v == currentVersion else { throw FamilyModelError.unsupportedVersion(header.v) }
        if header.kind == tombstoneKind {
            guard let gone = try? decoder.decode(Tombstone.self, from: data) else { throw FamilyModelError.invalid("A taken-back record is malformed") }
            guard gone.counter <= maxCounter else { throw FamilyModelError.invalid("A taken-back record's stamp can't be right") }
            try FamilyLimits.text(gone.name, max: Tombstone.maxNameLength, what: "Record name")
            return FamilyRecord(takenBack: gone.name, counter: gone.counter, deviceID: gone.device)
        }
        guard let kind = FamilyItemKind(rawValue: header.kind) else { throw FamilyModelError.unknownKind(header.kind) }
        let record: FamilyRecord
        do { record = try decoder.decode(Wire.self, from: data).record(kind: kind) } catch {
            // A setting, a sticker or an aim's record this build doesn't have, or one in a newer form: from a newer version, so it is
            // held as it came, and never lost.
            if kind == .familySetting || kind == .stickers || kind == .aims || kind == .firsts || kind == .stories || kind == .aiKey || kind == .chat { throw FamilyModelError.unknownKind(header.kind) }
            throw FamilyModelError.invalid("A \(kind.rawValue) record is malformed")
        }
        guard record.counter <= maxCounter, record.revivedFrom.map({ $0 < record.counter }) ?? true else {
            throw FamilyModelError.invalid("A \(kind.rawValue) record's stamp can't be right")
        }
        try record.item?.validate()
        return record
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    private struct Header: Decodable {
        let v: Int
        let kind: String
    }

    /// All that is sealed once an item has been taken back.
    private struct Tombstone: Codable {
        /// CloudKit's own limit for a record's name.
        static let maxNameLength = 255

        let v: Int
        let kind: String
        let name: String
        let counter: UInt64
        let device: UUID

        init(_ record: FamilyRecord) {
            v = record.version
            kind = FamilyRecord.tombstoneKind
            name = record.name
            counter = record.counter
            device = record.deviceID
        }
    }

    private struct Wire: Codable {
        let v: Int
        let kind: String
        let counter: UInt64
        let device: UUID
        let deleted: Bool
        let member: FamilyMember?
        let personTag: SharedPersonTag?
        let chore: ChoreAssignment?
        let fact: SharedFact?
        let request: FamilyRequest?
        let answer: FamilyRequestAnswer?
        let star: SharedStarAward?
        let collection: SharedCollection?
        let eventOwner: SharedEventOwner?
        let recipe: SharedRecipe?
        let meal: SharedMeal?
        let eatsElsewhere: SharedEatsElsewhere?
        let voicePick: SharedVoicePick?
        let conversation: SharedConversation?
        let familySetting: SharedFamilySetting?
        let stickers: SharedStickers?
        let aims: SharedAims?
        let firsts: SharedFirsts?
        let stories: SharedStories?
        let aiKey: SharedAIKeyItem?
        let chat: SharedChat?
        let author: UUID?
        let at: Date?
        let revivedFrom: UInt64?

        init(_ record: FamilyRecord, item: FamilyItem) {
            v = record.version
            kind = item.kind.rawValue
            counter = record.counter
            device = record.deviceID
            deleted = record.deleted
            author = record.author
            at = record.at
            revivedFrom = record.revivedFrom
            if case .member(let value) = item { member = value } else { member = nil }
            if case .personTag(let value) = item { personTag = value } else { personTag = nil }
            if case .chore(let value) = item { chore = value } else { chore = nil }
            if case .fact(let value) = item { fact = value } else { fact = nil }
            if case .request(let value) = item { request = value } else { request = nil }
            if case .answer(let value) = item { answer = value } else { answer = nil }
            if case .star(let value) = item { star = value } else { star = nil }
            if case .collection(let value) = item { collection = value } else { collection = nil }
            if case .eventOwner(let value) = item { eventOwner = value } else { eventOwner = nil }
            if case .recipe(let value) = item { recipe = value } else { recipe = nil }
            if case .meal(let value) = item { meal = value } else { meal = nil }
            if case .eatsElsewhere(let value) = item { eatsElsewhere = value } else { eatsElsewhere = nil }
            if case .voicePick(let value) = item { voicePick = value } else { voicePick = nil }
            if case .conversation(let value) = item { conversation = value } else { conversation = nil }
            if case .familySetting(let value) = item { familySetting = value } else { familySetting = nil }
            if case .stickers(let value) = item { stickers = value } else { stickers = nil }
            if case .aims(let value) = item { aims = value } else { aims = nil }
            if case .firsts(let value) = item { firsts = value } else { firsts = nil }
            if case .stories(let value) = item { stories = value } else { stories = nil }
            if case .aiKey(let value) = item { aiKey = value } else { aiKey = nil }
            if case .chat(let value) = item { chat = value } else { chat = nil }
        }

        func record(kind: FamilyItemKind) throws -> FamilyRecord {
            let item: FamilyItem? = switch kind {
            case .member: member.map(FamilyItem.member)
            case .personTag: personTag.map(FamilyItem.personTag)
            case .chore: chore.map(FamilyItem.chore)
            case .fact: fact.map(FamilyItem.fact)
            case .request: request.map(FamilyItem.request)
            case .answer: answer.map(FamilyItem.answer)
            case .star: star.map(FamilyItem.star)
            case .collection: collection.map(FamilyItem.collection)
            case .eventOwner: eventOwner.map(FamilyItem.eventOwner)
            case .recipe: recipe.map(FamilyItem.recipe)
            case .meal: meal.map(FamilyItem.meal)
            case .eatsElsewhere: eatsElsewhere.map(FamilyItem.eatsElsewhere)
            case .voicePick: voicePick.map(FamilyItem.voicePick)
            case .conversation: conversation.map(FamilyItem.conversation)
            case .familySetting: familySetting.map(FamilyItem.familySetting)
            case .stickers: stickers.map(FamilyItem.stickers)
            case .aims: aims.map(FamilyItem.aims)
            case .firsts: firsts.map(FamilyItem.firsts)
            case .stories: stories.map(FamilyItem.stories)
            case .aiKey: aiKey.map(FamilyItem.aiKey)
            case .chat: chat.map(FamilyItem.chat)
            }
            guard let item else { throw FamilyModelError.invalid("No \(kind.rawValue) in the record") }
            return FamilyRecord(item: item, counter: counter, deviceID: device, deleted: deleted,
                                author: author, at: at, revivedFrom: revivedFrom)
        }
    }
}

enum FamilyLimits {
    static func text(_ value: String, max: Int, what: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw FamilyModelError.invalid("\(what) is empty") }
        guard value.count <= max else { throw FamilyModelError.invalid("\(what) is longer than \(max) characters") }
    }

    /// "yyyy-MM-dd", digits only.
    static func day(_ value: String) throws {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard value.count == 10, parts.map(\.count) == [4, 2, 2], parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }) else {
            throw FamilyModelError.invalid("Day is not yyyy-MM-dd")
        }
    }
}
