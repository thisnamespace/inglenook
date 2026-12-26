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
        for id in policy.enabledConnectors {
            let manifest = ConnectorManifest.manifest(for: id)
            hosts.formUnion(manifest.hosts)
            if manifest.userSuppliedHost, id == .homeAssistant, let host = HostName.host(of: homeAssistantHost) {
                hosts.insert(host)
            }
        }
        for brain in brains { hosts.formUnion(brain.hosts) }
        allowedHosts = hosts
    }

    public func check(_ url: URL) throws {
        guard let host = url.host?.lowercased(), !host.isEmpty else { throw NetworkGuardError.noHost }
        guard allowedHosts.contains(host) else { throw NetworkGuardError.hostNotAllowed(host) }
    }
}

/// One line in the Sent log: what left the device, when, and why. Bodies are never stored. A line
/// is written as a send starts, then says how it ended (`SendOutcome`).
public struct EgressRecord: Codable, Sendable, Hashable, Identifiable {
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

    public init(id: UUID = UUID(), date: Date = Date(), host: String, purpose: String, sources: [ConnectorID], bytesSent: Int,
                outcome: SendOutcome = .answered, searches: [String]? = nil) {
        self.id = id
        self.date = date
        self.host = host
        self.purpose = purpose
        self.sources = sources
        self.bytesSent = bytesSent
        self.outcome = outcome
        self.searches = searches
    }

    enum CodingKeys: String, CodingKey { case id, date, host, purpose, sources, bytesSent, outcome, searches }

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
    }
}
