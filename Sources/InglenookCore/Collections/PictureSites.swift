import Foundation

// The sites a collection's pictures may come from (asked for by Michael, 30 Dec 2026): each is a public look-up
// of its own, off until the person agrees to it by name on a sheet. Kept in the vault, listed under
// Settings, Connections, Product pictures, to switch off or forget. This device's own: a copy never carries it.

public struct PictureSites: Codable, Sendable, Hashable {
    public struct Site: Codable, Sendable, Hashable, Identifiable {
        /// "argos.co.uk".
        public let name: String
        public var allowed: Bool
        public var decided: Date
        public var id: String { name }
    }

    static let most = 200

    /// By name.
    public private(set) var sites: [Site] = []

    public init() {}

    public static let none = PictureSites()

    enum CodingKeys: String, CodingKey { case sites }

    /// One this build can't read is dropped, so it is asked about again.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sites = (try? c.decodeIfPresent([Lenient<Site>].self, forKey: .sites))?.compactMap(\.value) ?? []
    }

    public mutating func set(_ name: String, allowed: Bool, at date: Date = Date()) {
        sites.removeAll { $0.name == name }
        guard ShopAddress.isPublic(name), sites.count < Self.most else { return }
        sites.append(Site(name: name, allowed: allowed, decided: date))
        sites.sort { $0.name < $1.name }
    }

    public mutating func forget(_ name: String) { sites.removeAll { $0.name == name } }

    public func allows(_ url: URL) -> Bool {
        let name = ShopAddress.site(of: url)
        return sites.contains { $0.name == name && $0.allowed }
    }

    public func isDecided(_ url: URL) -> Bool {
        let name = ShopAddress.site(of: url)
        return sites.contains { $0.name == name }
    }

    // MARK: What to ask about

    /// A site to agree to, with how many things a picture might be found for there.
    public struct Offer: Sendable, Hashable, Identifiable {
        public let site: String
        public let things: Int
        /// One of the fewest that between them have a page for everything, so it is ticked ready to agree to.
        public var isBest = false
        public var id: String { site }
        /// "Up to 14 pictures".
        public var words: String { "Up to \(things) \(things == 1 ? "picture" : "pictures")" }
    }

    static let mostOffered = 8

    /// The sites not decided yet that could have a picture none of the agreed ones might, the most useful first.
    /// - Parameters:
    ///   - lists: pages with many of the range on them, which could have any of `wanting` things.
    ///   - refusing: sites that wouldn't answer in this run, so what they have is still to find elsewhere.
    public func offers(for pages: [CollectionItem.ID: [URL]], lists: [URL] = [], wanting: Int = 0, refusing: Set<String> = []) -> [Offer] {
        func isOpen(_ url: URL) -> Bool { allows(url) && !refusing.contains(ShopAddress.site(of: url)) }
        var things: [String: Set<CollectionItem.ID>] = [:]
        for (id, found) in pages where !found.contains(where: isOpen) {
            for site in Set(found.filter { !isDecided($0) }.map(ShopAddress.site(of:))) { things[site, default: []].insert(id) }
        }
        var count = things.mapValues(\.count)
        // A list is worth a site of its own only while none of them can be read.
        let listing = wanting > 0 && !lists.contains(where: isOpen) ? Set(lists.filter { !isDecided($0) }.map(ShopAddress.site(of:))) : []
        for site in listing { count[site] = max(count[site] ?? 0, wanting) }
        // The fewest that cover the most: the first list's site, then whichever adds the most each time.
        var best = Set(lists.first.map { [ShopAddress.site(of: $0)] } ?? []).intersection(listing)
        var left = things.values.reduce(into: Set<CollectionItem.ID>()) { $0.formUnion($1) }
        for site in best { left.subtract(things[site] ?? []) }
        while let next = things.filter({ !best.contains($0.key) && !$0.value.isDisjoint(with: left) })
            .max(by: { ($0.value.intersection(left).count, $1.key) < ($1.value.intersection(left).count, $0.key) }) {
            best.insert(next.key)
            left.subtract(next.value)
        }
        return Array(count.map { Offer(site: $0.key, things: $0.value, isBest: best.contains($0.key)) }
            .sorted { ($1.isBest ? 1 : 0, $1.things, $0.site) < ($0.isBest ? 1 : 0, $0.things, $1.site) }.prefix(Self.mostOffered))
    }

    /// Whether a sheet is worth showing.
    public func needsAsking(for pages: [CollectionItem.ID: [URL]]) -> Bool { !offers(for: pages).isEmpty }

    /// One page to read, once, and the things it might be about.
    public struct Stop: Sendable, Hashable {
        public let page: URL
        public let things: [CollectionItem.ID]
        public var site: String { ShopAddress.site(of: page) }
    }

    /// The agreed pages in the order to read them: the site with the most of them first, so that a set needs
    /// one or two sites and not twenty.
    public func stops(for pages: [CollectionItem.ID: [URL]], in order: [CollectionItem.ID]) -> [Stop] {
        var things: [URL: [CollectionItem.ID]] = [:], seen: [URL] = []
        for id in order {
            for page in pages[id] ?? [] where allows(page) {
                if things[page] == nil { seen.append(page) }
                if things[page]?.contains(id) != true { things[page, default: []].append(id) }
            }
        }
        var most: [String: Int] = [:]
        for page in seen { most[ShopAddress.site(of: page), default: 0] += things[page]?.count ?? 0 }
        return seen.enumerated().sorted { a, b in
            let first = ShopAddress.site(of: a.element), second = ShopAddress.site(of: b.element)
            return (most[second] ?? 0, first, a.offset) < (most[first] ?? 0, second, b.offset)
        }.map { Stop(page: $0.element, things: things[$0.element] ?? []) }
    }
}

extension Vault {
    public var productPicturesOn: Bool { policy.allows(.read, on: .productPictures) }

    /// The guard for a page: its own host, and only while its site is agreed to. Nothing a source or a brain
    /// declares opens a shop's host, and agreeing to a shop opens it to nothing else.
    public func pictureGuard(forPage page: URL) -> NetworkGuard {
        guard productPicturesOn, pictureSites.allows(page), let safe = ShopAddress.safe(page.absoluteString), let host = safe.host?.lowercased()
        else { return NetworkGuard(allowing: []) }
        return NetworkGuard(allowing: [host])
    }

    /// The guard for a picture a page named: the one host that holds it. Many shops keep their pictures on a
    /// host of their own, so it needn't be the page's site, but the page's site has to be agreed to.
    public func pictureGuard(forPicture picture: URL, on page: URL) -> NetworkGuard {
        guard productPicturesOn, pictureSites.allows(page), let safe = ShopAddress.safe(picture.absoluteString), let host = safe.host?.lowercased()
        else { return NetworkGuard(allowing: []) }
        return NetworkGuard(allowing: [host])
    }

    /// One more request of a run, in the Sent log before it goes. A run has one line for each host it asks,
    /// with how many times, so a set of forty doesn't push every other line out (rule 1).
    /// - Parameters:
    ///   - run: the same for every request to this host in one run.
    ///   - send: this request's own, for `finishSend`.
    public mutating func countPictureFetch(_ run: UUID, host: String, purpose: String, send: UUID, bytes: Int, at now: Date = Date()) {
        if let index = ledger.firstIndex(where: { line in line.host == host && (line.tallies ?? []).contains { $0.id == run } }) {
            ledger[index].tallies = ledger[index].tallies.map { kept in
                kept.map { tally in
                    guard tally.id == run else { return tally }
                    var next = tally
                    next.count += 1
                    next.last = now
                    next.waiting = send
                    return next
                }
            }
            ledger[index].date = now
            ledger[index].bytesSent += bytes
        } else {
            var line = EgressRecord(date: now, host: host, purpose: purpose, sources: [.productPictures], bytesSent: bytes)
            line.tallies = [SendTally(id: run, first: now, last: now, count: 1, waiting: send)]
            record(line)
        }
    }
}
