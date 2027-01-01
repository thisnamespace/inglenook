import Foundation

public enum NetworkGuardError: Error, Equatable, Sendable {
    case hostNotAllowed(String)
    case noHost
}

/// The only door to the network. Every request the app makes goes through `check`,
/// and a host is allowed only while a switched-on connector or the chosen brain declares it.
public struct NetworkGuard: Sendable, Equatable {
    public let allowedHosts: Set<String>

    public init(policy: AccessPolicy, brain: BrainSettings, homeAssistantHost: String = "") {
        self.init(policy: policy, brains: [brain], homeAssistantHost: homeAssistantHost)
    }

    /// With a brain for each feature, each brain in use declares its hosts.
    public init(policy: AccessPolicy, brains: [BrainSettings], homeAssistantHost: String = "") {
        var hosts = Set<String>()
        // Web search has its own guard, for the one company it was agreed to (`Vault.webSearchGuard`):
        // its row names all three brains' hosts, and switching it on must not open the other two.
        // So has a food photo (`Vault.foodPhotoGuard`), so switching it on opens Claude's host to nothing else,
        // and a photo of the fridge (`Vault.fridgePhotoGuard`).
        // Company logos names a couple of hundred sites, each opened only for its own logo (`Vault.companyLogosGuard`).
        // Logos for other places has two: one for Claude, and one for each site allowed (`PlaceLogos.swift`).
        // A picture attached to a question has its own too (`Vault.askPicturesGuard`).
        // So have painted pictures (`Vault.storyPicturesGuard`).
        // News headlines opens the BBC's feed for its own one look-up (`Vault.newsGuard`).
        let guardedAlone: Set<ConnectorID> = [.webSearch, .foodPhotos, .fridgePhotos, .askPictures, .companyLogos, .placeLogos, .news, .storyPictures]
        for id in policy.enabledConnectors where !guardedAlone.contains(id) {
            let manifest = ConnectorManifest.manifest(for: id)
            hosts.formUnion(manifest.hosts)
            if manifest.userSuppliedHost, id == .homeAssistant, let host = HostName.host(of: homeAssistantHost) {
                hosts.insert(host)
            }
        }
        for brain in brains { hosts.formUnion(brain.hosts) }
        allowedHosts = hosts
    }

    /// A guard for one job, such as a web search, allowing only these hosts.
    public init(allowing hosts: Set<String>) {
        allowedHosts = hosts
    }

    public func check(_ url: URL) throws {
        guard let host = url.host?.lowercased(), !host.isEmpty else { throw NetworkGuardError.noHost }
        guard allowedHosts.contains(host) else { throw NetworkGuardError.hostNotAllowed(host) }
    }
}

/// One line in the Sent log: what left the device, when, and why. Bodies are never stored, with
/// two exceptions, both in the vault only, cleared by Clear and dropped by themselves after 30 days
/// (rule 6). A brain's own web search keeps each search as the provider ran it (`searches`). Ask's
/// web search keeps the exact text it sent, after the shield cleaned it, and the kinds of detail
/// taken out, so you can check it (Michael's decision of 25 Dec 2026). A line is written as a send
/// starts, then says how it ended (`SendOutcome`).
public struct EgressRecord: Codable, Sendable, Hashable, Identifiable {
    public static let sentTextDays = 30

    public var id: UUID
    public var date: Date
    public var host: String
    public var purpose: String
    public var sources: [ConnectorID]
    public var bytesSent: Int
    public var outcome: SendOutcome
    /// For a send that searches the web: each search as the provider ran it, word for word. Kept
    /// for `SendLog.searchTextDays`, then dropped, leaving the line.
    public var searches: [String]?
    /// Web search only: exactly what was searched for.
    public var sentText: String?
    /// Web search only: what the shield took out.
    public var removed: [ShieldDetail]?
    /// For a line that stands for a day's sends of one kind, not one send: `date` is then the last of them.
    public var tallies: [SendTally]?

    public init(id: UUID = UUID(), date: Date = Date(), host: String, purpose: String, sources: [ConnectorID], bytesSent: Int,
                outcome: SendOutcome = .answered, searches: [String]? = nil,
                sentText: String? = nil, removed: [ShieldDetail]? = nil) {
        self.id = id
        self.date = date
        self.host = host
        self.purpose = purpose
        self.sources = sources
        self.bytesSent = bytesSent
        self.outcome = outcome
        self.searches = searches
        self.sentText = sentText
        self.removed = removed
    }

    enum CodingKeys: String, CodingKey { case id, date, host, purpose, sources, bytesSent, outcome, searches, sentText, removed, tallies }

    /// A line written before sends had an outcome was written once the answer came, so it was answered.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        host = try c.decode(String.self, forKey: .host)
        purpose = try c.decode(String.self, forKey: .purpose)
        sources = (try? c.decodeIfPresent([Lenient<ConnectorID>].self, forKey: .sources))?.compactMap(\.value) ?? []
        bytesSent = try c.decodeIfPresent(Int.self, forKey: .bytesSent) ?? 0
        outcome = (try? c.decodeIfPresent(SendOutcome.self, forKey: .outcome)) ?? .answered
        searches = try? c.decodeIfPresent([String].self, forKey: .searches)
        sentText = try? c.decodeIfPresent(String.self, forKey: .sentText)
        // A kind from a newer build is dropped, not the line.
        removed = (try? c.decodeIfPresent([Lenient<ShieldDetail>].self, forKey: .removed))?.compactMap(\.value)
        tallies = try? c.decodeIfPresent([SendTally].self, forKey: .tallies)
    }

    /// True once the kept text is too old to keep.
    public func sentTextExpired(at now: Date) -> Bool {
        sentText != nil && now.timeIntervalSince(date) > Double(Self.sentTextDays) * 86_400
    }
}
