import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

/// Every sender, address and message here is invented (AGENTS.md rule 7).
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func tokens(_ access: AccessLevel, refresh: String? = "invented-refresh") -> GoogleTokens {
    GoogleTokens(accessToken: "invented-access", refreshToken: refresh, expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
                 grantedScopes: Set(GoogleOAuth.scopes(for: access)))
}

@Suite("Gmail's requests and answers")
struct GmailAPITests {
    func items(_ request: URLRequest) -> [URLQueryItem] {
        request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
    }

    @Test func everyRequestIsAReadToGmailWithTheToken() throws {
        let requests = [GmailAPI.profile(accessToken: "t"), GmailAPI.labels(accessToken: "t"),
                        GmailAPI.list(query: "in:inbox", most: 25, accessToken: "t"),
                        try #require(GmailAPI.message("18c0ffee", .whole, accessToken: "t")),
                        try #require(GmailAPI.message("18c0ffee", .headers, accessToken: "t"))]
        for request in requests {
            #expect(request.url?.host == GmailAPI.host)
            #expect(request.url?.scheme == "https")
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        }
        #expect(ConnectorManifest.manifest(for: .gmail).hosts.contains(GmailAPI.host))
    }

    @Test func aSearchKeepsItsWordsWhole() {
        let query = "in:inbox newer_than:30d {from:a.example.com \"parents' evening\"} a+b&c"
        let request = GmailAPI.list(query: query, most: 25, accessToken: "t")
        #expect(items(request).first { $0.name == "q" }?.value == query)
        #expect(items(request).first { $0.name == "maxResults" }?.value == "25")
    }

    @Test func anIdThatIsNotOneGoesNowhere() {
        for id in ["", "../labels", "a/b", "a?x=1", String(repeating: "a", count: 65)] {
            #expect(GmailAPI.message(id, .whole, accessToken: "t") == nil, "\(id)")
        }
    }

    @Test func makingTheLabelNeedsReadAndWrite() throws {
        #expect(throws: MailCleanUpError.needsReadWrite) { try GmailAPI.makeLabel("Inglenook/Noise", accessToken: "t", access: .read) }
        let request = try GmailAPI.makeLabel("Inglenook/Noise", accessToken: "t", access: .readWrite)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/gmail/v1/users/me/labels")
    }

    /// `gmail.modify` would let an app send and bin. Nothing in Inglenook asks Gmail to do either.
    @Test func nothingAsksGmailToSendOrDelete() throws {
        for file in try RepositoryRulesTests.swiftFiles(in: ["Sources/InglenookCore/Mail", "Shared"]) {
            for word in ["messages/send", "/trash", "batchDelete", "\"TRASH\"", "gmail.send", "gmail.compose"] {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word)")
            }
        }
    }

    // MARK: Reading

    static func data(_ value: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: value) }

    static func coded(_ text: String) -> String { PKCE.base64URL(Data(text.utf8)) }

    @Test func aWholeMessageIsReadWithItsCheckAndWithoutItsAttachment() throws {
        let plain: [String: Any] = ["mimeType": "text/plain", "body": ["data": Self.coded("Sports day is on Friday 15 January at 13:30.")]]
        let html: [String: Any] = ["mimeType": "text/html", "body": ["data": Self.coded("<p>Sports day</p>")]]
        let letter: [String: Any] = ["mimeType": "text/plain", "filename": "letter.txt", "body": ["data": Self.coded("Attached words")]]
        let message = try GmailReader.message(from: Self.data([
            "id": "18c0ffee", "internalDate": "1799000000000", "snippet": "Sports day &amp; picnic",
            "payload": [
                "mimeType": "multipart/mixed",
                "headers": [["name": "from", "value": "\"Riverside School\" <office@riverside-school.example.com>"],
                            ["name": "Subject", "value": "Sports day"], ["name": "Reply-To", "value": "Office <office@riverside-school.example.com>"],
                            ["name": "Authentication-Results", "value": "mx.google.com; dmarc=pass header.from=riverside-school.example.com"]],
                "parts": [letter, ["mimeType": "multipart/alternative", "parts": [plain, html]] as [String: Any]]
            ] as [String: Any]
        ]))
        #expect(message.fromAddress == "office@riverside-school.example.com")
        #expect(message.fromName == "Riverside School")
        #expect(message.subject == "Sports day")
        #expect(message.snippet == "Sports day & picnic")
        #expect(message.body == "Sports day is on Friday 15 January at 13:30.")
        #expect(message.html == "<p>Sports day</p>")
        #expect(message.senderCheck == .passed)
        #expect(message.replyTo == "office@riverside-school.example.com")
        #expect(message.date == Date(timeIntervalSince1970: 1_799_000_000))
    }

    @Test func htmlAloneIsReadAsWordsWithNothingOpened() throws {
        let html = "<html><head><style>p { color: red }</style></head><body><p>Year&nbsp;3 trip</p><p>Friday 15 January<br>09:15 &#8211; 15:00</p>"
            + "<a href=\"https://example.com/pay\">Pay</a><script>go()</script></body></html>"
        let words = GmailReader.words(inHTML: html)
        #expect(words == "Year 3 trip\nFriday 15 January\n09:15 \u{2013} 15:00\nPay")
    }

    @Test func aNameCannotHideTheAddress() {
        let forged = GmailReader.sender("\"office@riverside-school.example.com <office@riverside-school.example.com>\" <x@elsewhere.example>")
        #expect(forged.address == "x@elsewhere.example")
        let bare = GmailReader.sender("gran@family.example.net")
        #expect(bare.address == "gran@family.example.net" && bare.name == nil)
    }

    @Test func codedHeadersAreRead() {
        #expect(GmailReader.decoded("=?UTF-8?Q?Parents=E2=80=99_evening?=") == "Parents\u{2019} evening")
        #expect(GmailReader.decoded("=?utf-8?B?U3BvcnRz?=\r\n =?utf-8?B?IGRheQ==?=") == "Sports day")
        #expect(GmailReader.decoded("=?ISO-8859-1?Q?Caf=E9?= at 3") == "Caf\u{00E9} at 3")
        #expect(GmailReader.decoded("Sports day") == "Sports day")
    }

    @Test func cleanUpReadsOnlyTheHeaders() throws {
        let message = try GmailReader.listMessage(from: Self.data([
            "id": "m1", "snippet": "Never read",
            "payload": ["headers": [["name": "From", "value": "Garden News <news@garden-news.example.org>"],
                                    ["name": "List-ID", "value": "<news.garden-news.example.org>"],
                                    ["name": "Authentication-Results", "value": "mx.google.com; dmarc=fail header.from=garden-news.example.org"]]] as [String: Any]
        ]))
        #expect(message.listID == "<news.garden-news.example.org>")
        #expect(message.senderCheck == .failed)
        #expect(message.fromName == "Garden News")
    }

    @Test func listsLabelsAndTheAccountAreRead() throws {
        let list = try GmailReader.ids(from: Self.data(["messages": [["id": "a1", "threadId": "t"], ["id": "../x"]], "nextPageToken": "n"]))
        #expect(list.ids == ["a1"])
        #expect(list.nextPage == "n")
        #expect(try GmailReader.ids(from: Self.data(["resultSizeEstimate": 0])).ids.isEmpty)
        let labels = try Self.data(["labels": [["id": "Label_9", "name": "inglenook/noise"]]])
        #expect(try GmailReader.labelID(named: MailCleanUp.noiseLabel, in: labels) == "Label_9")
        #expect(try GmailReader.labelID(named: "Other", in: labels) == nil)
        #expect(try GmailReader.address(fromProfile: Self.data(["emailAddress": "robin@example.com"])) == "robin@example.com")
        #expect(throws: MailProblem.unreadable) { _ = try GmailReader.ids(from: Data("<html>".utf8)) }
    }
}

@Suite("The Gmail sign-in")
struct MailAccountTests {
    static let client = GoogleClient(clientID: "000000000000-inglenookexample.apps.googleusercontent.com")

    @Test func aBuildWithNoClientIdIsNotSetUp() {
        for setting in [nil, "", "  ", "$(INGLENOOK_GMAIL_CLIENT_ID)", ".apps.googleusercontent.com", "a b.apps.googleusercontent.com", "example.com"] {
            #expect(GoogleClient.inBuild(setting) == nil, "\(setting ?? "nil")")
        }
        #expect(GoogleClient.inBuild(" \(Self.client.clientID)\n") == Self.client)
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .readWrite), for: .gmail)
        #expect(vault.mailState(client: nil) == .notSetUp)
        #expect(MailState.notSetUp.rowValue == "Not set up in this build")
    }

    /// The repository is public, and the id is the owner's.
    @Test func noClientIdIsInTheProject() throws {
        for name in ["project.yml", "Config/Signing.xcconfig", "Config/Local.xcconfig.example"] {
            let text = try String(contentsOf: RepositoryRulesTests.repo.appendingPathComponent(name), encoding: .utf8)
            #expect(!text.contains("apps.googleusercontent.com"), "\(name)")
        }
    }

    @Test func aFreshInstallCanReachNothingOfGoogles() {
        let vault = Vault.fresh
        #expect(vault.mail == MailAccount.none)
        #expect(vault.mailState(client: Self.client) == .off)
        #expect(vault.mailGuard.allowedHosts.isEmpty)
        #expect(GoogleOAuth.signInGuard(for: .off).allowedHosts.isEmpty)
    }

    @Test func signingInReachesTheSignInAndNoMail() {
        #expect(GoogleOAuth.signInGuard(for: .read).allowedHosts == ["accounts.google.com", "oauth2.googleapis.com"])
        #expect(GoogleOAuth.signOutGuard.allowedHosts == ["oauth2.googleapis.com"])
    }

    @Test func theStateFollowsTheGrantAndTheSignIn() {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .gmail)
        #expect(vault.mailState(client: Self.client) == .signInAgain)
        _ = vault.mail.signIn(tokens(.read))
        #expect(vault.mailState(client: Self.client) == .on)
        #expect(vault.mailGuard.allowedHosts == Set(ConnectorManifest.manifest(for: .gmail).hosts))
        // Read and write chosen, and Google agreed to reading alone.
        vault.policy.set(Grant(access: .readWrite), for: .gmail)
        #expect(vault.mailAccess == .read)
        _ = vault.mail.signIn(tokens(.readWrite))
        #expect(vault.mailAccess == .readWrite)
        vault.mail.endedElsewhere()
        #expect(vault.mailState(client: Self.client) == .signInAgain)
        #expect(!vault.mail.isSignedIn)
    }

    @Test func aSignInWithNoTokenOrNoLeaveKeepsNothing() {
        var account = MailAccount.none
        let withNoToken = account.signIn(tokens(.read, refresh: nil)), withNoLeave = account.signIn(tokens(.off))
        #expect(!withNoToken && !withNoLeave)
        #expect(account == MailAccount.none)
        let signedIn = account.signIn(tokens(.read))
        #expect(signedIn && account.isSignedIn)
    }

    @Test func signingOutDeletesTheTokenAndTheIdsAndKeepsTheSenders() throws {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .gmail)
        _ = vault.mail.signIn(tokens(.read))
        vault.mail.setAddress("robin@example.com")
        try vault.mail.add(MailSender(name: "Riverside School", domain: "riverside-school.example.com"))
        vault.markMailHandled("m1")
        vault.signOutOfMail()
        #expect(!vault.mail.isSignedIn && vault.mail.address.isEmpty && vault.handledMailIDs.isEmpty)
        #expect(vault.policy.grant(for: .gmail).access == .off)
        #expect(vault.mail.senders.count == 1)
        let saved = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(!saved.contains("invented-refresh"))
    }

    @Test func theAccessTokenIsNeverInTheVault() throws {
        var vault = Vault.fresh
        _ = vault.mail.signIn(tokens(.read))
        let saved = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(saved.contains("invented-refresh") && !saved.contains("invented-access"))
    }

    @Test func anOlderVaultOpensWithNoSignIn() throws {
        var vault = Vault.fresh
        _ = vault.mail.signIn(tokens(.read))
        let key = VaultCrypto.newKey()
        #expect(try VaultCrypto.open(VaultCrypto.seal(vault, key: key), key: key).mail == vault.mail)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        object.removeValue(forKey: "mail")
        let older = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(older.mail == MailAccount.none)
        // One with fields missing, or a sender this build can't read, opens with the rest.
        object["mail"] = ["refreshToken": "kept", "senders": [["name": "No domain"]]] as [String: Any]
        let partial = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(partial.mail.isSignedIn && partial.mail.senders.isEmpty && partial.mail.granted == .off)
    }

    @Test func anEncryptedCopyCarriesTheSendersAndNeverTheSignIn() throws {
        var vault = Vault.fresh
        _ = vault.mail.signIn(tokens(.read))
        vault.mail.setAddress("robin@example.com")
        try vault.mail.add(MailSender(name: "Riverside School", domain: "riverside-school.example.com"))
        let copy = vault.forAnotherDevice()
        #expect(!copy.mail.isSignedIn && copy.mail.address.isEmpty && copy.mail.senders == vault.mail.senders)
        // A copy that did hold one can't bring it in, and this device's own stays.
        #expect(!Vault.fresh.restoring(vault).mail.isSignedIn)
        #expect(vault.restoring(Vault.fresh).mail.isSignedIn)
    }

    // MARK: Senders

    @Test func aSenderIsReadFromANameAndAnAddress() throws {
        let sender = try MailSender.read("Riverside School, office@Riverside-School.example.com")
        #expect(sender.name == "Riverside School" && sender.domain == "riverside-school.example.com" && !sender.learned)
        let first = try MailSender.read("hello@otters.example.org Otters Swimming")
        #expect(first.name == "Otters Swimming" && first.domain == "otters.example.org")
        #expect(try MailSender.read("otters.example.org").name == "otters.example.org")
        #expect(throws: MailSender.Problem.noAddress) { try MailSender.read("Riverside School") }
        // Anyone can have an address there, so it would make a stranger a known sender.
        #expect(throws: MailSender.Problem.sharedService("gmail.com")) { try MailSender.read("Gran, gran@gmail.com") }
    }

    @Test func aSenderIsAddedOnce() throws {
        var account = MailAccount.none
        let school = MailSender(name: "Riverside School", domain: "riverside-school.example.com")
        try account.add(school)
        #expect(throws: MailSender.Problem.alreadyThere) { try account.add(MailSender(name: "School", domain: "riverside-school.example.com")) }
        account.removeSender(school.id)
        #expect(account.senders.isEmpty)
    }

    func suggestion(from address: String, check: MailSenderCheck = .passed, warnings: [SenderWarning] = []) -> MailSuggestion {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return MailSuggestion(draft: EventDraft(title: "Club gala", start: start, end: start.addingTimeInterval(3600)),
                              provenance: MailProvenance(messageID: "m1", fromAddress: address, senderCheck: check, snippet: "", warnings: warnings))
    }

    /// Rule 6: learned only under Email's switch, which starts at Ask me, and only on a yes.
    @Test func aSenderIsOfferedOnlyWhenCheckedAndOnlyWhileLearningIsOn() throws {
        var account = MailAccount.none
        let good = suggestion(from: "hello@otters.example.org")
        let offered = try #require(account.senderToOffer(after: good, name: "Otters Swimming", learning: LearningSettings.standard.mode(for: .email)))
        #expect(offered.domain == "otters.example.org" && offered.learned)
        #expect(offered.provenance == "Added after you added a date from an email")
        #expect(account.senderToOffer(after: good, name: nil, learning: .off) == nil)
        #expect(account.senderToOffer(after: suggestion(from: "hello@otters.example.org", check: .notVerified), name: nil, learning: .askMe) == nil)
        #expect(account.senderToOffer(after: suggestion(from: "hello@otters.example.org", warnings: [.replyToDiffers(replyTo: "x@elsewhere.example")]),
                                      name: nil, learning: .askMe) == nil)
        #expect(account.senderToOffer(after: suggestion(from: "gran@gmail.com"), name: "Gran", learning: .askMe) == nil)
        try account.add(offered)
        #expect(account.senderToOffer(after: good, name: nil, learning: .askMe) == nil)
    }

    // MARK: When it goes wrong

    @Test func whatWentWrongIsSaidPlainly() {
        #expect(MailProblem(BrainError.provider(status: 400, message: #"{"error": "invalid_grant"}"#)) == .signedOutByGoogle)
        #expect(MailProblem(BrainError.provider(status: 401, message: "")) == .signedOutByGoogle)
        #expect(MailProblem(BrainError.provider(status: 403, message: "rateLimitExceeded")) == .busy)
        #expect(MailProblem(BrainError.provider(status: 404, message: "")) == .refused(404))
        #expect(MailProblem(GoogleOAuthError.provider("access_denied")) == .cancelled)
        #expect(MailProblem(NetworkGuardError.noHost) == .off)
        #expect(MailProblem(URLError(.timedOut)) == .noAnswer)
        #expect(MailProblem(MailProblem.busy) == .busy)
        #expect(MailProblem.signedOutByGoogle.message.contains("Sign in again"))
    }

    @Test func aTokenIsRenewedAMinuteEarly() {
        let end = tokens(.read).expiresAt
        #expect(tokens(.read).isFresh(at: end.addingTimeInterval(-120)))
        #expect(!tokens(.read).isFresh(at: end.addingTimeInterval(-30)))
    }
}

@Suite("Looking for dates in email")
struct MailLookTests {
    static let school = KnownSender(name: "Riverside School", domain: "riverside-school.example.com")

    func find(_ id: String, _ title: String, at start: Double = 1_800_000_000, check: MailSenderCheck = .passed, warnings: [SenderWarning] = []) -> MailFind {
        let date = Date(timeIntervalSince1970: start)
        return MailFind(suggestion: MailSuggestion(draft: EventDraft(title: title, start: date, end: date.addingTimeInterval(3600)),
                                                   provenance: MailProvenance(messageID: id, fromAddress: "office@riverside-school.example.com",
                                                                              senderCheck: check, snippet: "", warnings: warnings)))
    }

    @Test func onlyMatchingMailInTheInboxIsAskedFor() {
        let queries = MailLook.queries(senders: [Self.school])
        #expect(queries.count == 2)
        #expect(queries[0] == "in:inbox newer_than:30d {from:riverside-school.example.com}")
        #expect(queries[1].hasPrefix("in:inbox newer_than:30d -category:promotions -category:social {"))
        for word in MailDates.keywords { #expect(queries[1].contains("\"\(word)\""), "\(word)") }
        #expect(MailLook.queries(senders: []).count == 1)
        // A name with search words in it is never put in.
        #expect(MailLook.queries(senders: [KnownSender(name: "x", domain: "a.example} OR in:anywhere")]).count == 1)
    }

    @Test func eachEmailIsReadOnceAndNoneDealtWithBefore() {
        #expect(MailLook.toRead([["a", "b"], ["b", "c", "d"]], handled: ["c"]) == ["a", "b", "d"])
        #expect(MailLook.toRead([(0..<60).map { "m\($0)" }], handled: []).count == MailLook.most)
    }

    @Test func itLooksEveryHalfHourAtMost() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(MailLook.isDue(last: nil, now: now))
        #expect(!MailLook.isDue(last: now.addingTimeInterval(-60), now: now))
        #expect(MailLook.isDue(last: now.addingTimeInterval(-1800), now: now))
    }

    @Test func theSameDateTwiceIsOneFindThatSettlesBoth() {
        var finds = MailLook.adding(find("later", "Sports day", at: 1_800_100_000), to: [])
        finds = MailLook.adding(find("m1", "Sports day"), to: finds)
        finds = MailLook.adding(find("m2", "Sports Day!"), to: finds)
        #expect(finds.map(\.id) == ["m1", "later"])
        #expect(finds[0].messageIDs == ["m1", "m2"])
    }

    @Test func aForgedCopyNeverStandsInForTheRealOne() {
        let forged = find("bad", "Sports day", check: .failed, warnings: [.failedCheck])
        let finds = MailLook.adding(find("good", "Sports day"), to: [forged])
        #expect(finds.count == 1)
        #expect(finds[0].suggestion.provenance.messageID == "good")
        #expect(Set(finds[0].messageIDs) == ["good", "bad"])
        let other = MailLook.adding(forged, to: [find("good", "Sports day")])
        #expect(other[0].suggestion.provenance.messageID == "good")
    }

    @Test func aFindCannotBeKept() {
        #expect(!(MailFind.self is any Encodable.Type))
    }
}

@Suite("Questions about email")
struct MailQuestionTests {
    static let school = KnownSender(name: "Riverside School", domain: "riverside-school.example.com")

    @Test(arguments: [
        ("Has the school emailed about the trip?", "the school", "the trip"),
        ("has the school emailed me about the trip yet", "the school", "the trip"),
        ("Did Gran email?", "gran", nil),
        ("Is there an email from the school about sports day?", "the school", "sports day"),
        ("Any emails from Otters Swimming?", "otters swimming", nil),
        ("Have we had an email from the dentist?", "the dentist", nil),
        ("Are there any emails about the farm trip?", nil, "the farm trip"),
        ("Did I get an email about the trip?", nil, "the trip"),
        ("Has anyone emailed about the party?", nil, "the party"),
        ("When did the school email about the trip?", "the school", "the trip")
    ] as [(String, String?, String?)])
    func aQuestionIsRead(text: String, who: String?, about: String?) {
        #expect(MailQuestion.read(text) == MailQuestion(who: who, about: about), "\(text)")
    }

    @Test(arguments: ["Email Gran about Sunday", "What's on this week?", "Has anyone emailed?", "Clean up my email", "Has the school rung about the trip?",
                      "Did you email the school about the trip?", "Remind me to email the school about the trip"])
    func otherQuestionsAreLeftAlone(text: String) {
        #expect(MailQuestion.read(text) == nil, "\(text)")
    }

    @Test func theSearchUsesTheSendersListAndPlainWordsOnly() {
        let trip = MailQuestion(who: "the school", about: "the trip")
        #expect(trip.query(senders: [Self.school]) == "newer_than:30d {from:riverside-school.example.com from:(school)} \"trip\"")
        #expect(trip.query(senders: []) == "newer_than:30d {from:(school)} \"trip\"")
        #expect(MailQuestion(about: "the").query(senders: []) == nil)
        let sly = MailQuestion.read("Any emails from gran} in:anywhere {x?")
        #expect(sly?.query(senders: [])?.contains("in:anywhere") != true)
    }

    func message(_ id: String, _ subject: String, from address: String = "office@riverside-school.example.com", check: MailSenderCheck = .passed,
                 at date: Double = 1_800_000_000) -> MailSummary {
        MailSummary(id: id, fromAddress: address, fromName: "Riverside School", subject: subject, date: Date(timeIntervalSince1970: date),
                    snippet: "", senderCheck: check)
    }

    @Test func theAnswerSaysWhoWhenAndWhat() {
        let question = MailQuestion(who: "the school", about: "the trip")
        let words = MailAnswer.words(question, found: [message("1", "Year 3 trip")], senders: [Self.school], calendar: utc)
        #expect(words == "Yes, one email from the school about the trip.\nFriday 15 January, Riverside School <office@riverside-school.example.com>: \u{201C}Year 3 trip\u{201D}.")
        #expect(MailAnswer.words(question, found: [], senders: [], calendar: utc)
            == "No email from the school about the trip in the last 30 days that Inglenook can see.")
    }

    @Test func aForgedSenderIsWarnedAboutAndACodeIsNeverReadOut() {
        let question = MailQuestion(who: "the school")
        let forged = message("1", "Trip money", from: "office@riverside-schoo1.example.com", check: .failed)
        #expect(MailAnswer.words(question, found: [forged], senders: [Self.school], calendar: utc).contains("Take care:"))
        let code = message("2", "Your one-time passcode is 482913", from: "no-reply@puffin-bank.example.com")
        let words = MailAnswer.words(question, found: [code], senders: [], calendar: utc)
        #expect(!words.contains("482913") && words.contains("security message"))
    }

    /// An answer from an email is left out of what a lock keeps, as one with Health's figures is.
    @Test func aTurnMarkedPrivateIsNotKept() {
        let kept = KeptThread(touchedAt: Date(), exchanges: [KeptExchange(question: "Has the school emailed?", reply: "Yes, one email.", sawHealth: true)])
        #expect(kept.exchanges.isEmpty)
    }
}
