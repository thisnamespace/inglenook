import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

@Suite("Mail clean-up")
struct MailCleanUpTests {
    /// Invented senders only.
    func message(_ id: String, from: String, name: String? = nil, list: String? = nil,
                 unsubscribe: String? = nil, post: String? = nil, check: MailSenderCheck = .passed) -> MailListMessage {
        MailListMessage(id: id, fromAddress: from, fromName: name, listID: list, listUnsubscribe: unsubscribe, listUnsubscribePost: post,
                        senderCheck: check)
    }

    let oneClick = "<mailto:leave@news.example.org>, <https://news.example.org/u/abc123>"

    @Test func newslettersAreGroupedByListWithTheMostMailFirst() {
        let groups = MailCleanUp.groups([
            message("1", from: "offers@shop.example.com", name: "The Shop", list: "<offers.shop.example.com>"),
            message("2", from: "news@news.example.org", name: "Garden News", unsubscribe: oneClick, post: "List-Unsubscribe=One-Click"),
            message("3", from: "OFFERS@shop.example.com", name: "The Shop", list: "<Offers.shop.example.com>"),
            message("4", from: "sam@family.example.net", name: "Sam")
        ])
        #expect(groups.map(\.name) == ["The Shop", "Garden News"])
        #expect(groups.map(\.count) == [2, 1])
        #expect(groups[0].messageIDs == ["1", "3"])
        #expect(groups[0].unsubscribe == nil)
        #expect(groups[1].unsubscribe?.host == "news.example.org")
    }

    @Test func aBatchIsNeverMoreThanGmailTakes() {
        let ids = (0..<2500).map(String.init)
        let batches = MailCleanUp.batches(ids)
        #expect(batches.map(\.count) == [1000, 1000, 500])
        #expect(batches.flatMap { $0 } == ids)
        #expect(MailCleanUp.batches([]).isEmpty)
    }

    @Test func archivingLabelsAndLeavesTheInboxAndIsRefusedBelowReadAndWrite() throws {
        #expect(throws: MailCleanUpError.needsReadWrite) {
            try MailCleanUp.archiveRequest(ids: ["1"], labelID: "Label_7", accessToken: "token", access: .read)
        }
        #expect(throws: MailCleanUpError.nothingToArchive) {
            try MailCleanUp.archiveRequest(ids: [], labelID: "Label_7", accessToken: "token", access: .readWrite)
        }
        let request = try MailCleanUp.archiveRequest(ids: ["1", "2"], labelID: "Label_7", accessToken: "token", access: .readWrite)
        #expect(request.url?.host == "gmail.googleapis.com")
        #expect(request.url?.path == "/gmail/v1/users/me/messages/batchModify")
        #expect(request.httpMethod == "POST")
        let data = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String]])
        #expect(body == ["ids": ["1", "2"], "addLabelIds": ["Label_7"], "removeLabelIds": ["INBOX"]])
        // Nothing in it deletes: no TRASH label and no delete call.
        #expect(!String(decoding: data, as: UTF8.self).contains("TRASH"))
    }

    @Test func oneClickNeedsThePostHeaderAndAnHTTPSAddress() {
        #expect(OneClickUnsubscribe(listUnsubscribe: oneClick, listUnsubscribePost: "List-Unsubscribe=One-Click")?.url.absoluteString
            == "https://news.example.org/u/abc123")
        // No post header: the link is a web page, not one-click.
        #expect(OneClickUnsubscribe(listUnsubscribe: oneClick, listUnsubscribePost: nil) == nil)
        // Never mailto, and never plain http.
        #expect(OneClickUnsubscribe(listUnsubscribe: "<mailto:leave@news.example.org>", listUnsubscribePost: "List-Unsubscribe=One-Click") == nil)
        #expect(OneClickUnsubscribe(listUnsubscribe: "<http://news.example.org/u/abc123>", listUnsubscribePost: "List-Unsubscribe=One-Click") == nil)
        // An address carrying a user name or password is refused.
        #expect(OneClickUnsubscribe(listUnsubscribe: "<https://user:pass@news.example.org/u>", listUnsubscribePost: "List-Unsubscribe=One-Click") == nil)
    }

    @Test func theUnsubscribePostMatchesRFC8058AndCarriesNoCredentials() throws {
        let unsubscribe = try #require(OneClickUnsubscribe(listUnsubscribe: oneClick, listUnsubscribePost: "list-unsubscribe=one-click"))
        let request = unsubscribe.request()
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == Data("List-Unsubscribe=One-Click".utf8))
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(!request.httpShouldHandleCookies)
    }

    /// An email could otherwise have Inglenook call something on the home network, such as a router.
    @Test(arguments: ["https://192.168.1.1/u", "https://[fe80::1]/u", "https://localhost/u", "https://router/u", "https://nas.local/u",
                      "https://printer.lan/u", "https://news.example.org:8443/u"])
    func anAddressThatIsNotAPublicOneIsNeverOffered(address: String) {
        #expect(OneClickUnsubscribe(listUnsubscribe: "<\(address)>", listUnsubscribePost: "List-Unsubscribe=One-Click") == nil)
        let groups = MailCleanUp.groups([message("1", from: "news@news.example.org", list: "<n>", unsubscribe: "<\(address)>")])
        #expect(groups.first?.unsubscribePage == nil)
    }

    @Test func onlyASenderGmailCheckedOffersAWayOut() {
        for check in [MailSenderCheck.failed, .notVerified] {
            let groups = MailCleanUp.groups([message("1", from: "news@news.example.org", unsubscribe: oneClick, post: "List-Unsubscribe=One-Click", check: check)])
            #expect(groups.count == 1)
            #expect(groups[0].unsubscribe == nil && groups[0].unsubscribePage == nil)
        }
        let page = MailCleanUp.groups([message("1", from: "news@news.example.org", unsubscribe: oneClick)])
        #expect(page.first?.unsubscribe == nil)
        #expect(page.first?.unsubscribePage?.host == "news.example.org")
    }

    @Test func undoPutsTheSameEmailsBack() throws {
        #expect(throws: MailCleanUpError.needsReadWrite) {
            try MailCleanUp.undoRequest(ids: ["1"], labelID: "Label_7", accessToken: "token", access: .read)
        }
        let request = try MailCleanUp.undoRequest(ids: ["1", "2"], labelID: "Label_7", accessToken: "token", access: .readWrite)
        let data = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String]])
        #expect(body == ["ids": ["1", "2"], "addLabelIds": ["INBOX"], "removeLabelIds": ["Label_7"]])
    }

    @Test func archivingNeedsTheGrantGooglesLeaveAndNoNever() {
        var policy = AccessPolicy()
        #expect(MailCleanUp.refusal(policy: policy, granted: .readWrite) != nil)
        policy.set(Grant(access: .read), for: .gmail)
        #expect(MailCleanUp.refusal(policy: policy, granted: .readWrite) != nil)
        policy.set(Grant(access: .readWrite), for: .gmail)
        #expect(MailCleanUp.refusal(policy: policy, granted: .read) != nil)
        #expect(MailCleanUp.refusal(policy: policy, granted: .readWrite) == nil)
        policy.set(Grant(access: .readWrite, approvals: [MailCleanUp.archiveTool: .never]), for: .gmail)
        #expect(MailCleanUp.refusal(policy: policy, granted: .readWrite) == "Gmail is set to never allow this")
    }

    /// Rule 4: it always asks, and no brain, skill or AI app can propose it.
    @Test func archivingCanNeverBeAllowedWithoutAskingAndIsNoBrainsTool() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, approvals: [MailCleanUp.archiveTool: .allowAndTell], cloudMayAct: true), for: .gmail)
        #expect(policy.grant(for: .gmail).approval(for: MailCleanUp.archiveTool) == .ask)
        #expect(ToolDescriptor.all.allSatisfy { $0.connector != .gmail })
        let action = ProposedAction(tool: MailCleanUp.archiveTool, arguments: ["ids": "1"])
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
            #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .denied("That isn't something Inglenook can do"))
        }
        // The choice is Gmail's alone.
        policy.set(Grant(access: .readWrite, approvals: [MailCleanUp.archiveTool: .never]), for: .calendar)
        #expect(policy.grant(for: .calendar).approvals.isEmpty)
    }

    @Test func theCountsAreInWordsAndTheSchoolIsLeftAlone() {
        let groups = MailCleanUp.groups([
            message("1", from: "news@riverside-school.example.com", list: "<weekly.riverside-school.example.com>"),
            message("2", from: "offers@shop.example.com", list: "<offers.shop.example.com>"),
            message("3", from: "offers@shop.example.com", list: "<offers.shop.example.com>")
        ])
        #expect(MailCleanUp.summary(groups) == "3 newsletters from 2 senders")
        let school = KnownSender(name: "Riverside School", domain: "riverside-school.example.com")
        #expect(groups.map { MailCleanUp.isFromKnownSender($0, senders: [school]) } == [false, true])
        #expect(MailCleanUp.emails(1) == "1 email")
    }

    @Test func theAllowancesGuardAllowsThatHostAlone() throws {
        let unsubscribe = try #require(OneClickUnsubscribe(listUnsubscribe: oneClick, listUnsubscribePost: "List-Unsubscribe=One-Click"))
        var allowance = OneOffAllowance(for: unsubscribe)
        let networkGuard = try allowance.networkGuard(spendingOn: unsubscribe.request())
        #expect(networkGuard.allowedHosts == ["news.example.org"])
        #expect(throws: OneOffAllowanceError.alreadyUsed) { _ = try allowance.networkGuard(spendingOn: unsubscribe.request()) }
    }

    @Test func theAllowanceCoversOneAddressOnce() throws {
        let unsubscribe = try #require(OneClickUnsubscribe(listUnsubscribe: oneClick, listUnsubscribePost: "List-Unsubscribe=One-Click"))
        var allowance = OneOffAllowance(for: unsubscribe)

        var elsewhere = unsubscribe.request()
        elsewhere.url = URL(string: "https://news.example.org/u/other")
        #expect(throws: OneOffAllowanceError.notTheApprovedRequest) { try allowance.spend(on: elsewhere) }
        var asGet = unsubscribe.request()
        asGet.httpMethod = "GET"
        #expect(throws: OneOffAllowanceError.notTheApprovedRequest) { try allowance.spend(on: asGet) }
        var withToken = unsubscribe.request()
        withToken.setValue("Bearer token", forHTTPHeaderField: "Authorization")
        #expect(throws: OneOffAllowanceError.notTheApprovedRequest) { try allowance.spend(on: withToken) }
        #expect(!allowance.used)

        try allowance.spend(on: unsubscribe.request())
        #expect(allowance.used)
        #expect(throws: OneOffAllowanceError.alreadyUsed) { try allowance.spend(on: unsubscribe.request()) }
    }

    @Test func theSendersHostIsNotOtherwiseAllowed() throws {
        let unsubscribe = try #require(OneClickUnsubscribe(listUnsubscribe: oneClick, listUnsubscribePost: "List-Unsubscribe=One-Click"))
        #expect(throws: (any Error).self) { try Vault.fresh.networkGuard.check(unsubscribe.url) }
    }
}
