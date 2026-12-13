import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The headers of one message that clean-up reads: who sent it and its mailing-list headers.
/// Never the subject or the body.
public struct MailListMessage: Sendable, Hashable, Identifiable {
    public var id: String
    public var fromAddress: String
    public var fromName: String?
    /// `List-Id`, if the message has one.
    public var listID: String?
    /// `List-Unsubscribe` and `List-Unsubscribe-Post`, as sent.
    public var listUnsubscribe: String?
    public var listUnsubscribePost: String?

    public init(id: String, fromAddress: String, fromName: String? = nil, listID: String? = nil,
                listUnsubscribe: String? = nil, listUnsubscribePost: String? = nil) {
        self.id = id
        self.fromAddress = fromAddress
        self.fromName = fromName
        self.listID = listID
        self.listUnsubscribe = listUnsubscribe
        self.listUnsubscribePost = listUnsubscribePost
    }
}

/// Mail from one mailing list or bulk sender, counted, for the Clean up screen.
public struct NewsletterGroup: Sendable, Equatable, Identifiable {
    /// The list's id, or the sender's address when it has none.
    public var id: String
    public var name: String
    public var fromAddress: String
    public var messageIDs: [String]
    /// Present only when the sender offers RFC 8058 one-click unsubscribe over HTTPS.
    public var unsubscribe: OneClickUnsubscribe?

    public var count: Int { messageIDs.count }
}

/// RFC 8058 one-click unsubscribe: one HTTPS POST to the sender's own address, with no cookies
/// and no credentials. Never `mailto:`, which would need Inglenook to send mail.
public struct OneClickUnsubscribe: Sendable, Hashable {
    public let url: URL

    public var host: String { url.host?.lowercased() ?? "" }

    /// The body RFC 8058 requires.
    public static let body = "List-Unsubscribe=One-Click"

    /// Reads the two headers. Nil unless `List-Unsubscribe-Post` is exactly the one-click value
    /// and `List-Unsubscribe` holds an `https` address with no user name or password in it.
    public init?(listUnsubscribe: String?, listUnsubscribePost: String?) {
        guard let post = listUnsubscribePost?.trimmingCharacters(in: .whitespacesAndNewlines),
              post.caseInsensitiveCompare(Self.body) == .orderedSame,
              let header = listUnsubscribe else { return nil }
        // The header is a list of addresses in angle brackets: <mailto:...>, <https://...>.
        var found: URL?
        var rest = Substring(header)
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let text = rest[rest.index(after: open)..<close].trimmingCharacters(in: .whitespacesAndNewlines)
            rest = rest[rest.index(after: close)...]
            guard let url = URL(string: text), url.scheme?.lowercased() == "https",
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { continue }
            found = url
            break
        }
        guard let found else { return nil }
        url = found
    }

    /// The one request: a POST with the fixed body, and nothing that identifies the user beyond
    /// what the sender put in its own address. No cookies are sent or kept.
    public func request() -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data(Self.body.utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpShouldHandleCookies = false
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return request
    }
}

public enum MailCleanUpError: Error, Equatable, Sendable {
    /// Archiving needs the mail source at Read and write.
    case needsReadWrite
    case nothingToArchive
}

/// Clean-up: group newsletters, archive them in batches the user approves, and unsubscribe.
/// It labels and archives. It never deletes.
public enum MailCleanUp {
    /// Gmail's `messages.batchModify` takes up to 1,000 ids a call.
    public static let batchSize = 1000
    /// The label archived mail gets, so the user can check it and delete it themselves.
    public static let noiseLabel = "Inglenook/Noise"

    /// Mailing-list mail grouped by its list, or by sender when it has no `List-Id`, with the
    /// most mail first. Mail with neither list header is left out: it isn't a newsletter.
    public static func groups(_ messages: [MailListMessage]) -> [NewsletterGroup] {
        var order: [String] = []
        var byKey: [String: NewsletterGroup] = [:]
        for message in messages {
            let listID = message.listID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            guard !listID.isEmpty || message.listUnsubscribe?.isEmpty == false else { continue }
            let address = message.fromAddress.lowercased()
            let key = listID.isEmpty ? address : listID
            if byKey[key] == nil {
                order.append(key)
                byKey[key] = NewsletterGroup(id: key, name: message.fromName ?? message.fromAddress, fromAddress: address, messageIDs: [])
            }
            byKey[key]?.messageIDs.append(message.id)
            if byKey[key]?.unsubscribe == nil {
                byKey[key]?.unsubscribe = OneClickUnsubscribe(listUnsubscribe: message.listUnsubscribe,
                                                              listUnsubscribePost: message.listUnsubscribePost)
            }
        }
        return order.compactMap { byKey[$0] }.sorted { ($1.count, $0.name.lowercased()) < ($0.count, $1.name.lowercased()) }
    }

    /// The ids split into calls Gmail accepts.
    public static func batches(_ ids: [String], size: Int = batchSize) -> [[String]] {
        guard size > 0 else { return [] }
        return stride(from: 0, to: ids.count, by: size).map { Array(ids[$0..<min($0 + size, ids.count)]) }
    }

    /// One approved batch: adds the label and takes the mail out of the inbox. Refused unless the
    /// mail source is at Read and write. Nothing is deleted.
    public static func archiveRequest(ids: [String], labelID: String, accessToken: String, access: AccessLevel) throws -> URLRequest {
        guard access >= .readWrite else { throw MailCleanUpError.needsReadWrite }
        guard !ids.isEmpty, ids.count <= batchSize else { throw MailCleanUpError.nothingToArchive }
        var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/batchModify")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: [String]] = ["ids": ids, "addLabelIds": [labelID], "removeLabelIds": ["INBOX"]]
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }
}

public enum OneOffAllowanceError: Error, Equatable, Sendable {
    case alreadyUsed
    case notTheApprovedRequest
}

/// Leave for one request to a host no manifest names: the one-click unsubscribe the user has just
/// confirmed on a sheet naming the host. It covers that one address, as a POST, once.
public struct OneOffAllowance: Sendable, Equatable {
    public let url: URL
    public private(set) var used = false

    public init(for unsubscribe: OneClickUnsubscribe) {
        url = unsubscribe.url
    }

    /// Checks the request is the one approved, and spends the allowance. A second call throws.
    public mutating func spend(on request: URLRequest) throws {
        guard !used else { throw OneOffAllowanceError.alreadyUsed }
        guard request.url == url, request.httpMethod == "POST", url.scheme?.lowercased() == "https",
              request.httpBody == Data(OneClickUnsubscribe.body.utf8),
              request.value(forHTTPHeaderField: "Authorization") == nil,
              request.value(forHTTPHeaderField: "Cookie") == nil else {
            throw OneOffAllowanceError.notTheApprovedRequest
        }
        used = true
    }
}
