import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Company logos, from Logo.dev with the person's own key (Michael, 30 Dec 2026). Asking for the logo of a place someone
// paid says where they spend, so that is never what is asked. The whole of a fixed list is (`KnownPlaces`), the same
// places in the same order for every family, whatever they have bought and whether or not a statement was ever read.
// What is kept is sealed in a file of its own, and says nothing about them either.
//
// Logo.dev, because its documents let any plan keep what its API gives (logo.dev/docs/platform/self-hosting, read 30 Dec
// 2026). Its picture address, meant for a page that loads one each time, doesn't. Each logo is two requests: where it is,
// then the picture.

public enum CompanyLogos {
    public static let host = "api.logo.dev"
    public static let pictureHost = "img.logo.dev"
    public static let site = "https://logo.dev"
    public static let keysPage = "https://www.logo.dev/dashboard/api-keys"
    public static let onePurpose = "Look up a logo"

    /// A logo costs 2 of the 500 credits a free account has in a month, so the whole list is one month's.
    public static let most = 240
    /// Pixels: enough for the largest mark on any screen.
    static let side = 128
    /// Anything bigger than this isn't a logo of that size.
    static let mostBytes = 200_000
    /// A run is kept as it goes, this many at a time.
    public static let batch = 20
    /// So many failures in a row, and the connection has gone.
    public static let givesUpAfter = 3

    /// "Company logos, the whole list of 238". Said of a list, since a line for each would fill the log.
    public static func purpose(asking count: Int) -> String {
        count == KnownPlaces.all.count ? "Company logos, the whole list of \(count)" : "Company logos, the last \(count) of the list"
    }

    /// Whose logos to ask for next, in the list's own order: all of them, or those the last run didn't reach. It is
    /// given nothing but what Logo.dev has answered, so nothing of the family's can change it.
    public static func toAsk(_ book: LogoBook) -> [String] {
        KnownPlaces.all.map(\.domain).filter { !book.answered.contains($0) }
    }

    public enum KeyProblem: Error, Equatable, Sendable {
        case missing, publishable

        public var message: String {
            switch self {
            case .missing: "This needs a Logo.dev key of your own."
            case .publishable: "That is Logo.dev's publishable key, which can't be used for logos that are kept. Copy the secret one, which starts with sk_."
            }
        }
    }

    /// The key as typed, or what is wrong with it.
    public static func key(typed: String) throws -> String {
        let key = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw KeyProblem.missing }
        guard !key.hasPrefix("pk_") else { throw KeyProblem.publishable }
        return key
    }

    /// Where one company's logo is. Its web address and nothing else about anyone.
    public static func request(domain: String, key: String) -> URLRequest? { request(URLQueryItem(name: "domain", value: domain), key: key) }

    /// Where the logo for one name is, for a place that isn't on the list, after the person's own tap.
    public static func request(name: String, key: String) -> URLRequest? { request(URLQueryItem(name: "name", value: name), key: key) }

    private static func request(_ asked: URLQueryItem, key: String) -> URLRequest? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/v2/brands/logo"
        parts.queryItems = [asked]
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    public enum Answer: Sendable, Equatable {
        /// Where the picture is, for a day.
        case picture(URL)
        /// It has none.
        case nothing
        /// Logo.dev is still finding it.
        case notYet
    }

    private struct Reply: Decodable {
        struct Logo: Decodable {
            let url: String?
            let status: String?
        }
        let data: Logo?
    }

    /// Reads the first answer. Only an address on Logo.dev's own picture host is ever followed.
    public static func read(_ data: Data) -> Answer {
        guard let logo = (try? JSONDecoder().decode(Reply.self, from: data))?.data else { return .nothing }
        if logo.status == "not_indexed" { return .notYet }
        guard let text = logo.url, var parts = URLComponents(string: text), parts.scheme == "https", parts.host?.lowercased() == pictureHost,
              parts.port == nil, parts.user == nil else { return .nothing }
        // A JPEG has a white ground, so a dark logo can be seen on a dark screen.
        parts.queryItems = (parts.queryItems ?? []).filter { !["size", "format"].contains($0.name) }
            + [URLQueryItem(name: "size", value: "\(side)"), URLQueryItem(name: "format", value: "jpg")]
        return parts.url.map(Answer.picture) ?? .nothing
    }

    /// The picture, without the key: its address is signed.
    public static func request(picture url: URL) -> URLRequest { URLRequest(url: url, timeoutInterval: 20) }

    /// A JPEG of a likely size, or nothing.
    public static func isPicture(_ data: Data) -> Bool { data.count <= mostBytes && data.starts(with: [0xFF, 0xD8, 0xFF]) }

    /// Why a run stopped, for the screen. Nil for a status that is one company's own trouble.
    public static func stops(status: Int) -> String? {
        switch status {
        case 401: "Logo.dev refused the key. Check it's the secret one, then try again."
        case 402: "Your Logo.dev account has no credits left this month. Carry on once they're renewed: what came is kept."
        case 403: "Logo.dev says your account can't do this. Its website will say why."
        case 429: "Logo.dev asked Inglenook to slow down. Carry on in a few minutes: what came is kept."
        default: nil
        }
    }

    /// Whether "Look up its logo" may be offered for a place: never one on the list, a bank transfer, or a name that may be
    /// a person or says something about health, a school, faith, politics or the law (`PlaceSorter.mayBeSent`).
    public static func mayLookUp(_ payee: String, payments: [Payment], shield: CloudShield) -> Bool {
        let place = PlaceTotal(key: PaymentKey.payee(payee), payee: payee, pence: 0, times: 0, category: .other)
        // One only ever typed by hand may be anybody: a till has to have given the name.
        guard payments.contains(where: { payment in
            if case let .spent(_, card) = payment.origin, card == nil { return false }
            return PaymentKey.payee(payment.payee) == place.key
        }) else { return false }
        return KnownPlaces.find(payee) == nil && !PlaceSorter.sendable([place], payments: payments, shield: shield).isEmpty
    }
}

/// The logos that came, by web address, and which of the list have been answered. The same for everyone who has
/// switched this on, so what is in it says nothing about where they spend.
public struct LogoBook: Codable, Sendable, Hashable {
    public private(set) var logos: [String: Data] = [:]
    /// Asked for and answered, with a logo or without.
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

    private static let label = Data("inglenook-company-logos-1".utf8)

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

/// What the vault keeps about them: the person's Logo.dev key, the key to the file, and when the list was last got.
/// This device's own: a copy never carries it.
public struct CompanyLogosState: Codable, Sendable, Hashable {
    public var apiKey: String?
    public var fileKey: Data?
    public var lastAsked: Date?
    /// How many logos the file has.
    public var count = 0
    /// How many of the list no run has reached.
    public var left = 0

    public init() {}

    enum CodingKeys: String, CodingKey { case apiKey, fileKey, lastAsked, count, left }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiKey = try? c.decodeIfPresent(String.self, forKey: .apiKey)
        fileKey = try? c.decodeIfPresent(Data.self, forKey: .fileKey)
        lastAsked = try? c.decodeIfPresent(Date.self, forKey: .lastAsked)
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
        left = (try? c.decodeIfPresent(Int.self, forKey: .left)) ?? 0
    }

    /// The whole list is asked for again only by hand, and not twice in a month.
    public static let againAfter: TimeInterval = 30 * 24 * 60 * 60

    public func mayAskAgain(now: Date) -> Bool { lastAsked.map { now.timeIntervalSince($0) >= Self.againAfter } ?? true }
}

extension Vault {
    public var companyLogosOn: Bool { policy.allows(.read, on: .companyLogos) }

    /// Only Logo.dev, and only while it is on.
    public var companyLogosGuard: NetworkGuard {
        NetworkGuard(allowing: companyLogosOn ? [CompanyLogos.host, CompanyLogos.pictureHost] : [])
    }

    /// Off: the logos, the key to their file and the Logo.dev key go together. The file is the app's to delete.
    public mutating func forgetCompanyLogos() { companyLogos = nil }
}
