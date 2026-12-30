import Foundation

// What the vault keeps for Gmail (rule 6): the sign-in, the address it is for, and the senders the
// family said to look out for. All of it is listed in Settings, Connections, Gmail and in What
// Inglenook knows, to delete. Never a sender, a subject or a word of a message.

/// A sender to look for dates from, typed in by the user or offered after they added a date from one.
public struct MailSender: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    /// The domain they send from, such as "riverside-school.example.com".
    public var domain: String
    /// Offered after a date from them was added, and agreed to, rather than typed in.
    public var learned: Bool
    public var addedAt: Date

    public init(id: UUID = UUID(), name: String, domain: String, learned: Bool = false, addedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.domain = domain.lowercased()
        self.learned = learned
        self.addedAt = addedAt
    }

    public var known: KnownSender { KnownSender(name: name, domain: domain) }

    /// Where it came from, under its name in Settings.
    public var provenance: String {
        learned ? "Added after you added a date from an email" : "Added by you"
    }

    public enum Problem: Error, Equatable, Sendable {
        case noAddress
        /// Anyone can have an address there, so it can't stand for one sender.
        case sharedService(String)
        case alreadyThere

        public var message: String {
            switch self {
            case .noAddress: "Type their name and email address, such as Riverside School, office@riverside-school.example.com."
            case .sharedService(let domain): "Anyone can have an address at \(domain), so Inglenook can't tell who it is by that. Use a sender with an address of their own."
            case .alreadyThere: "That sender is already on the list."
            }
        }
    }

    /// Services where anyone can make an address. One there would make every stranger with an address
    /// at the same place a known sender.
    static let sharedServices: Set<String> = [
        "gmail.com", "googlemail.com", "outlook.com", "outlook.co.uk", "hotmail.com", "hotmail.co.uk", "live.com", "live.co.uk",
        "msn.com", "yahoo.com", "yahoo.co.uk", "ymail.com", "icloud.com", "me.com", "mac.com", "aol.com", "aol.co.uk",
        "proton.me", "protonmail.com", "pm.me", "gmx.com", "gmx.co.uk", "mail.com", "zoho.com", "fastmail.com", "btinternet.com",
        "sky.com", "talktalk.net", "virginmedia.com", "ntlworld.com", "blueyonder.co.uk", "tiscali.co.uk"
    ]

    public static func isShared(_ domain: String) -> Bool { sharedServices.contains(domain.lowercased()) }

    /// Reads "Riverside School, office@riverside-school.example.com", with the name or the address
    /// first, or a domain alone. Without a name, the domain is the name.
    public static func read(_ text: String, now: Date = Date()) throws -> MailSender {
        let pattern = "(?:[A-Za-z0-9._%+-]+@)?((?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\\.)+[A-Za-z]{2,})"
        let found = MailDates.matches(pattern, in: text)
        // An address beats a bare domain, in case the name has a dot in it.
        let match = found.first { MailDates.text($0, 0, text)?.contains("@") == true } ?? found.first
        guard let match, let whole = MailDates.text(match, 0, text), let domain = MailDates.text(match, 1, text)?.lowercased() else {
            throw Problem.noAddress
        }
        guard !isShared(domain) else { throw Problem.sharedService(domain) }
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:<>()\"-"))
        let name = text.replacingOccurrences(of: whole, with: " ").trimmingCharacters(in: edges)
        return MailSender(name: name.isEmpty ? domain : String(name.prefix(80)), domain: domain, addedAt: now)
    }
}

/// The Gmail sign-in and the senders to look out for. Empty until the user signs in.
public struct MailAccount: Codable, Sendable, Equatable {
    public static let maxSenders = 40

    /// Google's refresh token. It belongs to this device: an encrypted copy never carries it. The
    /// access token made from it is only ever in memory.
    public private(set) var refreshToken: String = ""
    /// The address signed in with, to say which account this is.
    public private(set) var address: String = ""
    /// The most Google agreed to, which may be less than was asked for.
    public private(set) var granted: AccessLevel = .off
    public private(set) var signedInAt: Date?
    /// Google said the sign-in no longer works, so the token was deleted and the user has to sign in again.
    public private(set) var endedByGoogle = false
    public private(set) var senders: [MailSender] = []

    public static let none = MailAccount()

    public init() {}

    enum CodingKeys: String, CodingKey { case refreshToken, address, granted, signedInAt, endedByGoogle, senders }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        refreshToken = (try? c.decodeIfPresent(String.self, forKey: .refreshToken)) ?? ""
        address = (try? c.decodeIfPresent(String.self, forKey: .address)) ?? ""
        granted = (try? c.decodeIfPresent(AccessLevel.self, forKey: .granted)) ?? .off
        signedInAt = try? c.decodeIfPresent(Date.self, forKey: .signedInAt)
        endedByGoogle = (try? c.decodeIfPresent(Bool.self, forKey: .endedByGoogle)) ?? false
        // One sender this build can't read is dropped, not the rest.
        senders = (try? c.decodeIfPresent([Lenient<MailSender>].self, forKey: .senders))?.compactMap(\.value) ?? []
    }

    public var isSignedIn: Bool { !refreshToken.isEmpty }
    public var knownSenders: [KnownSender] { senders.map(\.known) }

    /// After a sign-in. False when Google gave no token to keep, or no leave to read mail: then
    /// nothing changes.
    public mutating func signIn(_ tokens: GoogleTokens, at date: Date = Date()) -> Bool {
        guard let token = tokens.refreshToken, !token.isEmpty, tokens.grantedAccess > .off else { return false }
        refreshToken = token
        granted = tokens.grantedAccess
        signedInAt = date
        endedByGoogle = false
        return true
    }

    public mutating func setAddress(_ address: String) { self.address = address }

    /// Google sends a new refresh token now and then. The old one is replaced.
    public mutating func renewed(_ tokens: GoogleTokens) {
        if isSignedIn, let token = tokens.refreshToken, !token.isEmpty { refreshToken = token }
    }

    /// Signed out here: the token and the address go. The senders stay, as the user's own list.
    public mutating func signOut() {
        refreshToken = ""
        address = ""
        granted = .off
        signedInAt = nil
        endedByGoogle = false
    }

    /// Google ended it. The token is of no use, so it goes; the address stays, to sign in with again.
    public mutating func endedElsewhere() {
        refreshToken = ""
        granted = .off
        signedInAt = nil
        endedByGoogle = true
    }

    // MARK: Senders

    public mutating func add(_ sender: MailSender) throws {
        guard !senders.contains(where: { $0.domain == sender.domain }) else { throw MailSender.Problem.alreadyThere }
        guard !MailSender.isShared(sender.domain) else { throw MailSender.Problem.sharedService(sender.domain) }
        senders.append(sender)
        if senders.count > Self.maxSenders { senders.removeFirst(senders.count - Self.maxSenders) }
    }

    public mutating func removeSender(_ id: MailSender.ID) { senders.removeAll { $0.id == id } }

    /// The sender to offer after a date from them was added, or nil. Only while learning from email is
    /// on (rule 6), only a sender Gmail checked with nothing wrong found, and never one already there.
    public func senderToOffer(after suggestion: MailSuggestion, name: String?, learning: LearningMode) -> MailSender? {
        guard learning != .off, suggestion.provenance.senderCheck == .passed, suggestion.provenance.warnings.isEmpty else { return nil }
        let domain = SenderChecks.domain(of: suggestion.provenance.fromAddress)
        guard !domain.isEmpty, !MailSender.isShared(domain),
              !senders.contains(where: { SenderChecks.belongs(domain, to: $0.domain) }) else { return nil }
        let name = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return MailSender(name: name.isEmpty ? domain : String(name.prefix(80)), domain: domain, learned: true)
    }

    /// What an encrypted copy carries: the senders, never the sign-in.
    var forAnotherDevice: MailAccount {
        var copy = MailAccount.none
        copy.senders = senders
        return copy
    }

    /// This device's sign-in with a restored copy's senders.
    func restoring(_ copy: MailAccount) -> MailAccount {
        var next = self
        next.senders = copy.senders
        return next
    }
}

/// How Gmail stands, for its screens.
public enum MailState: Sendable, Equatable {
    /// This build has no Google client id, so nobody can sign in.
    case notSetUp
    case off
    /// On, with no sign-in that works: Google ended it, or it came in with an encrypted copy.
    case signInAgain
    case on

    /// The row in Settings, Connections, when it isn't simply the access level.
    public var rowValue: String? {
        switch self {
        case .notSetUp: "Not set up in this build"
        case .signInAgain: "Sign in again"
        case .off, .on: nil
        }
    }
}

extension Vault {
    public func mailState(client: GoogleClient?) -> MailState {
        guard client != nil else { return .notSetUp }
        guard policy.allows(.read, on: .gmail) else { return .off }
        return mail.isSignedIn ? .on : .signInAgain
    }

    /// What Inglenook may do in Gmail: the user's choice, and no more than Google agreed to.
    public var mailAccess: AccessLevel { min(policy.grant(for: .gmail).access, mail.granted) }

    /// For everything sent to Gmail. Only Google's hosts, and only while Gmail is on.
    public var mailGuard: NetworkGuard {
        NetworkGuard(allowing: policy.allows(.read, on: .gmail) ? Set(ConnectorManifest.manifest(for: .gmail).hosts) : [])
    }

    /// Signing out: the token and the ids of the emails dealt with go, and Gmail is off.
    public mutating func signOutOfMail() {
        mail.signOut()
        forgetHandledMail()
        policy.set(.off, for: .gmail)
    }
}

extension GoogleOAuth {
    /// While the user signs in, before Gmail is on: the sign-in page and the token, and no mail.
    /// Asked for only once they have chosen Read only or Read and write.
    public static func signInGuard(for access: AccessLevel) -> NetworkGuard {
        let pages: [URL] = [authoriseURL, tokenURL]
        return NetworkGuard(allowing: access > .off ? Set(pages.compactMap(\.host)) : [])
    }

    /// Signing out: only the address that revokes a token.
    public static var signOutGuard: NetworkGuard { NetworkGuard(allowing: Set([revokeURL.host].compactMap { $0 })) }

    /// True when Google's answer to a refresh means the sign-in is over: the user took it away in their
    /// Google account, changed their password, or left it unused for months.
    public static func signInIsOver(status: Int, message: String) -> Bool {
        (status == 400 || status == 401) && (message.contains("invalid_grant") || message.contains("invalid_client")
                                             || message.contains("unauthorized_client"))
    }
}

extension GoogleTokens {
    /// False from a minute before it runs out, so a request isn't sent with one about to.
    public func isFresh(at now: Date = Date()) -> Bool { expiresAt.timeIntervalSince(now) > 60 }
}

extension GoogleClient {
    /// The Info.plist key the build puts the client id under (project.yml).
    public static let infoKey = "InglenookGmailClientID"

    /// The client this build was made with, or nil when the setting is empty or isn't an iOS client id.
    public static func inBuild(_ setting: String?) -> GoogleClient? {
        let id = (setting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let ending = ".apps.googleusercontent.com"
        guard id.hasSuffix(ending), id.count > ending.count,
              id.dropLast(ending.count).allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        return GoogleClient(clientID: id)
    }
}

/// Why something with Gmail didn't work, in words for the screen.
public enum MailProblem: Error, Equatable, Sendable {
    case notSetUp
    case off
    case signedOutByGoogle
    case noPermission
    case lockedMeanwhile
    case cancelled
    case busy
    case refused(Int)
    case unreadable
    case noAnswer

    public var message: String {
        switch self {
        case .notSetUp: "Gmail is not set up in this build of Inglenook."
        case .off: "Gmail is off, so nothing was sent."
        case .signedOutByGoogle: "Google has ended the sign-in, so Inglenook deleted it. Sign in again to carry on."
        case .noPermission: "Google didn't give Inglenook leave to read your email. Sign in again, and tick the box beside Gmail on Google's page."
        case .lockedMeanwhile: "Inglenook locked before Google finished, so nothing was kept. Try again. If you have to open another app to sign in, choose a longer time for Lock when you leave first."
        case .cancelled: "Not signed in."
        case .busy: "Gmail asked Inglenook to slow down. Try again in a minute."
        case .refused(let status): "Gmail answered with an error (\(status))."
        case .unreadable: "Gmail sent something Inglenook couldn't read."
        case .noAnswer: "Gmail couldn't be reached. Check the connection and try again."
        }
    }

    /// The problem behind an error from a send, a sign-in or a reply.
    public init(_ error: Error) {
        if let known = error as? MailProblem { self = known; return }
        if error is NetworkGuardError { self = .off; return }
        if let refused = error as? BrainError {
            guard case .provider(let status, let message) = refused else { self = .unreadable; return }
            if GoogleOAuth.signInIsOver(status: status, message: message) || status == 401 { self = .signedOutByGoogle; return }
            self = status == 429 || (status == 403 && message.lowercased().contains("ratelimit")) ? .busy : .refused(status)
            return
        }
        if let sign = error as? GoogleOAuthError {
            switch sign {
            case .gmailIsOff: self = .off
            case .provider("access_denied"): self = .cancelled
            case .provider("invalid_grant"): self = .signedOutByGoogle
            case .provider, .unexpectedRedirect, .stateMismatch, .unreadableResponse: self = .unreadable
            }
            return
        }
        self = .noAnswer
    }
}
