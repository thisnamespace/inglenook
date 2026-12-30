import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Gmail's own API, as requests and the reading of its answers. Pure: the app sends each one with
// `GuardedHTTP` and lists it in the Sent log. Nothing here is Codable or kept (rule 6), and there is
// no request that sends, deletes or moves anything to the bin.

public enum GmailAPI {
    public static let host = "gmail.googleapis.com"
    static let base = "https://gmail.googleapis.com/gmail/v1/users/me"

    /// The headers read for a question or for clean-up, when the body isn't needed.
    public static let headers = ["From", "Reply-To", "Subject", "Date", "Authentication-Results",
                                 "List-Id", "List-Unsubscribe", "List-Unsubscribe-Post"]

    public enum Part: Sendable {
        /// The whole message, for finding a date in it. Attachments are named in it and never fetched.
        case whole
        /// The headers above and Gmail's short preview.
        case headers
    }

    public static func profile(accessToken: String) -> URLRequest {
        request("/profile", accessToken: accessToken)
    }

    /// The ids of the newest messages matching a search, in Gmail's own search words.
    public static func list(query: String, most: Int, pageToken: String? = nil, accessToken: String) -> URLRequest {
        var fields = [("q", query), ("maxResults", String(min(max(most, 1), 500)))]
        if let pageToken { fields.append(("pageToken", pageToken)) }
        return request("/messages", fields, accessToken: accessToken)
    }

    /// One message. Nil for an id that isn't one of Gmail's, so a reply can't change where this goes.
    public static func message(_ id: String, _ part: Part, accessToken: String) -> URLRequest? {
        guard isID(id) else { return nil }
        switch part {
        case .whole: return request("/messages/\(id)", [("format", "full")], accessToken: accessToken)
        case .headers:
            return request("/messages/\(id)", [("format", "metadata")] + headers.map { ("metadataHeaders", $0) }, accessToken: accessToken)
        }
    }

    public static func labels(accessToken: String) -> URLRequest { request("/labels", accessToken: accessToken) }

    /// Makes the label archived mail gets, shown in Gmail like any other. Needs Read and write.
    public static func makeLabel(_ name: String, accessToken: String, access: AccessLevel) throws -> URLRequest {
        guard access >= .readWrite else { throw MailCleanUpError.needsReadWrite }
        var request = Self.request("/labels", accessToken: accessToken)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["name": name, "labelListVisibility": "labelShow",
                                                                      "messageListVisibility": "show"], options: [.sortedKeys])
        return request
    }

    /// Letters, digits, "-" and "_", as Gmail's ids are.
    static func isID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    private static func request(_ path: String, _ fields: [(String, String)] = [], accessToken: String) -> URLRequest {
        let query = fields.map { "\(GoogleOAuth.formEncode($0.0))=\(GoogleOAuth.formEncode($0.1))" }.joined(separator: "&")
        var request = URLRequest(url: URL(string: base + path + (query.isEmpty ? "" : "?" + query))!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return request
    }
}

/// Reads what Gmail answers.
public enum GmailReader {
    /// How much of one message's text is read. A date is near the top, and a long email isn't worth the wait.
    static let maxCharacters = 40_000

    public static func ids(from data: Data) throws -> (ids: [String], nextPage: String?) {
        let json = try object(data)
        let ids = (json["messages"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }.filter(GmailAPI.isID)
        return (ids, json["nextPageToken"] as? String)
    }

    /// The address signed in with.
    public static func address(fromProfile data: Data) throws -> String {
        guard let address = try object(data)["emailAddress"] as? String else { throw MailProblem.unreadable }
        return address
    }

    /// The id of the label with this name, or nil when Gmail has none.
    public static func labelID(named name: String, in data: Data) throws -> String? {
        let labels = try object(data)["labels"] as? [[String: Any]] ?? []
        return labels.first { ($0["name"] as? String)?.caseInsensitiveCompare(name) == .orderedSame }?["id"] as? String
    }

    /// The id of a label just made.
    public static func labelID(ofMade data: Data) throws -> String {
        guard let id = try object(data)["id"] as? String, !id.isEmpty else { throw MailProblem.unreadable }
        return id
    }

    /// One message, as it is held in memory while Inglenook looks for a date.
    public static func message(from data: Data) throws -> MailSummary {
        let json = try object(data)
        guard let id = json["id"] as? String, GmailAPI.isID(id) else { throw MailProblem.unreadable }
        let payload = json["payload"] as? [String: Any] ?? [:]
        let from = sender(header("From", in: payload) ?? "")
        let reply = header("Reply-To", in: payload).map { sender($0).address }
        var text = Texts()
        read(payload, into: &text)
        let plain = text.plain ?? text.html.map(words(inHTML:))
        let sent = (json["internalDate"] as? String).flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0 / 1000) }
        return MailSummary(id: id, fromAddress: from.address, fromName: from.name,
                           subject: decoded(header("Subject", in: payload) ?? ""), date: sent ?? Date(),
                           snippet: withoutEntities(json["snippet"] as? String ?? ""),
                           body: plain.map { String($0.prefix(maxCharacters)) },
                           senderCheck: AuthenticationResults.senderCheck(headers: headers("Authentication-Results", in: payload),
                                                                          fromAddress: from.address),
                           replyTo: reply, html: text.html)
    }

    /// The headers clean-up reads, and nothing else of the message.
    public static func listMessage(from data: Data) throws -> MailListMessage {
        let json = try object(data)
        guard let id = json["id"] as? String, GmailAPI.isID(id) else { throw MailProblem.unreadable }
        let payload = json["payload"] as? [String: Any] ?? [:]
        let from = sender(header("From", in: payload) ?? "")
        return MailListMessage(id: id, fromAddress: from.address, fromName: from.name, listID: header("List-Id", in: payload),
                               listUnsubscribe: header("List-Unsubscribe", in: payload),
                               listUnsubscribePost: header("List-Unsubscribe-Post", in: payload),
                               senderCheck: AuthenticationResults.senderCheck(headers: headers("Authentication-Results", in: payload),
                                                                              fromAddress: from.address))
    }

    // MARK: Pieces

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw MailProblem.unreadable }
        return json
    }

    private static func headers(_ name: String, in part: [String: Any]) -> [String] {
        (part["headers"] as? [[String: Any]] ?? [])
            .filter { ($0["name"] as? String)?.caseInsensitiveCompare(name) == .orderedSame }
            .compactMap { $0["value"] as? String }
    }

    private static func header(_ name: String, in part: [String: Any]) -> String? { headers(name, in: part).first }

    /// "Riverside School <office@riverside-school.example.com>" as its name and its address. The
    /// address is the last one in angle brackets, since a name in quotes can hold anything.
    static func sender(_ from: String) -> (name: String?, address: String) {
        let from = from.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let open = from.lastIndex(of: "<"), let close = from[open...].firstIndex(of: ">") else { return (nil, from) }
        let address = from[from.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
        let name = decoded(from[..<open].trimmingCharacters(in: CharacterSet(charactersIn: " \"\t")))
        return (name.isEmpty ? nil : name, address)
    }

    private struct Texts {
        var plain: String?
        var html: String?
    }

    /// The first plain text and the first HTML in a message and its parts. A part with a file name is
    /// an attachment, and is left alone.
    private static func read(_ part: [String: Any], into text: inout Texts, depth: Int = 0) {
        guard depth < 12, (part["filename"] as? String ?? "").isEmpty else { return }
        let type = (part["mimeType"] as? String ?? "").lowercased()
        if let body = (part["body"] as? [String: Any])?["data"] as? String, type == "text/plain" || type == "text/html" {
            let words = string(fromBase64URL: body, contentType: header("Content-Type", in: part) ?? "")
            if type == "text/plain", text.plain == nil, let words, !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                text.plain = words
            } else if type == "text/html", text.html == nil {
                text.html = words
            }
        }
        for inner in part["parts"] as? [[String: Any]] ?? [] { read(inner, into: &text, depth: depth + 1) }
    }

    static func string(fromBase64URL text: String, contentType: String) -> String? {
        var padded = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "=", with: "")
        padded += String(repeating: "=", count: (4 - padded.count % 4) % 4)
        guard let data = Data(base64Encoded: padded) else { return nil }
        let type = contentType.lowercased()
        if type.contains("8859-1") || type.contains("windows-1252") {
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// A header with its encoded words read: "=?UTF-8?Q?Parents=E2=80=99_evening?=".
    static func decoded(_ header: String) -> String {
        let pattern = "=\\?([^?\\s]+)\\?([bBqQ])\\?([^?]*)\\?="
        // Space between two encoded words is only there to fold the line.
        var text = header.replacingOccurrences(of: "\\?=\\s+=\\?", with: "?==?", options: .regularExpression)
        while let match = MailDates.matches(pattern, in: text).first, let range = Range(match.range, in: text) {
            let charset = MailDates.text(match, 1, text) ?? "", coded = MailDates.text(match, 3, text) ?? ""
            let data = MailDates.text(match, 2, text)?.lowercased() == "b" ? Data(base64Encoded: coded) : quoted(coded)
            let latin = charset.lowercased().contains("8859-1") || charset.lowercased().contains("1252")
            let words = data.flatMap { latin ? String(data: $0, encoding: .isoLatin1) : String(decoding: $0, as: UTF8.self) } ?? ""
            // What was coded can't bring another coded word with it, or a line of its own.
            text.replaceSubrange(range, with: words.replacingOccurrences(of: "=?", with: "").replacingOccurrences(of: "\n", with: " "))
        }
        return text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    private static func quoted(_ text: String) -> Data {
        var bytes: [UInt8] = []
        var rest = Array(text.utf8)[...]
        while let byte = rest.popFirst() {
            if byte == UInt8(ascii: "_") {
                bytes.append(UInt8(ascii: " "))
            } else if byte == UInt8(ascii: "="), rest.count >= 2, let value = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16) {
                bytes.append(value)
                rest = rest.dropFirst(2)
            } else {
                bytes.append(byte)
            }
        }
        return Data(bytes)
    }

    /// The words of an HTML message with its line breaks, for one sent with no plain text. Links,
    /// pictures, scripts and styles are left out: nothing in it is ever opened or fetched.
    static func words(inHTML html: String) -> String {
        var text = String(html.prefix(maxCharacters * 5))
        for (pattern, with) in [("(?is)<(script|style|head)\\b.*?</\\1\\s*>", " "), ("(?s)<!--.*?-->", " "), ("\\s+", " "),
                                ("(?i)<(br|/p|/div|/tr|/li|/h[1-6]|/table)\\b[^>]*>", "\n"), ("(?s)<[^>]*>", " ")] {
            text = text.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        return withoutEntities(text).split(whereSeparator: \.isNewline)
            .map { $0.replacingOccurrences(of: "[ \\t\\u00a0\\u200b\\u200c]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    static func withoutEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var text = text
        for match in MailDates.matches("&#(x?)([0-9a-f]{1,6});", in: text).reversed() {
            guard let range = Range(match.range, in: text), let digits = MailDates.text(match, 2, text),
                  let value = UInt32(digits, radix: MailDates.text(match, 1, text)?.isEmpty == false ? 16 : 10),
                  let scalar = UnicodeScalar(value) else { continue }
            text.replaceSubrange(range, with: String(Character(scalar)))
        }
        for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&pound;", "\u{00A3}"),
                                    ("&ndash;", "\u{2013}"), ("&mdash;", "\u{2013}"), ("&rsquo;", "\u{2019}"), ("&lsquo;", "\u{2018}"),
                                    ("&ldquo;", "\u{201C}"), ("&rdquo;", "\u{201D}"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text
    }
}
