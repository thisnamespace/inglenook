import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Company logos, each from its company's own site (Michael, 30 Dec 2026: a source with no key). Asking for the logo of a
// place someone paid says where they spend, so that is never what is asked. The whole of a fixed list is (`KnownPlaces`),
// the same places in the same order for every family, whatever they have bought and whether or not a statement was ever
// read. What is kept is sealed in a file of its own, and says nothing about them either.
//
// A site's own icon, because it is put there to be fetched and shown small: Apple's Safari Web Content Guide gives the
// file its name, and Google asks for one to put beside a result. Nobody in between learns that the list was asked for.
// `LogoHunt` says what is asked of one site. A site that fails, or doesn't want to be asked, keeps its tile.

public enum CompanyLogos {
    /// The most a run asks, so it takes a few minutes and no more.
    public static let most = 240
    /// Pixels: enough for the largest mark on any screen.
    public static let side = 128
    /// How many sites are asked at once.
    public static let atOnce = 4
    /// Seconds between one request to a site and the next.
    public static let pause = 1.0
    /// A run is kept as it goes, this many at a time.
    public static let batch = 20
    /// So many sites in a row with no answer at all, and it is the connection and not them.
    static let givesUpAfter = 8

    /// Where a run went, for its one line in the Sent log. A line for each site would push out every other.
    public static func sentTo(asking count: Int) -> String { "\(count) companies' own sites" }

    /// "Company logos, the whole list of 238". Every site is named on the switch's own screen, which this says.
    public static func purpose(asking count: Int) -> String {
        (count == KnownPlaces.all.count ? "Company logos, the whole list of \(count)" : "Company logos, the last \(count) of the list")
            + ". Each site is named in Settings, Connections, Company logos"
    }

    /// "Got 212 of 238".
    public static func got(_ count: Int) -> String { "Got \(count) of \(KnownPlaces.all.count)" }

    /// Whose logos to ask for next, in the list's own order: all of them, or those the last run didn't reach. It is
    /// given nothing but which sites have answered, so nothing of the family's can change it.
    public static func toAsk(_ book: LogoBook) -> [String] {
        KnownPlaces.all.map(\.domain).filter { !book.answered.contains($0) }
    }

    /// Whether an address is on this company's own site: "www.tesco.com" and "assets.tesco.com" for "tesco.com", over
    /// https, and nobody else's.
    static func isOwn(_ url: URL, of domain: String) -> Bool {
        guard let safe = ShopAddress.safe(url.absoluteString) else { return false }
        return ShopAddress.site(of: safe) == domain
    }

    // MARK: What went wrong

    public enum Trouble: Sendable, Equatable {
        /// The device has no connection it may use.
        case offline
        /// The site doesn't want to be asked, so it is left alone.
        case leftAlone
        /// Nothing there, or it leads to another site. The next place on the same site may still have one.
        case notThere
        /// No answer from that name.
        case noAnswer
        case timedOut
        /// Switched off, locked or stopped: nothing more goes.
        case stopped
    }

    /// The answer led to another site, or round and round.
    public struct LedAway: Error { public init() {} }

    public static func trouble(_ error: Error) -> Trouble {
        if error is NetworkGuardError || error is CancellationError { return .stopped }
        if error is LedAway { return .notThere }
        if case .provider(let status, _)? = error as? BrainError { return ShopAddress.isRefusal(status) ? .leftAlone : .notThere }
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return .noAnswer }
        switch ns.code {
        case NSURLErrorCancelled: return .stopped
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff: return .offline
        case NSURLErrorTimedOut: return .timedOut
        default: return .noAnswer
        }
    }
}

/// What came of one company's site.
public struct LogoFind: Sendable, Equatable {
    public enum End: Sendable, Equatable {
        /// Drawn again on this device, as a small JPEG.
        case logo(Data)
        /// It answered, and has none to use.
        case nothing
        case noAnswer
        case offline
        case stopped
    }

    public let domain: String
    public let end: End
    /// How much was sent: the addresses asked for and nothing else.
    public let bytes: Int

    public init(domain: String, end: End, bytes: Int) {
        self.domain = domain
        self.end = end
        self.bytes = bytes
    }
}

/// One run through the list: what has come, what is left, and why it stopped.
public struct LogoRun: Sendable {
    public enum Stop: Sendable, Equatable {
        case offline, lost

        public func words(usingMobileData: Bool) -> String {
            switch self {
            case .offline where !usingMobileData: "This device isn't on Wi-Fi. Carry on once it is, or switch on Use mobile data. What came is kept."
            case .offline, .lost: "The connection went. Carry on once it's back: what came is kept."
            }
        }
    }

    public private(set) var book: LogoBook
    /// Whose sites to ask, in the list's order.
    public let list: [String]
    public private(set) var done = 0
    public private(set) var bytes = 0
    public private(set) var stop: Stop?
    /// The last few that gave no answer at all. Theirs is no answer only once another site gives one.
    private var silent: [String] = []

    /// - Parameter again: the whole list over again. The old logos stay until new ones come.
    public init(_ book: LogoBook, again: Bool = false) {
        var book = book
        if again { book.askAgain() }
        self.book = book
        list = CompanyLogos.toAsk(book)
    }

    public mutating func take(_ find: LogoFind) {
        bytes += find.bytes
        switch find.end {
        case .logo(let logo):
            settle()
            book.keep(logo, for: find.domain)
        case .nothing:
            settle()
            book.keep(nil, for: find.domain)
        case .noAnswer:
            silent.append(find.domain)
            if silent.count >= CompanyLogos.givesUpAfter { stop = stop ?? .lost }
        case .offline:
            stop = stop ?? .offline
            return
        case .stopped:
            return
        }
        done += 1
    }

    /// Every site was asked, so one with no answer keeps its tile, and isn't asked again until the whole list is.
    public mutating func finish() {
        if stop == nil { settle() }
    }

    private mutating func settle() {
        for domain in silent { book.keep(nil, for: domain) }
        silent = []
    }
}

/// The logos that came, by web address, and which of the list have been answered. The same for everyone who has
/// switched this on, so what is in it says nothing about where they spend.
public struct LogoBook: Codable, Sendable, Hashable {
    public private(set) var logos: [String: Data] = [:]
    /// Asked and done with, with a logo or without.
    public private(set) var answered: Set<String> = []

    public init() {}

    /// Only a place on the list is kept.
    public mutating func keep(_ logo: Data?, for domain: String) {
        guard KnownPlaces.all.contains(where: { $0.domain == domain }) else { return }
        answered.insert(domain)
        if let logo { logos[domain] = logo }
    }

    /// All of the list again. The old ones stay until the new ones come.
    public mutating func askAgain() { answered = [] }

    // MARK: Its file

    public enum Problem: Error, Equatable { case badKey, cannotOpen }

    private static let label = Data("inglenook-company-logos-2".utf8)

    public func sealed(key: Data) throws -> Data {
        guard key.count == 32, let sealed = try AES.GCM.seal(JSONEncoder().encode(self), using: SymmetricKey(data: key), authenticating: Self.label).combined else {
            throw Problem.badKey
        }
        return sealed
    }

    public static func open(_ sealed: Data, key: Data) throws -> LogoBook {
        guard key.count == 32 else { throw Problem.badKey }
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: label),
              let book = try? JSONDecoder().decode(LogoBook.self, from: plain) else { throw Problem.cannotOpen }
        return book
    }
}

/// What the vault keeps about them: the key to the file, when the list was last got, and how it went. This device's own:
/// a copy never carries it. There is one for as long as the switch is on.
public struct CompanyLogosState: Codable, Sendable, Hashable {
    public var fileKey: Data?
    public var lastAsked: Date?
    /// How many logos the file has.
    public var count = 0
    /// How many of the list no run has reached.
    public var left = 0
    /// Whether a run may use mobile data. Wi-Fi only until the person says otherwise.
    public var usesMobileData = false

    public init() {}

    enum CodingKeys: String, CodingKey { case fileKey, lastAsked, count, left, usesMobileData, ownSites }

    /// One without `ownSites` is from when Logo.dev was the source. Its key is dropped with the rest of it, and the
    /// switch goes off (`Vault.init(from:)`): saying yes to Logo.dev wasn't saying yes to these sites.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(Bool.self, forKey: .ownSites) else {
            throw DecodingError.dataCorruptedError(forKey: .ownSites, in: c, debugDescription: "Not the companies' own sites")
        }
        fileKey = try? c.decodeIfPresent(Data.self, forKey: .fileKey)
        lastAsked = try? c.decodeIfPresent(Date.self, forKey: .lastAsked)
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
        left = (try? c.decodeIfPresent(Int.self, forKey: .left)) ?? 0
        usesMobileData = (try? c.decodeIfPresent(Bool.self, forKey: .usesMobileData)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(true, forKey: .ownSites)
        try c.encodeIfPresent(fileKey, forKey: .fileKey)
        try c.encodeIfPresent(lastAsked, forKey: .lastAsked)
        try c.encode(count, forKey: .count)
        try c.encode(left, forKey: .left)
        try c.encode(usesMobileData, forKey: .usesMobileData)
    }

    /// The whole list is asked for again only by hand, and not twice in a month.
    public static let againAfter: TimeInterval = 30 * 24 * 60 * 60

    public func mayAskAgain(now: Date) -> Bool { lastAsked.map { now.timeIntervalSince($0) >= Self.againAfter } ?? true }
}

extension Vault {
    public var companyLogosOn: Bool { policy.allows(.read, on: .companyLogos) }

    /// The guard for one request to one company on the list: the one host asked, only while it is on, and only when that
    /// host is on that company's own site. Switching this on opens nothing to anything else (`NetworkGuard.init`).
    public func companyLogosGuard(for url: URL, of domain: String) -> NetworkGuard {
        guard companyLogosOn, KnownPlaces.all.contains(where: { $0.domain == domain }), CompanyLogos.isOwn(url, of: domain),
              let host = url.host?.lowercased() else { return NetworkGuard(allowing: []) }
        return NetworkGuard(allowing: [host])
    }

    /// Off: the logos and the key to their file go together. The file is the app's to delete.
    public mutating func forgetCompanyLogos() { companyLogos = nil }
}
