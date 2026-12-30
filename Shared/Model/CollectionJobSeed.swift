#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import InglenookCore
import UniformTypeIdentifiers

/// Fix and Find pictures with an invented web: "-InglenookSeedPictures" beside "-InglenookSeedBoard" and
/// "-InglenookSeedExtras". A search gives an invented reply, and the invented shops' pages and drawn pictures
/// are read as real ones are, so everything after the network is the app's own. Debug builds only, in the
/// throwaway vault a UI test runs with (rule 7).
///
/// After it, `off` (the default) has Web search on and Product pictures off, `on` has both, `agreed` has the two
/// shops agreed to as well, and `nosearch` has Product pictures on and Web search off.
enum CollectionJobSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = ProcessInfo.processInfo.arguments.contains("-InglenookSeedPictures")

    private static var mode: String {
        guard let flag = arguments.firstIndex(of: "-InglenookSeedPictures"), flag + 1 < arguments.count, !arguments[flag + 1].hasPrefix("-") else { return "off" }
        return arguments[flag + 1]
    }

    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        vault.brain = BrainSettings(kind: .claude)
        vault.setBrainKey("ui-test", for: .claude)
        vault.policy.set(Grant(access: .readWrite), for: .profiles)
        if mode != "nosearch" { vault.agreeToWebSearch(.claude, perQuestion: 3, perDay: 20, at: now) }
        if mode != "off" { vault.policy.set(Grant(access: .read), for: .productPictures) }
        if mode == "agreed" { for shop in ["sidings.example", "thimblerow.example"] { vault.pictureSites.set(shop, allowed: true, at: now) } }
        return vault
    }

    private struct Thing {
        let name: String
        let number: String
        let shop: String
        var hasPicture = true
        var slug: String { name.lowercased().replacingOccurrences(of: " ", with: "-") }
        var page: String { "https://www.\(shop)/trains/\(slug)" }
    }

    private static let maker = "sidings.example", other = "thimblerow.example"
    private static let things = [
        Thing(name: "Goods wagon", number: "4531", shop: maker), Thing(name: "Signal box", number: "4532", shop: maker),
        Thing(name: "Stone tunnel", number: "4533", shop: maker), Thing(name: "Tank engine", number: "4534", shop: maker),
        Thing(name: "Footbridge", number: "4535", shop: maker), Thing(name: "Level crossing", number: "4536", shop: maker, hasPicture: false),
        Thing(name: "Station lamp", number: "4538", shop: maker), Thing(name: "Water tower", number: "4539", shop: other),
        Thing(name: "Goods shed", number: "4540", shop: maker), Thing(name: "Buffer stop", number: "4541", shop: maker)
    ]

    /// What the seeded collection calls one, and its place in a search's list.
    private static func listed(in search: CleanSearch) -> [(place: Int, thing: Thing)] {
        search.text.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: ".", maxSplits: 1)
            guard parts.count == 2, let place = Int(parts[0]),
                  let thing = things.first(where: { parts[1].contains($0.name) || ($0.name == "Stone tunnel" && parts[1].contains("Tunnel")) }) else { return nil }
            return (place, thing)
        }
    }

    static func reply(to search: CleanSearch) throws -> WebSearch.Reply {
        let asked = listed(in: search)
        var lines: [String] = [], shown = asked.map(\.thing)
        if search.text.hasPrefix("The range called") {
            lines.append("RANGE|Sidings trains|https://www.\(maker)/trains")
            lines += asked.map { "NAME|\($0.place)|\($0.thing.name)|\($0.thing.number)|\($0.thing.page)" }
            let rest = things.filter { thing in !asked.contains { $0.thing.name == thing.name } }
            lines += rest.map { "ITEM|\($0.name)|\($0.number)|\($0.page)" }
            shown += rest
        } else {
            lines = asked.map { "PAGE|\($0.place)|\($0.thing.page)" }
        }
        // As Claude's own reply is written, and read by the same code.
        let found: [[String: String]] = shown.map { ["type": "web_search_result", "url": $0.page, "title": $0.name] }
            + [["type": "web_search_result", "url": "https://www.\(maker)/trains", "title": "All trains"]]
        let cited: [[String: String]] = shown.map { ["type": "web_search_result_location", "url": $0.page, "cited_text": "\($0.name), \($0.number). In stock."] }
        let content: [[String: Any]] = [["type": "web_search_tool_result", "content": found],
                                        ["type": "text", "text": lines.joined(separator: "\n"), "citations": cited]]
        let whole: [String: Any] = ["content": content, "usage": ["server_tool_use": ["web_search_requests": 1]], "stop_reason": "end_turn"]
        return try WebSearch.reply(from: JSONSerialization.data(withJSONObject: whole), kind: .claude)
    }

    static func fetch(_ url: URL) throws -> GuardedHTTP.Fetched {
        let slug = url.deletingPathExtension().lastPathComponent
        guard let place = things.firstIndex(where: { $0.slug == slug }) else { throw BrainError.provider(status: 404, message: "") }
        let thing = things[place]
        if url.pathExtension == "png" {
            guard let drawn = drawing(place) else { throw BrainError.provider(status: 404, message: "") }
            return GuardedHTTP.Fetched(data: drawn, movedTo: nil, kind: "image/png", wasCut: false)
        }
        let picture = thing.hasPicture ? #","image":"https://images.\#(thing.shop)/\#(thing.slug).png""# : ""
        let page = """
        <html><head><title>\(thing.name)</title>
        <script type="application/ld+json">{"@type":"Product","name":"\(thing.name)","mpn":"\(thing.number)"\(picture)}</script>
        </head><body></body></html>
        """
        return GuardedHTTP.Fetched(data: Data(page.utf8), movedTo: nil, kind: "text/html", wasCut: false)
    }

    /// A box on wheels, in a colour of its own.
    private static func drawing(_ place: Int) -> Data? {
        guard let context = CGContext(data: nil, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
        let shade = CGFloat(place) / CGFloat(things.count)
        context.setFillColor(CGColor(red: 0.2 + 0.6 * shade, green: 0.45, blue: 0.75 - 0.5 * shade, alpha: 1))
        context.fill(CGRect(x: 50, y: 100, width: 200, height: 110))
        context.setFillColor(CGColor(red: 0.2, green: 0.22, blue: 0.24, alpha: 1))
        for x in [80, 180] { context.fillEllipse(in: CGRect(x: x, y: 70, width: 44, height: 44)) }
        let made = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(made, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? made as Data : nil
    }
}
#endif
