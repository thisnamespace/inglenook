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
                 unsubscribe: String? = nil, post: String? = nil) -> MailListMessage {
        MailListMessage(id: id, fromAddress: from, fromName: name, listID: list, listUnsubscribe: unsubscribe, listUnsubscribePost: post)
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
