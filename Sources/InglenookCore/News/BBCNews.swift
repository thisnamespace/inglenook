import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// News headlines (agreed by Michael, 30 Dec 2026): the BBC's own list of top stories, as a public look-up (rule 1). It
// is off to start with, and fetched only when someone asks for the news or hears their spoken morning.
//
// - One fixed address over https. Nothing about anyone goes with it: the same request on every install.
// - The BBC is named, each headline is as the BBC wrote it, and each opens its own story. One that can't be read
//   whole is dropped, never cut or put right.
// - They are someone else's words. No brain is shown one, nothing is learned from one, and none is ever kept:
//   they are in memory, for the screen and the voice, and go as Inglenook locks.

/// A headline and the story it is for.
public struct Headline: Sendable, Hashable, Identifiable {
    public let title: String
    public let link: URL
    public var id: String { link.absoluteString }

    init(title: String, link: URL) {
        self.title = title
        self.link = link
    }
}

public enum BBCNews {
    public static let host = "feeds.bbci.co.uk"
    public static let address = "https://feeds.bbci.co.uk/news/rss.xml"
    /// In the Sent log.
    public static let purpose = "BBC News headlines"
    /// How long one fetch answers for, which is about as often as the list changes.
    public static let goodFor: TimeInterval = 15 * 60
    /// The longest the whole look-up may take.
    public static let longest: TimeInterval = 20

    /// The one request there is.
    public static func request() -> URLRequest? {
        guard let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(FoodLabels.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/rss+xml, application/xml", forHTTPHeaderField: "Accept")
        // The same for everyone, whatever languages the phone is set to.
        request.setValue("en-GB", forHTTPHeaderField: "Accept-Language")
        // Someone is waiting to hear it.
        request.timeoutInterval = 8
        return request
    }

    /// Where a story may be. A link to anywhere else isn't offered.
    static let storyHosts: Set<String> = ["www.bbc.co.uk", "www.bbc.com", "bbc.co.uk", "bbc.com"]

    static func story(_ text: String) -> URL? {
        guard text.count <= 500, let url = URL(string: text), url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased(), storyHosts.contains(host) else { return nil }
        return url
    }
}

extension Vault {
    public var newsOn: Bool { policy.allows(.read, on: .news) }

    /// Only the BBC's feed, only while News headlines is on, and only for this one look-up.
    public var newsGuard: NetworkGuard { NetworkGuard(allowing: newsOn ? [BBCNews.host] : []) }
}

/// Reads the BBC's list. It looks for the few plain parts it needs, and never follows, fetches or expands anything
/// written in it.
public enum HeadlineFeed {
    /// Many times what the list comes to. More than this isn't read at all.
    public static let maxBytes = 512 * 1024
    static let maxItems = 60
    static let longest = 200

    public enum Problem: Error, Equatable, Sendable { case unreadable }

    public static func read(_ data: Data) throws -> [Headline] {
        // Words defined inside a list, to be put in later, are how a small one is made to swell. The BBC's has none.
        guard data.count < maxBytes, let text = String(data: data, encoding: .utf8), text.contains("<rss"), !text.contains("<!ENTITY") else {
            throw Problem.unreadable
        }
        var found: [Headline] = []
        var titles: Set<String> = [], links: Set<String> = []
        for item in text.components(separatedBy: "<item>").dropFirst().prefix(maxItems) {
            guard let title = part("title", of: item).flatMap(headline), let link = part("link", of: item).flatMap(BBCNews.story),
                  titles.insert(title.lowercased()).inserted, links.insert(link.absoluteString).inserted else { continue }
            found.append(Headline(title: title, link: link))
        }
        guard !found.isEmpty else { throw Problem.unreadable }
        return found
    }

    /// What is between "<title>" and "</title>", as words. Nil when there is a tag in it or a mark this doesn't know.
    private static func part(_ name: String, of item: String) -> String? {
        guard let start = item.range(of: "<\(name)>"), let end = item.range(of: "</\(name)>", range: start.upperBound..<item.endIndex) else { return nil }
        var words = item[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let opening = "<![CDATA[", closing = "]]>"
        if words.hasPrefix(opening), words.hasSuffix(closing), words.count >= opening.count + closing.count {
            words = String(words.dropFirst(opening.count).dropLast(closing.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return words.contains("<") || words.contains("]]>") ? nil : words
        }
        return words.contains("<") ? nil : unescaped(words)
    }

    /// The five marks XML has, and characters by their number. Any other is left out whole.
    static func unescaped(_ text: String) -> String? {
        let marks = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'"]
        var words = "", rest = text[...]
        while let and = rest.firstIndex(of: "&") {
            words += rest[..<and]
            let after = rest[rest.index(after: and)...]
            guard let end = after.prefix(10).firstIndex(of: ";") else { return nil }
            let name = String(after[..<end])
            if let mark = marks[name] {
                words += mark
            } else if name.hasPrefix("#") {
                let number = name.dropFirst()
                let value = number.hasPrefix("x") ? UInt32(number.dropFirst(), radix: 16) : UInt32(number)
                guard let value, let scalar = Unicode.Scalar(value) else { return nil }
                words.unicodeScalars.append(scalar)
            } else {
                return nil
            }
            rest = after[after.index(after: end)...]
        }
        words += rest
        return words
    }

    /// A headline exactly as it was written, or none: nothing hidden in it, no tag, and no longer than a headline is.
    private static func headline(_ text: String) -> String? {
        guard text.count <= longest, text.contains(where: \.isLetter), !text.contains(where: \.isNewline), !text.contains("<"),
              SavedEmail.visible(text) == text else { return nil }
        return text
    }
}
