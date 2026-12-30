import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Finding one company's logo on its own site, a request at a time (Michael, 30 Dec 2026). First the icon a site puts at
// a known name for a phone's Home Screen, which is one small file. Only without a good one is the home page read, for
// the icons it names, and then its web app manifest and its favicon. An address found on a page is somebody else's words,
// so each is checked to be on the same company's site before it is asked for, and `NetworkGuard` checks it again.

public struct LogoHunt: Sendable {
    public enum Want: Sendable, Equatable { case picture, page, manifest }

    public struct Step: Sendable, Equatable {
        public let url: URL
        public let want: Want

        /// The most that is read of the answer. A page names its icons near the top.
        public var mostBytes: Int {
            switch want {
            case .picture: LogoHunt.mostPictureBytes
            case .page: 400_000
            case .manifest: 100_000
            }
        }

        /// This address, or one it led to on the same site: no cookie, no page it was found from, and nothing about
        /// anybody (`ShopAddress.request`).
        public func request(at url: URL) -> URLRequest {
            let accept = switch want {
            case .picture: "image/png, image/jpeg, image/webp, image/x-icon"
            case .page: "text/html"
            case .manifest: "application/manifest+json, application/json"
            }
            var request = ShopAddress.request(url, accept: accept)
            request.timeoutInterval = 15
            return request
        }
    }

    static let mostPictureBytes = 1_000_000
    /// The most one site is asked for, redirects aside.
    static let mostSteps = 6
    /// Pixels a side: sharp at the largest mark, so nothing better is looked for.
    static let good = 120
    /// Any smaller is a smudge. A tile is clearer.
    static let least = 48

    private let domain: String
    private var host: String
    private var waiting: [Step] = []
    private var asked: Set<URL> = []
    private var steps = 0
    private var hasAskedForPage = false
    /// The larger side of the best so far.
    private var best = 0

    /// Nil for an address that can't be asked for.
    public init?(domain: String) {
        self.domain = domain
        host = "www." + domain
        guard let icon = address("/apple-touch-icon.png") else { return nil }
        waiting = [Step(url: icon, want: .picture)]
    }

    private func address(_ path: String) -> URL? { ShopAddress.safe("https://" + host + path) }

    /// What to ask for next, or nil when there is a good one or nowhere left to look.
    public mutating func next() -> Step? {
        guard best < Self.good else { return nil }
        while steps < Self.mostSteps {
            if waiting.isEmpty, !hasAskedForPage {
                hasAskedForPage = true
                waiting = address("/").map { [Step(url: $0, want: .page)] } ?? []
            }
            guard !waiting.isEmpty else { return nil }
            let step = waiting.removeFirst()
            guard asked.insert(step.url).inserted else { continue }
            steps += 1
            return step
        }
        return nil
    }

    /// Nothing answers at "www." for this one: true when there is the bare name to try, once.
    public mutating func triesWithoutWWW() -> Bool {
        guard host != domain else { return false }
        host = domain
        hasAskedForPage = false
        waiting = address("/apple-touch-icon.png").map { [Step(url: $0, want: .picture)] } ?? []
        return !waiting.isEmpty
    }

    /// A picture came and could be drawn. True when it is the best so far.
    public mutating func took(side: Int) -> Bool {
        guard side > best else { return false }
        best = side
        return true
    }

    // MARK: What a page names

    private struct Named {
        let url: URL
        let side: Int
    }

    /// - Parameter address: where the page was in the end.
    public mutating func read(page data: Data, at address: URL) {
        guard CompanyLogos.isOwn(address, of: domain) else { return }
        var icons: [Named] = [], manifest: URL?
        PageTags(data).read(links: true) { tag in
            guard case .link(let link) = tag, let href = link["href"] else { return }
            let kinds = Set((link["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace).map(String.init))
            guard let url = ShopAddress.picture(href, on: address) else { return }
            if kinds.contains("manifest") {
                manifest = manifest ?? url
            } else if !kinds.isDisjoint(with: ["apple-touch-icon", "apple-touch-icon-precomposed"]) {
                // The size Apple asks for, where it isn't said.
                icons.append(Named(url: url, side: Self.side(link["sizes"]) ?? 180))
            } else if kinds.contains("icon"), link["type"]?.lowercased().contains("svg") != true {
                icons.append(Named(url: url, side: Self.side(link["sizes"]) ?? Self.least))
            }
        }
        add(icons)
        if let manifest, CompanyLogos.isOwn(manifest, of: domain), !icons.contains(where: { $0.side >= Self.good }) {
            waiting.append(Step(url: manifest, want: .manifest))
        }
        if let favicon = URL(string: "/favicon.ico", relativeTo: address)?.absoluteURL { waiting.append(Step(url: favicon, want: .picture)) }
    }

    public mutating func read(manifest data: Data, at address: URL) {
        guard CompanyLogos.isOwn(address, of: domain), let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        let icons = (object["icons"] as? [[String: Any]] ?? []).prefix(40).compactMap { icon -> Named? in
            // One cut to a shape, or of one colour, isn't how the company shows it.
            let purposes = Set(((icon["purpose"] as? String) ?? "any").lowercased().split(whereSeparator: \.isWhitespace).map(String.init))
            guard purposes.contains("any"), (icon["type"] as? String)?.lowercased().contains("svg") != true,
                  let url = (icon["src"] as? String).flatMap({ ShopAddress.picture($0, on: address) }) else { return nil }
            return Named(url: url, side: Self.side(icon["sizes"] as? String) ?? Self.least)
        }
        add(Array(icons))
    }

    /// The two most likely to do, before anything else that waits: the smallest that is large enough, then the largest.
    private mutating func add(_ icons: [Named]) {
        let usable = icons.filter { $0.side >= Self.least && $0.side > best && CompanyLogos.isOwn($0.url, of: domain) && !asked.contains($0.url) }
        let large = usable.filter { $0.side >= Self.good }.sorted { $0.side < $1.side }
        let small = usable.filter { $0.side < Self.good }.sorted { $0.side > $1.side }
        var chosen: [Step] = []
        for icon in large + small where chosen.count < 2 && !chosen.contains(where: { $0.url == icon.url }) {
            chosen.append(Step(url: icon.url, want: .picture))
        }
        waiting = chosen + waiting
    }

    /// The largest in "16x16 32x32".
    static func side(_ sizes: String?) -> Int? {
        (sizes ?? "").lowercased().split(whereSeparator: \.isWhitespace).compactMap { Int($0.prefix { $0.isNumber }) }.max()
    }

    // MARK: What came

    /// Whether these start as a picture does: a JPEG, PNG, WebP or AVIF, or an icon file. Never an SVG, which is made of
    /// instructions.
    public static func isPicture(_ data: Data) -> Bool {
        data.count <= mostPictureBytes && (ShopPicture.isOne(data) || data.starts(with: [0x00, 0x00, 0x01, 0x00]))
    }

    /// Whether a picture this size, read before it is drawn, can be a logo: large enough, about as wide as it is high,
    /// and with no more pixels than one should have.
    public static func isLogo(width: Int, height: Int) -> Bool {
        let short = min(width, height), long = max(width, height)
        return short >= least && long <= 4_096 && long * 4 <= short * 5
    }
}
