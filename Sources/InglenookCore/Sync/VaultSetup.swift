import Foundation

// What is in the setup one person's devices share, read from the vault and written back. Each setting has a name
// of its own, so a change to one never carries another with it. A name, a source or a level this version doesn't
// know is carried on to the others and never applied here.

/// The setup as this vault holds it.
public struct SetupValues: Sendable, Equatable {
    var values: [String: JSONValue]
}

/// What this device keeps about sharing its setup.
public struct SetupHere: Codable, Sendable, Equatable {
    /// "Share my AI keys between these devices". Part of the setup, so the same on each.
    public var shareKeys = true
    /// The setup not chosen when this device joined, for 7 days.
    public var aside: SetupAside?

    public init() {}
    public static let none = SetupHere()

    enum CodingKeys: String, CodingKey { case shareKeys, aside }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shareKeys = (try? c.decodeIfPresent(Bool.self, forKey: .shareKeys)) ?? true
        aside = try? c.decodeIfPresent(SetupAside.self, forKey: .aside)
    }
}

/// A setup set aside: kept in the vault, and never shown setting by setting. A key in it is never shown.
public struct SetupAside: Codable, Sendable, Equatable {
    public static let days = 7

    public var at: Date
    /// True when it is how this device was, false when it is how the others were.
    public var wasThisDevice: Bool
    var values: [String: JSONValue]
    /// A fingerprint of each AI key this device has taken from the others since, by the key's setting.
    var fromGroup: [String: Data] = [:]

    public var until: Date { at.addingTimeInterval(Double(Self.days) * 86_400) }
    public func isExpired(at now: Date) -> Bool { now >= until }

    public func goBackTitle(device: String) -> String {
        wasThisDevice ? "Go back to how this \(device) was" : "Go back to how your other devices were"
    }
}

/// Every field of the vault that isn't a section of its own (`OwnDeviceSection`) is in one of these, each with
/// its reason. A test fails when a new field is in none.
enum VaultSync {
    /// In the setup the devices share.
    static let shared: [Vault.CodingKeys: String] = [
        .policy: "Access to each source, its levels and learning switch, and what may run",
        .brain: "Which AI answers",
        .brainChoices: "Each feature's own AI",
        .brainModels: "The models that can be chosen",
        .brainKeys: "The person's own AI keys, sealed, while they are shared",
        .webSearch: "Web search's choices. Agreeing to it is done on each device",
        .sizing: "Choosing the model",
        .whatIUse: "What this person uses",
        .homeLayout: "Home's layout",
        .mornings: "How the morning ends",
        .mail: "The senders to look out for. The sign-in is done on each device"
    ]

    /// Done on each device by the person.
    static let byHand: [Vault.CodingKeys: String] = [
        .homeAssistantHost: "The home's address",
        .homeAssistantToken: "The home's token",
        .homeLink: "The link with the home"
    ]

    /// Stays on the device it is on.
    static let staysHere: [Vault.CodingKeys: String] = [
        .version: "The file's own format",
        .setupHere: "The set-aside setup is this device's. The one switch in it travels in the setup",
        .ledger: "The Sent log records what this device did",
        .ledgerClearedAt: "The Sent log's",
        .lastEncryptedCopyAt: "When this device saved a copy",
        .localConnectorEnabled: "A Mac's own switch",
        .briefing: "Outside the lock",
        .nudges: "Outside the lock",
        .nudgeHistory: "Outside the lock",
        .statementReminder: "A notification",
        .handledMailIDs: "Emails dealt with on this device",
        .emailWatch: "This device's own Email automation",
        .actionLog: "What ran on this device",
        .madeByAI: "What was looked over on this device",
        .suggestionSkips: "Not now, said on this device",
        .checkInTrials: "A change being tried on this device",
        .cloudConsents: "Each device asks before its first send to a cloud AI",
        .captureInboxKey: "Capture's key is this device's",
        .familyKey: "What this device spent on the family's key",
        .family: "Family state holds this device's key",
        .ownDevices: "Holds this device's key",
        .taskTimer: "A timer running here",
        .keptPlace: "Where you were",
        .keptThread: "A conversation",
        .conversations: "Conversations",
        .away: "What finished while you were away from this device",
        .moneyLock: "The money password is this device's",
        .moneyMonths: "Money kept by the month",
        .pictureKey: "Opens this device's picture files",
        .unusedPictures: "This device's files",
        .pictureSites: "Sites agreed to on this device",
        .companyLogos: "The key to this device's file",
        .unreadSections: "What this version couldn't read here",
        .dueMissing: "What this device has seen",
        .eventOwnersMissing: "What this device has seen",
        .seenHere: "What this device has seen",
        .hiddenCalendars: "Calendars by this device's identifiers",
        .daysThatMatter: "Names calendars by this device's identifiers",
        .visitors: "Kept on this device",
        .placeWords: "Words this device's web search held back",
        .movement: "Steps and standing on this device",
        .healthPlan: "Kept on this device",
        .foodLog: "Kept on this device",
        .homeHabits: "What is opened on this device",
        .stepsTogether: "Kept on this device",
        .firsts: "A child's firsts aren't setup, and don't travel this way",
        .stories: "Stories aren't setup, and don't travel this way",
        .house: "The house isn't setup, and doesn't travel this way",
        .nextWeek: "One answer, on this device",
        .ways: "Holds this device's National Rail key"
    ]
}

extension Vault {
    /// Sources that belong to this device alone: the group itself, family, this phone's watch and its link with the home.
    static let sourcesNotShared: Set<ConnectorID> = [.ownDevices, .family, .watch, .homeLink, .homeControl, .homeAbilities]

    static var sharedSources: [ConnectorID] { ConnectorID.allCases.filter { !sourcesNotShared.contains($0) } }

    private static func approvalTools(_ id: ConnectorID) -> [String] {
        let tools = ToolDescriptor.all.filter { $0.connector == id && $0.effect == .write }.map(\.id)
        return id == .gmail ? tools + [MailCleanUp.archiveTool] : tools
    }

    private static func encoded(_ value: some Encodable) -> JSONValue {
        JSONValue(data: try? JSONEncoder().encode(value)) ?? .null
    }

    private static func decoded<Value: Decodable>(_ type: Value.Type, _ value: JSONValue?) -> Value? {
        guard let data = value?.data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func text(_ value: JSONValue?) -> String? {
        if case .string(let text) = value { text } else { nil }
    }

    private static func flag(_ value: JSONValue?) -> Bool? {
        if case .bool(let flag) = value { flag } else { nil }
    }

    private static func whole(_ value: JSONValue?) -> Int? {
        if case .int(let number) = value { Int(number) } else { nil }
    }

    private static let ownKeyBrains = BrainKind.allCases.filter(\.needsAPIKey)

    public func setupValues() -> SetupValues {
        var out: [String: JSONValue] = [:]
        for id in Self.sharedSources {
            let grant = policy.grant(for: id), name = "source.\(id.rawValue)."
            out[name + "access"] = .string(grant.access.rawValue)
            out[name + "cloud"] = .string(grant.cloudVisibility.rawValue)
            out[name + "act"] = .bool(grant.cloudMayAct)
            for tool in Self.approvalTools(id) { out[name + "approval." + tool] = .string(grant.approval(for: tool).rawValue) }
        }
        for source in LearningSource.allCases { out["learning." + source.rawValue] = .string(policy.learning.mode(for: source).rawValue) }
        out["shortcuts"] = .array(policy.allowedShortcuts.map { .string($0) })
        out["brain"] = Self.encoded(brain)
        for feature in BrainFeature.allCases {
            out["feature." + feature.rawValue] = brainChoice(for: feature).map { Self.encoded($0) } ?? .null
        }
        for kind in BrainKind.allCases where !kind.runsOnAppleModels {
            let models = offeredModels(for: kind)
            out["models." + kind.rawValue] = models.isEmpty ? .null : .array(models.map { .string($0) })
        }
        for kind in BrainKind.allCases where kind.usesYourKey {
            out["size.on." + kind.rawValue] = .bool(sizing.isOn(kind))
            for size in ModelSize.allCases {
                out["size.own.\(kind.rawValue).\(size.rawValue)"] = sizing.own["\(kind.rawValue)/\(size.rawValue)"].map { JSONValue.string($0) } ?? .null
            }
        }
        out["web.kind"] = .string(webSearch.kind.rawValue)
        out["web.perQuestion"] = .int(Int64(webSearch.perQuestion))
        out["web.perDay"] = .int(Int64(webSearch.perDay))
        out["web.nearby"] = .string(webSearch.nearby.rawValue)
        out["web.nearbyFrom"] = .string(webSearch.nearbyFrom.rawValue)
        out["uses"] = Self.encoded(whatIUse)
        out["home"] = Self.encoded(homeLayout)
        out["keep"] = .string(app.keepConversations.rawValue)
        out["mornings"] = Self.encoded(mornings)
        out["mailSenders"] = Self.encoded(mail.senders)
        out[SetupBook.shareKeys] = .bool(setupHere.shareKeys)
        if setupHere.shareKeys {
            for kind in Self.ownKeyBrains { out[SetupBook.keyPrefix + kind.rawValue] = ownBrainKey(for: kind).map { JSONValue.string($0) } ?? .null }
        }
        return SetupValues(values: out)
    }

    /// Writes these settings into the vault. Nothing here asks iOS for anything: a source named in `needing`, or
    /// one with no sign-in or token here, stays off until the person switches it on.
    mutating func applySetup(_ values: [String: JSONValue], needing: Set<ConnectorID>) {
        if let share = Self.flag(values[SetupBook.shareKeys]) { setupHere.shareKeys = share }
        if let settings = Self.decoded(BrainSettings.self, values["brain"]) { brain = settings }
        for feature in BrainFeature.allCases {
            guard let value = values["feature." + feature.rawValue] else { continue }
            if value == .null {
                setBrain(nil, for: feature)
            } else if let choice = Self.decoded(BrainChoice.self, value) {
                setBrain(choice, for: feature)
            }
        }
        for kind in BrainKind.allCases where !kind.runsOnAppleModels {
            guard let value = values["models." + kind.rawValue] else { continue }
            setOfferedModels(Self.decoded([String].self, value) ?? [], for: kind)
        }
        for kind in BrainKind.allCases where kind.usesYourKey {
            if let on = Self.flag(values["size.on." + kind.rawValue]) { sizing.set(on, for: kind) }
            for size in ModelSize.allCases {
                if let value = values["size.own.\(kind.rawValue).\(size.rawValue)"] { sizing.setModel(Self.text(value), for: size, kind) }
            }
        }
        if setupHere.shareKeys {
            for kind in Self.ownKeyBrains {
                guard let value = values[SetupBook.keyPrefix + kind.rawValue] else { continue }
                let key = Self.text(value)
                if key != ownBrainKey(for: kind) { setBrainKey(key, for: kind) }
            }
        }
        if let kind = Self.text(values["web.kind"]).flatMap(BrainKind.init(rawValue:)), kind != webSearch.kind, WebSearch.supports(kind) {
            // Agreeing named a company, so another one is agreed to here first.
            webSearch.kind = kind
            webSearch.agreedAt = nil
        }
        if let number = Self.whole(values["web.perQuestion"]) { webSearch.perQuestion = min(max(number, 1), 10) }
        if let number = Self.whole(values["web.perDay"]) { webSearch.perDay = min(max(number, 1), 200) }
        if let level = Self.text(values["web.nearby"]).flatMap(SearchAreaLevel.init(rawValue:)) { webSearch.nearby = level }
        if let from = Self.text(values["web.nearbyFrom"]).flatMap(SearchAreaSource.init(rawValue:)) { webSearch.nearbyFrom = from }
        if let use = Self.decoded(WhatIUse.self, values["uses"]) { whatIUse = use }
        if let layout = Self.decoded(HomeLayout.self, values["home"]) { homeLayout = layout }
        if let keep = Self.text(values["keep"]).flatMap(ConversationKeep.init(rawValue:)), keep != app.keepConversations {
            app.keepConversations = keep
            if keep == .untilLock { keptThread = nil }
            conversations.purge(keep: keep, now: Date())
        }
        if let extras = Self.decoded(MorningExtras.self, values["mornings"]) { mornings = extras }
        if let senders = Self.decoded([MailSender].self, values["mailSenders"]), senders != mail.senders {
            var copy = MailAccount.none
            for sender in senders { try? copy.add(sender) }
            mail = mail.restoring(copy)
        }
        applyPolicy(values, needing: needing)
    }

    /// Whether this source can't be switched on here by itself.
    private func waitsForYou(_ id: ConnectorID, needing: Set<ConnectorID>) -> Bool {
        if needing.contains(id) { return true }
        switch id {
        case .gmail: return !mail.isSignedIn
        case .homeAssistant: return homeAssistantToken.isEmpty
        case .webSearch: return webSearch.agreedAt == nil
        default: return false
        }
    }

    private mutating func applyPolicy(_ values: [String: JSONValue], needing: Set<ConnectorID>) {
        for id in Self.sharedSources {
            let name = "source.\(id.rawValue).", now = policy.grant(for: id)
            var grant = now
            if let access = Self.text(values[name + "access"]).flatMap(AccessLevel.init(rawValue:)),
               !(now.access == .off && access > .off && waitsForYou(id, needing: needing)) {
                grant.access = access
            }
            if let cloud = Self.text(values[name + "cloud"]).flatMap(CloudVisibility.init(rawValue:)) { grant.cloudVisibility = cloud }
            if let act = Self.flag(values[name + "act"]) { grant.cloudMayAct = act }
            for tool in Self.approvalTools(id) {
                if let choice = Self.text(values[name + "approval." + tool]).flatMap(Approval.init(rawValue:)), choice != grant.approval(for: tool) {
                    grant.approvals[tool] = choice
                }
            }
            // "Ask each time" is what no entry means, so it isn't a change.
            let same = grant.access == now.access && grant.cloudVisibility == now.cloudVisibility && grant.cloudMayAct == now.cloudMayAct
                && Self.approvalTools(id).allSatisfy { grant.approval(for: $0) == now.approval(for: $0) }
            if !same { policy.set(grant, for: id) }
        }
        for source in LearningSource.allCases {
            if let mode = Self.text(values["learning." + source.rawValue]).flatMap(LearningMode.init(rawValue:)) {
                if mode != policy.learning.mode(for: source) { policy.learning.set(mode, for: source) }
            }
        }
        if let names = Self.decoded([String].self, values["shortcuts"]) { policy.setAllowedShortcuts(names) }
    }

    /// Sources on for the group that wait for the person on this device: "To finish on this iPad".
    public var setupToFinish: [ConnectorID] {
        guard let state = ownDevices, state.phase == .member, state.setup.stage == .settled else { return [] }
        return Self.sharedSources.filter { id in
            guard let level = Self.text(state.setup.book.entries["source.\(id.rawValue).access"]?.value).flatMap(AccessLevel.init(rawValue:)),
                  level > .off else { return false }
            if id == .webSearch, webSearch.agreedAt == nil { return true }
            return policy.grant(for: id).access == .off
        }
    }

    /// The grant to save when the person finishes one of `setupToFinish` here: the group's.
    public func setupGrant(for id: ConnectorID) -> Grant {
        var grant = policy.grant(for: id)
        let value = ownDevices?.setup.book.entries["source.\(id.rawValue).access"]?.value
        grant.access = Self.text(value).flatMap(AccessLevel.init(rawValue:)) ?? .read
        return grant
    }
}
