import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// The link between this phone and the family's own Home Assistant (29 Dec 2026). The home shows the
// family's week on a screen; this phone sends it the calendars, meals, chores and shopping its owner
// chose, and hears back what was ticked off there. Everything goes straight to the home the person
// linked, at its address on the home network or a second one for their own Tailscale, sealed to the
// home's key and signed with this phone's (`HomeLinkSeal`). It needs no Home Assistant sign-in. An adult's
// phone may also control what the home lets it (`HomeThings`), which has a switch of its own.
//
// Plain code. No brain sees any of it, on the device or off it.

public enum HomeLink {
    /// False until the home's half is built and both agree the messages. Hidden while it is: no row in
    /// Settings or Connections, and nothing sent. Before it is true, the three sources' rows in README.md must
    /// lose "planned".
    public static let inThisBuild = false

    /// Set only in a Debug build, from the launch argument `-InglenookHomeLink YES`, for the tests and
    /// for trying it against a real home. A Release build never reads the argument.
    nonisolated(unsafe) public static var debugOverride = false

    public static var isShown: Bool { inThisBuild || debugOverride }

    /// The version of the messages. A home that speaks another says so, and nothing more is sent.
    public static let version = 1

    /// The most a message holds, before sealing and as it is sent.
    public static let maxPlain = 256 * 1024
    public static let maxBody = 384 * 1024
    /// The longest one message and its answer may take.
    public static let longest: TimeInterval = 30

    /// How long after a home couldn't be reached before Inglenook tries again by itself.
    public static let quietFor: TimeInterval = 5 * 60
    /// With nothing new, the home still hears once in this long, so it knows its list is current.
    public static let sayHelloAfter: TimeInterval = 12 * 60 * 60

    // MARK: The address

    /// The home's address as it is kept, such as "http://192.168.1.20:8123", or nil when it isn't one
    /// Inglenook may send to: only a private network address, a Tailscale one (100.64.0.0/10) or a name
    /// ending .local, over http or https, with nothing after the port.
    public static func address(_ text: String) -> String? {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              let host = parts.host?.lowercased(), isAtHome(host) else { return nil }
        guard let port = parts.port else { return "\(scheme)://\(host)" }
        return (1...65_535).contains(port) ? "\(scheme)://\(host):\(port)" : nil
    }

    /// The second address a home may give, for its Tailscale: the same checks, and only 100.64.0.0/10. A name can't
    /// stand in for it, since it can't be told where one leads.
    public static func awayAddress(_ text: String) -> String? {
        guard let address = address(text), let host = HostName.host(of: address) else { return nil }
        // Already known to be plain numbers unless it is a name, and "100.64.0.1.local" is one.
        let parts = host.split(separator: ".").map { Int($0) }
        guard parts.count == 4, let first = parts[0], let second = parts[1], first == 100, (64...127).contains(second),
              !host.hasSuffix(".local") else { return nil }
        return address
    }

    /// True for a host on the family's own network. A short name, a ts.net name and an IPv6 address
    /// aren't taken, and neither is this phone itself.
    static func isAtHome(_ host: String) -> Bool {
        if host.hasSuffix(".local") {
            let labels = host.dropLast(".local".count).split(separator: ".", omittingEmptySubsequences: false)
            return labels.allSatisfy { label in
                !label.isEmpty && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        // Written plainly: "010.0.0.1" is another address to some systems, and one on the internet.
        let numbers = parts.compactMap { part -> Int? in
            guard let number = Int(part), (0...255).contains(number), String(number) == String(part) else { return nil }
            return number
        }
        guard parts.count == 4, numbers.count == 4 else { return false }
        switch (numbers[0], numbers[1]) {
        case (10, _), (192, 168), (169, 254), (172, 16...31), (100, 64...127): return true
        default: return false
        }
    }

    /// The hosts a send to this home may reach: its address, and its second one if it gave one. None when it isn't an
    /// address at home.
    public static func networkGuard(for address: String, away: String? = nil) -> NetworkGuard {
        let homes = [self.address(address), away.flatMap(awayAddress)]
        return NetworkGuard(allowing: Set(homes.compactMap { $0.flatMap { HostName.host(of: $0) } }))
    }

    /// The request that carries a sealed message to the home. It holds no name of the family's outside the box.
    public static func request(_ envelope: HomeLinkEnvelope, to address: String) throws -> URLRequest {
        guard let home = self.address(address), let url = URL(string: home + envelope.kind.path) else { throw HomeLinkError.notAtHome }
        let body = try json().encode(envelope)
        guard body.count <= maxBody else { throw HomeLinkError.tooBig }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    static func json() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    // MARK: Times

    /// "2026-12-30T08:10:00Z": UTC, in whole seconds.
    static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: second(date))
    }

    static func date(_ stamp: String) -> Date? {
        guard stamp.count == 20, stamp.hasSuffix("Z") else { return nil }
        return ISO8601DateFormatter().date(from: stamp)
    }

    static func second(_ date: Date) -> Date { Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)) }

    // MARK: When it doesn't answer

    /// True when no connection was made at all, as away from home. Nothing left the phone, so the Sent
    /// log keeps no line for it.
    public static func neverLeft(_ error: Error) -> Bool {
        let ns = error as NSError
        let unreached = [NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed, NSURLErrorNotConnectedToInternet]
        return ns.domain == NSURLErrorDomain && unreached.contains(ns.code)
    }
}

public enum HomeLinkError: Error, Equatable, Sendable {
    /// The address isn't on the family's own network.
    case notAtHome
    case tooBig
    case badKey
    /// The wrong key, a changed byte, or a signature that isn't the other side's.
    case cannotOpen
    /// It answers another message than the one just sent.
    case notTheAnswer
    /// The home has this message, and its answer was lost on the way (`HomeLinkTries`).
    case mayHaveArrived
    /// Held back here, since the home has been asked a lot in the last minute (`HomePace`). Nothing was sent.
    case tooMany
    case unreadable
}

/// Why the home refused a message. It comes unsealed, so anyone on the network could have written it:
/// it changes what Inglenook says and whether it tries again, and never deletes anything.
public struct HomeLinkRefusal: Error, Equatable, Sendable {
    public enum Code: String, Sendable, CaseIterable {
        case codeEnded = "code_ended"
        case notLinked = "not_linked"
        case counter
        case clock
        case tooBig = "too_big"
        case version
        case badMessage = "bad_message"
        case slowDown = "slow_down"
        case outside
        /// It isn't something this phone may control.
        case notAllowed = "not_allowed"
    }

    public var code: Code
    /// The highest counter the home has seen from this phone, with `counter`.
    public var last: Int?

    public init(code: Code, last: Int? = nil) {
        self.code = code
        self.last = last
    }

    private struct Body: Decodable {
        var error: String
        var last: Int?
    }

    /// Reads the home's refusal from what `GuardedHTTP` threw. Nil for anything else, such as another
    /// device at that address on someone else's network.
    public static func read(_ error: Error) -> HomeLinkRefusal? {
        guard let refused = error as? BrainError, case .provider(_, let message) = refused,
              let body = try? JSONDecoder().decode(Body.self, from: Data(message.utf8)),
              let code = Code(rawValue: body.error) else { return nil }
        return HomeLinkRefusal(code: code, last: body.last)
    }

    /// What Inglenook says, in Settings, Home only.
    public var message: String {
        switch code {
        case .codeEnded: "That code has been used or has run out. Show a new one in Home Assistant. If you've only just made this code, choose No in Home Assistant."
        case .notLinked: "Your home says this phone isn't linked any more. Nothing is being sent. Unlink it here, then link it again if you want to."
        case .clock: "The time on this phone and the time on your home don't agree. Set both to update by themselves."
        case .version: "Your home needs a different version of Inglenook. Update Inglenook here and in Home Assistant."
        case .outside: "Your home only answers phones on your own network or your Tailscale."
        case .notAllowed: "Your home doesn't let this phone do that."
        case .counter, .tooBig, .badMessage, .slowDown: "Your home couldn't use the last message. Inglenook tries again by itself."
        }
    }
}

// MARK: The code the home shows

/// What the home's QR code holds: where it is, its keys and a code that works once.
public struct HomeLinkOffer: Sendable, Equatable {
    public var name: String
    public var address: String
    /// The home's Tailscale address, when its code gives one.
    public var away: String?
    public var home: HomeLinkPublicKeys
    public var code: String
    public var until: Date

    public enum Problem: Error, Equatable, Sendable {
        case notACode, newer, notAtHome, ended

        public var message: String {
            switch self {
            case .notACode: "That isn't a code from your home. In Home Assistant, choose Link a phone, then scan or paste what it shows."
            case .newer: "That code needs a newer Inglenook. Update Inglenook, then try again."
            case .notAtHome: "That code gives an address outside your own network, so Inglenook won't use it."
            case .ended: "That code has run out. Show a new one in Home Assistant."
            }
        }
    }

    static let maxCharacters = 1_000

    private struct Head: Decodable {
        var inglenook: String
        var v: Int
    }

    private struct Body: Decodable {
        var name: String
        var address: String
        var away: String?
        var seal: String
        var sign: String
        var code: String
        var until: String
    }

    /// Reads a scanned or pasted code. Fields it doesn't know are ignored.
    public static func read(_ text: String, now: Date = Date()) throws -> HomeLinkOffer {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = Data(text.utf8)
        guard text.count <= maxCharacters, let head = try? JSONDecoder().decode(Head.self, from: data),
              head.inglenook == "home-link" else { throw Problem.notACode }
        guard head.v == HomeLink.version else { throw Problem.newer }
        guard let body = try? JSONDecoder().decode(Body.self, from: data), let until = HomeLink.date(body.until),
              let seal = HomeLinkSeal.data(body.seal), let sign = HomeLinkSeal.data(body.sign),
              let keys = try? HomeLinkPublicKeys(seal: seal, sign: sign),
              (16...128).contains(body.code.count), HomeLinkSeal.data(body.code) != nil else { throw Problem.notACode }
        guard let address = HomeLink.address(body.address) else { throw Problem.notAtHome }
        // One that isn't the home's Tailscale spoils the code: nobody is asked to say yes to half of it.
        let away = try body.away.map { text -> String in
            guard let away = HomeLink.awayAddress(text) else { throw Problem.notAtHome }
            return away
        }
        guard until > now else { throw Problem.ended }
        let name = HomeLinkText.line(body.name, most: 60)
        return HomeLinkOffer(name: name.isEmpty ? "Home" : name, address: address, away: away == address ? nil : away, home: keys, code: body.code, until: until)
    }
}

enum HomeLinkText {
    /// One line, cut to a length in characters and in bytes.
    static func line(_ text: String, most: Int = 120) -> String {
        var line = String(MealText.oneLine(text).prefix(most))
        while line.utf8.count > most * 4 { line.removeLast() }
        return line.trimmingCharacters(in: .whitespaces)
    }

    /// One line of at most so many characters, as the home counts them, cut between words.
    static func words(_ text: String, most: Int) -> String {
        var line = Self.line(text)
        while line.unicodeScalars.count > most {
            guard let space = line.lastIndex(of: " ") else { return Self.line(String(String.UnicodeScalarView(line.unicodeScalars.prefix(most)))) }
            line = String(line[..<space])
        }
        return line
    }
}
