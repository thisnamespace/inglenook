import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Company logos by way of the family's own home (30 Dec 2026). The home asks the companies, so none of them sees this
// phone. The rule of `CompanyLogos` holds here too: the phone always sends and collects the whole of the fixed list, in its
// own order, so nothing about where the family spends can be told from what is asked or when. A logo for one other place is
// asked for only when the person has ticked it, and the screen says first that the company sees the home's address.
//
// The list's logos say nothing of the family's, so they are sealed in a file of their own beside the vault, with the key in
// the link. One for a ticked place names where somebody spends, so it goes in the money lock's file (`PlaceLooks`).

public enum HomeLogos {
    public static let mostListed = 400, mostToFind = 10
    static let side = 128, mostBytes = 20_000, longestID = 64
    /// How long before the home is asked for the ones it hadn't got yet.
    public static let againAfter: TimeInterval = 20 * 60 * 60
    /// How long a whole list is good for.
    static let goodFor: TimeInterval = 90 * 24 * 60 * 60

    struct Site: Codable, Sendable, Equatable {
        var id: String
        var site: String
    }

    /// Exactly one of the three.
    struct Ask: Codable, Sendable, Equatable {
        var list: [Site]?
        var from: Int?
        var find: [String]?
    }

    /// The whole list, always, the same for every family. It is given nothing, so nothing can change it.
    static var listed: [Site] { KnownPlaces.all.prefix(mostListed).map { Site(id: $0.id, site: $0.domain) } }

    /// The logo as the home gives it: a PNG, no bigger than is shown.
    static func png(_ data: Data) -> Data? {
        guard data.count <= mostBytes, data.count > 24, data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else { return nil }
        let bytes = [UInt8](data.prefix(24))
        guard Array(bytes[12..<16]) == Array("IHDR".utf8) else { return nil }
        func number(_ start: Int) -> Int { bytes[start..<start + 4].reduce(0) { $0 << 8 | Int($1) } }
        return (1...side).contains(number(16)) && (1...side).contains(number(20)) ? data : nil
    }

    static func isID(_ text: String) -> Bool {
        (1...longestID).contains(text.utf8.count) && text.utf8.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 46 || byte == 95
        }
    }

    public struct Answer: Decodable, Sendable, Equatable {
        /// By id, only those that can be drawn.
        public var logos: [String: Data]
        /// Where the next page starts. Nil after the last.
        public var next: Int?
        /// How many of the list the home has looked for, and how many there are. 0 when it has no list.
        public var ready: Int
        public var of: Int

        private struct One: Decodable {
            var id: String
            var png: String
        }

        enum CodingKeys: String, CodingKey { case logos, next, ready, of }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            logos = [:]
            for one in try c.decode([Lenient<One>].self, forKey: .logos).compactMap(\.value).prefix(HomeLogos.mostListed) {
                guard HomeLogos.isID(one.id), one.png.utf8.count <= HomeLogos.mostBytes * 4 / 3 + 4,
                      let data = HomeLinkSeal.data(one.png).flatMap(HomeLogos.png) else { continue }
                logos[one.id] = data
            }
            next = ((try? c.decodeIfPresent(Int.self, forKey: .next)) ?? nil).flatMap { (1...HomeLogos.mostListed).contains($0) ? $0 : nil }
            ready = max(0, ((try? c.decodeIfPresent(Int.self, forKey: .ready)) ?? nil) ?? 0)
            of = max(0, ((try? c.decodeIfPresent(Int.self, forKey: .of)) ?? nil) ?? 0)
        }
    }

    // MARK: Asking

    /// One message, and what to do with its answer.
    public enum Errand: Sendable, Equatable {
        case list
        case page(Int)
    }

    public static func plain(_ errand: Errand) throws -> Data {
        switch errand {
        case .list: return try HomeLink.json().encode(Ask(list: listed))
        case .page(let from): return try HomeLink.json().encode(Ask(from: from))
        }
    }

    /// Only the sites the person ticked a moment ago, each a business's own.
    public static func find(_ ticked: [String]) throws -> Data {
        var seen = Set<String>()
        let sites = ticked.filter { PlaceLogos.site($0) == $0 && isID($0) && seen.insert($0).inserted }
        guard !sites.isEmpty, sites.count <= mostToFind else { throw HomeRefusal("Choose up to \(mostToFind) places at a time.") }
        return try HomeLink.json().encode(Ask(find: sites))
    }

    /// The logos that came for those, and none that wasn't asked for.
    public static func found(_ answer: Answer, for ticked: [String]) -> [String: Data] {
        answer.logos.filter { ticked.contains($0.key) }
    }
}

/// How far collecting has got, in the link. Never which places were ticked.
public struct HomeLogosState: Codable, Sendable, Hashable {
    /// Off until somebody switches it on.
    public private(set) var isOn = false
    /// To their file.
    public internal(set) var fileKey: Data?
    public private(set) var count = 0
    /// How many the home had looked for when it was last asked, of how many.
    private(set) var ready = 0
    private(set) var of = 0
    public private(set) var lastAsked: Date?

    public init() {}

    enum CodingKeys: String, CodingKey { case isOn, fileKey, count, ready, of, lastAsked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = ((try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? nil) ?? false
        fileKey = (try? c.decodeIfPresent(Data.self, forKey: .fileKey)) ?? nil
        count = ((try? c.decodeIfPresent(Int.self, forKey: .count)) ?? nil) ?? 0
        ready = ((try? c.decodeIfPresent(Int.self, forKey: .ready)) ?? nil) ?? 0
        of = ((try? c.decodeIfPresent(Int.self, forKey: .of)) ?? nil) ?? 0
        lastAsked = (try? c.decodeIfPresent(Date.self, forKey: .lastAsked)) ?? nil
    }

    /// Switched off, the key goes with it, so what is in the file can't be opened. The file is the app's to delete.
    public mutating func setOn(_ on: Bool) {
        guard on else { return self = HomeLogosState() }
        isOn = true
        fileKey = fileKey ?? SealedPicture.newKey()
    }

    /// Whether to ask again now: never asked, some weren't ready and a day has passed, or the list is old. It goes by the
    /// clock and the home's own count, and by nothing of the family's.
    public func isDue(now: Date) -> Bool {
        guard isOn else { return false }
        guard let lastAsked else { return true }
        let since = now.timeIntervalSince(lastAsked)
        return since < 0 || since >= (ready < of || of == 0 ? HomeLogos.againAfter : HomeLogos.goodFor)
    }

    mutating func collected(_ run: HomeLogosRun, at now: Date) {
        count = run.logos.count
        ready = run.ready
        of = run.of
        lastAsked = now
    }

    /// "Got 212 of 238", for the switch's screen.
    public var words: String { "Got \(count) of \(HomeLogos.listed.count)" }
    public var isWaiting: Bool { lastAsked != nil && (ready < of || of == 0) }
}

/// One collecting of the whole list, a page at a time from the start.
public struct HomeLogosRun: Sendable, Equatable {
    static let mostPages = 60

    /// By the id on this phone's own list. An id that isn't on it is passed over.
    public private(set) var logos: [String: Data]
    public private(set) var ready = 0
    public private(set) var of = 0
    /// What to send next. Nil once it is done.
    public private(set) var next: HomeLogos.Errand? = .page(0)
    private var sentList = false
    private var pages = 0

    /// - Parameter before: what came last time, which stays until a new one comes.
    public init(before: [String: Data] = [:]) { logos = before }

    public mutating func take(_ answer: HomeLogos.Answer) {
        guard let asked = next else { return }
        pages += 1
        ready = answer.ready
        of = answer.of
        let known = Set(HomeLogos.listed.map(\.id))
        for (id, png) in answer.logos where known.contains(id) { logos[id] = png }
        // The home has no list, as when it was set up afresh: it is sent once, whole.
        if answer.of == 0 {
            next = sentList ? nil : .list
            sentList = true
            return
        }
        guard pages < Self.mostPages else { return next = nil }
        switch asked {
        case .list:
            // Some may be there already.
            next = answer.next.map(HomeLogos.Errand.page) ?? (answer.logos.isEmpty && answer.ready > 0 ? .page(0) : nil)
        case .page(let from):
            // It has to move on each time.
            next = answer.next.flatMap { $0 > from ? .page($0) : nil }
        }
    }
}

/// The logos from the home, in the file they are sealed in.
public struct HomeLogoBook: Codable, Sendable, Equatable {
    public private(set) var logos: [String: Data] = [:]

    public init(_ logos: [String: Data] = [:]) { self.logos = logos }

    private static let label = Data("inglenook-home-logos-1".utf8)

    public func sealed(key: Data) throws -> Data {
        guard key.count == 32, let sealed = try AES.GCM.seal(JSONEncoder().encode(self), using: SymmetricKey(data: key), authenticating: Self.label).combined else {
            throw LogoBook.Problem.badKey
        }
        return sealed
    }

    public static func open(_ sealed: Data, key: Data) throws -> HomeLogoBook {
        guard key.count == 32 else { throw LogoBook.Problem.badKey }
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: label),
              let book = try? JSONDecoder().decode(HomeLogoBook.self, from: plain) else { throw LogoBook.Problem.cannotOpen }
        return book
    }
}

extension Vault {
    /// Whether company logos may be collected from the home: only on an adult's phone, as everything of money's is.
    public var homeLogosOn: Bool { homeLogosOn(shown: HomeLink.isShown) }

    func homeLogosOn(shown: Bool) -> Bool { homeAbilitiesOn(shown: shown) && isAnAdultsPhone && homeAbilities.logos.isOn }

    /// Whether the home may be asked for the logos of ticked places: both sources have to be on.
    public var placeLogosAtHomeOn: Bool { placeLogosAtHomeOn(shown: HomeLink.isShown) }

    func placeLogosAtHomeOn(shown: Bool) -> Bool { homeLogosOn(shown: shown) && placeLogosOn }

    /// What a run came to.
    public mutating func collected(_ run: HomeLogosRun, at now: Date) {
        guard homeAbilities.logos.isOn else { return }
        homeAbilities.logos.collected(run, at: now)
    }
}
