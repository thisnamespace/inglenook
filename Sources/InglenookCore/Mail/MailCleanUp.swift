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
    /// Gmail's check on the sender. The way to unsubscribe is offered only when it passed.
    public var senderCheck: MailSenderCheck

    public init(id: String, fromAddress: String, fromName: String? = nil, listID: String? = nil,
                listUnsubscribe: String? = nil, listUnsubscribePost: String? = nil, senderCheck: MailSenderCheck = .notVerified) {
        self.id = id
        self.fromAddress = fromAddress
        self.fromName = fromName
        self.listID = listID
        self.listUnsubscribe = listUnsubscribe
        self.listUnsubscribePost = listUnsubscribePost
        self.senderCheck = senderCheck
    }
}

/// Mail from one mailing list or bulk sender, counted, for the Clean up screen.
public struct NewsletterGroup: Sendable, Equatable, Identifiable {
    /// The list's id, or the sender's address when it has none.
    public var id: String
    public var name: String
    public var fromAddress: String
    public var messageIDs: [String]
    /// Present only when the sender offers RFC 8058 one-click unsubscribe over HTTPS, and Gmail checked it.
    public var unsubscribe: OneClickUnsubscribe?
    /// The sender's own page for it, for one with no one-click. Inglenook never fetches it: the user's
    /// tap opens it in their browser.
    public var unsubscribePage: URL?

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
              let found = Self.address(in: listUnsubscribe) else { return nil }
        url = found
    }

    /// The first `https` address in a `List-Unsubscribe` header that is safe to go to: no user name or
    /// password in it, the usual port, and a public name. An email could otherwise have Inglenook call
    /// something on the home network, such as a router.
    static func address(in listUnsubscribe: String?) -> URL? {
        guard let header = listUnsubscribe else { return nil }
        // The header is a list of addresses in angle brackets: <mailto:...>, <https://...>.
        var rest = Substring(header)
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let text = rest[rest.index(after: open)..<close].trimmingCharacters(in: .whitespacesAndNewlines)
            rest = rest[rest.index(after: close)...]
            guard let url = URL(string: text), url.scheme?.lowercased() == "https",
                  let host = url.host, isPublic(host), url.user == nil, url.password == nil,
                  url.port == nil || url.port == 443 else { continue }
            return url
        }
        return nil
    }

    /// A name with a dot whose ending is made of letters: not a number, and not a name only a home
    /// network knows.
    static func isPublic(_ host: String) -> Bool {
        let parts = host.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty }), let ending = parts.last, ending.count >= 2,
              ending.allSatisfy({ $0.isLetter }) || ending.hasPrefix("xn--") else { return false }
        return !["local", "localhost", "lan", "home", "internal", "intranet", "corp", "private", "arpa", "test", "invalid"].contains(String(ending))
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
    /// How far back it looks, and at how many emails, newest first: each is a request of its own.
    public static let days = 30
    public static let most = 200
    /// What is still in the inbox. Starred mail is left out: the user marked it to keep.
    public static let query = "in:inbox newer_than:\(days)d -is:starred"

    /// The one change Inglenook makes in Gmail, for its approval choice. It is not in `ToolDescriptor.all`,
    /// so no brain, skill or AI app is told of it, and one that names it is refused (rule 4). Only the
    /// Clean up screen's own button uses it, and it always asks first.
    public static let archiveTool = "gmail.archive"
    public static let archiveSummary = "Archive newsletters"

    /// Why archiving can't go ahead, or nil when it may once the user has said yes to the batch.
    public static func refusal(policy: AccessPolicy, granted: AccessLevel) -> String? {
        let grant = policy.grant(for: .gmail)
        guard grant.access >= .readWrite, granted >= .readWrite else { return "Gmail is not set to allow this" }
        return grant.approval(for: archiveTool) == .never ? "Gmail is set to never allow this" : nil
    }

    /// "42 newsletters from 9 senders".
    public static func summary(_ groups: [NewsletterGroup]) -> String {
        let count = groups.reduce(0) { $0 + $1.count }
        return "\(count) newsletter\(count == 1 ? "" : "s") from \(groups.count) sender\(groups.count == 1 ? "" : "s")"
    }

    /// From a sender on the user's list, such as the school. Select all leaves it alone.
    public static func isFromKnownSender(_ group: NewsletterGroup, senders: [KnownSender]) -> Bool {
        let domain = SenderChecks.domain(of: group.fromAddress)
        return senders.contains { SenderChecks.belongs(domain, to: $0.domain) }
    }

    public static func emails(_ count: Int) -> String { "\(count) email\(count == 1 ? "" : "s")" }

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
            // Only from a sender Gmail checked: a forged one could point the way out anywhere.
            guard message.senderCheck == .passed else { continue }
            if byKey[key]?.unsubscribe == nil {
                byKey[key]?.unsubscribe = OneClickUnsubscribe(listUnsubscribe: message.listUnsubscribe,
                                                              listUnsubscribePost: message.listUnsubscribePost)
            }
            if byKey[key]?.unsubscribePage == nil {
                byKey[key]?.unsubscribePage = OneClickUnsubscribe.address(in: message.listUnsubscribe)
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
        try change(ids, adding: [labelID], removing: ["INBOX"], accessToken: accessToken, access: access)
    }

    /// Undo: the same emails go back in the inbox, and the label comes off.
    public static func undoRequest(ids: [String], labelID: String, accessToken: String, access: AccessLevel) throws -> URLRequest {
        try change(ids, adding: ["INBOX"], removing: [labelID], accessToken: accessToken, access: access)
    }

    private static func change(_ ids: [String], adding: [String], removing: [String], accessToken: String, access: AccessLevel) throws -> URLRequest {
        guard access >= .readWrite else { throw MailCleanUpError.needsReadWrite }
        guard !ids.isEmpty, ids.count <= batchSize else { throw MailCleanUpError.nothingToArchive }
        var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/batchModify")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: [String]] = ["ids": ids, "addLabelIds": adding, "removeLabelIds": removing]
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

    /// Spends the allowance on the approved request, and gives the guard to send it with: that one host.
    public mutating func networkGuard(spendingOn request: URLRequest) throws -> NetworkGuard {
        try spend(on: request)
        return NetworkGuard(allowing: Set([url.host?.lowercased()].compactMap { $0 }))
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
