import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Which addresses a picture for a collection may be asked for at (asked for by Michael, 30 Dec 2026). A web
// search named the page, and the page names the picture, so both are someone else's words: each is checked
// here before `NetworkGuard` is, and again after every redirect.

public enum ShopAddress {
    static let mostCharacters = 2_000
    /// How many times one page or picture may send Inglenook on to another address of the same site.
    public static let mostRedirects = 4
    /// Public names that lead into somebody's home: private networks and names made of an address in one.
    static let homeNames = ["ts.net", "plex.direct", "nabu.casa", "nip.io", "sslip.io", "xip.io", "lvh.me", "localtest.me", "fritz.box"]
    /// Where each shop has a name of its own in front, so two of them are two sites.
    static let sharedHosts: Set<String> = ["myshopify.com", "github.io", "blogspot.com", "wordpress.com", "wixsite.com", "squarespace.com",
                                           "weebly.com", "bigcartel.com", "netlify.app", "vercel.app", "pages.dev", "web.app",
                                           "cloudfront.net", "amazonaws.com", "azureedge.net", "b-cdn.net"]
    /// Endings with two parts, such as "co.uk".
    static let secondLevel: Set<String> = ["co", "com", "org", "net", "gov", "ac", "edu", "ltd", "plc", "me", "or", "ne"]

    /// An address as it may be asked for: https, a public name, the usual port, and no user name or password.
    public static func safe(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= mostCharacters, var parts = URLComponents(string: text),
              parts.scheme?.lowercased() == "https", let host = parts.host?.lowercased(), isPublic(host),
              parts.user == nil, parts.password == nil, parts.port == nil || parts.port == 443 else { return nil }
        parts.fragment = nil
        return parts.url
    }

    /// A public name. One can still be made to lead to an address at home, but then nothing there can show the
    /// certificate for that name, and https stops before a word is sent.
    static func isPublic(_ host: String) -> Bool {
        OneClickUnsubscribe.isPublic(host) && !homeNames.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The site a host belongs to, as it is agreed to and shown: "argos.co.uk" for "www.argos.co.uk".
    public static func site(ofHost host: String) -> String {
        let parts = host.lowercased().split(separator: ".").map(String.init)
        guard parts.count > 2 else { return parts.joined(separator: ".") }
        let ending = parts.suffix(2).joined(separator: ".")
        let twoPart = parts[parts.count - 1].count == 2 && secondLevel.contains(parts[parts.count - 2])
        return parts.suffix(twoPart || sharedHosts.contains(ending) ? 3 : 2).joined(separator: ".")
    }

    public static func site(of url: URL) -> String { site(ofHost: url.host ?? "") }

    /// Where a redirect leads, only when that is another address of the same site and not a page to sign in at.
    public static func next(_ location: String?, from url: URL) -> URL? {
        guard let location, let made = URL(string: location, relativeTo: url)?.absoluteURL, let next = safe(made.absoluteString),
              next != url, site(of: next) == site(of: url) else { return nil }
        let signIn: Set<String> = ["login", "log-in", "signin", "sign-in", "account", "captcha", "challenge"]
        let folders = next.path.lowercased().split(separator: "/").map { $0.split(separator: ".").first.map(String.init) ?? "" }
        return signIn.isDisjoint(with: folders) ? next : nil
    }

    /// The address of a picture as a page wrote it. One written with http is asked for with https, and nothing
    /// ever goes without it.
    static func picture(_ text: String, on page: URL) -> URL? {
        guard let url = whole(text, on: page), !["svg", "ico"].contains(url.pathExtension.lowercased()) else { return nil }
        return url
    }

    /// The address of another page of the same site, as a page wrote it.
    static func product(_ text: String, on page: URL) -> URL? {
        guard let url = whole(text, on: page), site(of: url) == site(of: page) else { return nil }
        return url
    }

    /// A page's address from a search. One with http is asked for with https: nothing ever goes without it.
    static func page(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return safe(text.lowercased().hasPrefix("http://") ? "https://" + text.dropFirst(7) : text)
    }

    /// The site an answer sends on to when that is another one, such as the same shop's in another country. It isn't
    /// followed: it has to be agreed to by its own name.
    public static func elsewhere(_ location: String?, from url: URL) -> URL? {
        guard let location, let next = whole(location, on: url), site(of: next) != site(of: url) else { return nil }
        return next
    }

    private static func whole(_ text: String, on page: URL) -> URL? {
        // A space in an address is a slip many shops make, and a browser forgives.
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "%20")
        guard !text.isEmpty, text.count <= mostCharacters, let made = URL(string: text, relativeTo: page)?.absoluteURL,
              var parts = URLComponents(url: made, resolvingAgainstBaseURL: true) else { return nil }
        if parts.scheme?.lowercased() == "http" {
            parts.scheme = "https"
            if parts.port == 80 { parts.port = nil }
        }
        return parts.string.flatMap(safe)
    }

    /// What a site answers with when it doesn't want to be asked: it is then left alone.
    public static func isRefusal(_ status: Int) -> Bool { [401, 403, 407, 429, 451, 503].contains(status) }

    // MARK: What is sent

    /// A page, and nothing but its address: no cookie, no page it was found from, no language of this device's.
    public static func request(page url: URL) -> URLRequest { request(url, accept: "text/html, application/xhtml+xml") }

    public static func request(picture url: URL) -> URLRequest { request(url, accept: "image/jpeg, image/png, image/webp") }

    static func request(_ url: URL, accept: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        // The app's own name and public contact, the same on every install, as for Food labels.
        request.setValue(FoodLabels.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("en-GB", forHTTPHeaderField: "Accept-Language")
        request.timeoutInterval = 30
        return request
    }
}

/// A picture's bytes, before anything reads them as one.
public enum ShopPicture {
    public static let mostBytes = 8_000_000
    /// The most pixels along a side, read before the picture is drawn.
    public static let mostSide = 8_000

    /// Whether these start as a JPEG, PNG, WebP or AVIF does. A drawing made of instructions (SVG) is none.
    public static func isOne(_ data: Data) -> Bool {
        guard data.count <= mostBytes else { return false }
        let start = [UInt8](data.prefix(12))
        if start.starts(with: [0xFF, 0xD8, 0xFF]) || start.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return true }
        guard start.count == 12 else { return false }
        let first = String(decoding: start[0..<4], as: UTF8.self), second = String(decoding: start[4..<8], as: UTF8.self),
            third = String(decoding: start[8..<12], as: UTF8.self)
        return (first == "RIFF" && third == "WEBP") || (second == "ftyp" && ["avif", "avis", "mif1"].contains(third))
    }
}
