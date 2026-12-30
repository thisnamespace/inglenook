#if DEBUG
import Foundation
import InglenookCore

/// A pretend mailbox for a UI test, which signs in to nothing and contacts nothing. Every sender, name and
/// message in it is invented (rule 7). It answers the app's own requests in the shape Gmail does, once the
/// network guard has let them by, so the reading, the checks and the clean-up are the real ones.
///
/// "-InglenookUITestMode -InglenookSeedMail" opens the throwaway vault with Gmail at Read only, signed in, and
/// Riverside School on the list of senders. A word after the flag changes it: `readwrite` for Read and write,
/// `empty` for a mailbox with nothing in it, `ended` for a sign-in Google has ended, `days` for two emails about what is in the calendar (`DaysSeed`), `off` for Gmail off in a
/// build that is set up. With "-InglenookOpenSettings" `maildates`, `mailcleanup` or `gmail` it opens there.
@MainActor
enum MailSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedMail")
    private static var kind: String {
        guard let flag = arguments.firstIndex(of: "-InglenookSeedMail"), flag + 1 < arguments.count else { return "" }
        return arguments[flag + 1]
    }

    /// Stands in for the build's client id. It is not one, and nothing is ever sent with it.
    static let client = GoogleClient(clientID: "pretend-mailbox")

    static func tokens(for access: AccessLevel) -> GoogleTokens {
        GoogleTokens(accessToken: "pretend", refreshToken: "pretend", expiresAt: .distantFuture,
                     grantedScopes: Set(GoogleOAuth.scopes(for: access)))
    }

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        guard kind != "off" else { return vault }
        let access: AccessLevel = kind == "readwrite" ? .readWrite : .read
        vault.policy.set(Grant(access: access), for: .gmail)
        _ = vault.mail.signIn(tokens(for: access))
        vault.mail.setAddress("robin@example.com")
        try? vault.mail.add(MailSender(name: "Riverside School", domain: "riverside-school.example.com"))
        if kind == "ended" { vault.mail.endedElsewhere() }
        return vault
    }

    // MARK: What is in it

    private struct Message {
        let id: String
        let name: String
        let address: String
        let subject: String
        var body = ""
        var passed = true
        var list: String?
        var unsubscribe: String?
        var oneClick = false
    }

    private static func day(_ ahead: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        return formatter.string(from: Calendar.current.date(byAdding: .day, value: ahead, to: Date()) ?? Date())
    }

    /// One the school sent, one that only says it is the school, something to hand in, and a one-time code,
    /// which is never read for a date.
    private static let letters: [Message] = [
        Message(id: "m-trip", name: "Riverside School", address: "office@riverside-school.example.com", subject: "Year 3 trip to the farm",
                body: "Dear families,\nThe trip is on \(day(12)), from 09:15 to 15:00.\nPlease send a packed lunch."),
        Message(id: "m-forged", name: "Riverside School", address: "office@riverside-schoo1.example.com", subject: "Sports day has moved",
                body: "Sports day is now on \(day(15)) at 13:30.\nPay for your place with the link below.", passed: false),
        Message(id: "m-gala", name: "Otters Swimming", address: "hello@otters-swimming.example.org", subject: "Club gala entries",
                body: "Send us your entry by \(day(9)).\nThe gala is later in the term."),
        Message(id: "m-code", name: "Puffin Bank", address: "no-reply@puffin-bank.example.com", subject: "Your one-time passcode",
                body: "Your one-time passcode for your appointment on \(day(2)) is 482913. Never share it.")
    ]

    /// What a class asks people to wear, and a visit whose time has changed.
    private static let dayLetters: [Message] = [
        Message(id: "m-ballet", name: "Riverside School", address: "office@riverside-school.example.com", subject: "Dress-up day at ballet",
                body: "Our dress-up day is on \(day(1)).\nPlease wear a fairy outfit.\nPlease bring a drink and £2 for the raffle."),
        Message(id: "m-museum", name: "Riverside School", address: "office@riverside-school.example.com", subject: "Science Museum booking",
                body: "Your new slot is on \(day(3)) at 10:30.\nPlease arrive 15 minutes before.")
    ]

    private static let newsletters: [Message] = {
        var all: [Message] = []
        for number in 1...9 {
            all.append(Message(id: "m-beanco-\(number)", name: "Beanco Offers", address: "offers@beanco.example.com", subject: "Beans for less",
                               list: "<offers.beanco.example.com>", unsubscribe: "<https://beanco.example.com/leave>"))
        }
        for number in 1...6 {
            all.append(Message(id: "m-garden-\(number)", name: "Garden News", address: "news@garden-news.example.org", subject: "In the garden",
                               list: "<news.garden-news.example.org>", unsubscribe: "<https://garden-news.example.org/u/pretend>", oneClick: true))
        }
        for number in 1...2 {
            all.append(Message(id: "m-weekly-\(number)", name: "Riverside School", address: "news@riverside-school.example.com", subject: "The week at Riverside",
                               list: "<weekly.riverside-school.example.com>", unsubscribe: "<https://riverside-school.example.com/leave>", oneClick: true))
        }
        return all
    }()

    /// The ids taken out of the inbox since the app was started.
    private static var archived: Set<String> = []

    // MARK: Its answers

    static func answer(to request: URLRequest, networkGuard: NetworkGuard) throws -> Data {
        guard let url = request.url else { throw NetworkGuardError.noHost }
        try networkGuard.check(url)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value ?? ""
        switch url.lastPathComponent {
        case "profile":
            return try json(["emailAddress": "robin@example.com"])
        case "labels":
            return try json(request.httpMethod == "POST" ? ["id": "Label_1"] : ["labels": [["id": "INBOX", "name": "INBOX"]]])
        case "batchModify":
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: [String]] ?? [:]
            let ids = Set(body["ids"] ?? [])
            if body["removeLabelIds"]?.contains("INBOX") == true { archived.formUnion(ids) } else { archived.subtract(ids) }
            return Data()
        case "messages":
            return try json(["messages": found(query).map { ["id": $0.id] }])
        default:
            guard let message = (letters + dayLetters + newsletters).first(where: { $0.id == url.lastPathComponent }) else {
                throw BrainError.provider(status: 404, message: "Not found")
            }
            return try json(whole(message))
        }
    }

    private static func found(_ query: String) -> [Message] {
        guard kind != "empty" else { return [] }
        if query.contains("-is:starred") { return newsletters.filter { !archived.contains($0.id) } }
        if query.contains("in:inbox") { return kind == "days" ? dayLetters : letters }
        return query.contains("\"trip\"") ? letters.filter { $0.id == "m-trip" } : []
    }

    private static func json(_ value: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: value) }

    private static func whole(_ message: Message) -> [String: Any] {
        let domain = message.address.split(separator: "@").last.map(String.init) ?? ""
        var headers = [["name": "From", "value": "\(message.name) <\(message.address)>"], ["name": "Subject", "value": message.subject],
                       ["name": "Authentication-Results", "value": "mx.google.com; dmarc=\(message.passed ? "pass" : "fail") header.from=\(domain)"]]
        if let list = message.list { headers.append(["name": "List-Id", "value": list]) }
        if let unsubscribe = message.unsubscribe { headers.append(["name": "List-Unsubscribe", "value": unsubscribe]) }
        if message.oneClick { headers.append(["name": "List-Unsubscribe-Post", "value": OneClickUnsubscribe.body]) }
        let sent = Date().addingTimeInterval(-2 * 86_400).timeIntervalSince1970 * 1000
        return ["id": message.id, "internalDate": String(Int(sent)), "snippet": message.body.replacingOccurrences(of: "\n", with: " "),
                "payload": ["mimeType": "text/plain", "headers": headers,
                            "body": ["data": PKCE.base64URL(Data(message.body.utf8))]] as [String: Any]]
    }
}
#endif
