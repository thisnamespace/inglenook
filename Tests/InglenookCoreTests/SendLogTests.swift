import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

/// Every send is in the Sent log before it goes, and its line then says how it ended (rule 1).
@Suite("The Sent log logs a send first, then how it ended")
struct SendLogTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func line(_ id: UUID = UUID(), at date: Date? = nil) -> EgressRecord {
        EgressRecord(id: id, date: date ?? start, host: "api.anthropic.com", purpose: "Ask", sources: [.calendar],
                     bytesSent: 900, outcome: .sending)
    }

    @Test func aLineIsWrittenAsItGoesThenSaysHowItEnded() {
        var vault = Vault()
        let id = UUID()
        vault.record(line(id))
        #expect(vault.ledger.first?.outcome == .sending)
        #expect(SendLog.outcomeText(vault.ledger[0], now: start.addingTimeInterval(5)) == "Sent, waiting for the answer")

        vault.finishSend(id, outcome: .answered, bytesSent: 950)
        #expect(vault.ledger.first?.outcome == .answered)
        #expect(vault.ledger.first?.bytesSent == 950)
        #expect(SendLog.outcomeText(vault.ledger[0]) == "Answered")
    }

    @Test func refusedFailedAndTimedOutAreToldApart() {
        #expect(SendOutcome.of(BrainError.provider(status: 401, message: "")) == .refused)
        #expect(SendOutcome.of(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)) == .timedOut)
        #expect(SendOutcome.of(NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)) == .failed)
        // The guard refuses before anything goes, so there is nothing to log.
        #expect(SendOutcome.of(NetworkGuardError.hostNotAllowed("example.com")) == nil)
        var vault = Vault()
        let id = UUID()
        vault.record(line(id))
        vault.finishSend(id, outcome: nil)
        #expect(vault.ledger.isEmpty)
        for outcome in SendOutcome.allCases where outcome != .sending {
            #expect(SendLog.outcomeText(EgressRecord(host: "h", purpose: "p", sources: [], bytesSent: 0, outcome: outcome)) != "Answered"
                    || outcome == .answered)
        }
    }

    @Test func aHandOverSaysSoAndNeverAnswered() {
        let line = EgressRecord(host: "claude.ai", purpose: "Continue in Claude", sources: [], bytesSent: 40, outcome: .handedOver)
        #expect(SendLog.outcomeText(line) == "Handed over to the app")
        #expect(Set(SendOutcome.allCases.map { SendLog.outcomeText(EgressRecord(host: "h", purpose: "p", sources: [], bytesSent: 0, outcome: $0)) }).count
            == SendOutcome.allCases.count)
    }

    @Test func aLineStillSendingLongAfterSaysNoAnswerCame() {
        let record = line()
        #expect(SendLog.outcomeText(record, now: start.addingTimeInterval(SendLog.noAnswerAfter + 1))
            == "No answer recorded: Inglenook closed before it came")
    }

    /// Locked while it was answered: the ending waits in memory, with no contents, for the next unlock.
    @Test func anEndingWhileLockedIsWrittenAtTheNextUnlock() {
        var vault = Vault()
        let before = UUID()
        vault.record(line(before))
        var held = UnloggedSends()
        held.finish(before, outcome: .timedOut)
        // A send that started while locked, such as a hand-over, and a skill's that names it.
        let during = UUID()
        held.add(EgressRecord(id: during, host: "api.openai.com", purpose: "Skill: Sam's swimming kit", sources: [],
                              bytesSent: 10, outcome: .sending, searches: ["swimming kit"]), plainPurpose: "Skills")
        held.finish(during, outcome: .answered, bytesSent: 12)
        #expect(held.records.first?.purpose == "Skills")
        #expect(held.records.first?.searches == nil)
        #expect(vault.ledger.first?.outcome == .sending)

        held.write(into: &vault)
        #expect(held.isEmpty)
        #expect(vault.ledger.first { $0.id == before }?.outcome == .timedOut)
        #expect(vault.ledger.first { $0.id == during }?.outcome == .answered)
        #expect(vault.ledger.first { $0.id == during }?.bytesSent == 12)
    }

    @Test func aLineSavedBeforeOutcomesReadsAsAnswered() throws {
        let old = #"{"id":"5B4B8D8C-1D0E-4B66-9C2A-3F1C7B0A9E11","date":0,"host":"api.anthropic.com","purpose":"Ask","sources":["calendar"],"bytesSent":3}"#
        let record = try JSONDecoder().decode(EgressRecord.self, from: Data(old.utf8))
        #expect(record.outcome == .answered)
        #expect(record.searches == nil)
    }

    @Test func clearingSaysWhen() {
        var vault = Vault()
        vault.record(line())
        #expect(SendLog.emptyText(clearedAt: vault.ledgerClearedAt) == "Nothing has been sent.")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        vault.clearLedger(at: start)
        #expect(vault.ledger.isEmpty)
        #expect(SendLog.emptyText(clearedAt: vault.ledgerClearedAt, calendar: calendar) == "Cleared on 15 January 2027. Nothing sent since.")
        #expect(SendLog.clearedText(vault.ledgerClearedAt, calendar: calendar) == "Cleared on 15 January 2027")
        // It belongs to this device, like the log: an encrypted copy doesn't carry it, nor clear it.
        #expect(vault.forAnotherDevice().ledgerClearedAt == nil)
        #expect(Vault().restoring(vault).ledgerClearedAt == nil)
        #expect(vault.restoring(Vault()).ledgerClearedAt == start)
        let back = try? JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back?.ledgerClearedAt == start)
    }

    // MARK: Web searches, word for word

    @Test func eachWebSearchIsReadFromTheReply() throws {
        let claude = #"""
        {"content":[{"type":"server_tool_use","name":"web_search","input":{"query":"Tesco baked beans 4 x 415g price"}},
          {"type":"web_search_tool_result","content":[]},
          {"type":"server_tool_use","name":"web_search","input":{"query":"Asda baked beans 4 x 415g price"}},
          {"type":"text","text":"PRICE|1|tesco|350|4 x 415 g"}],"stop_reason":"end_turn"}
        """#
        #expect(try PriceCheck.reply(from: Data(claude.utf8), kind: .claude).searches
            == ["Tesco baked beans 4 x 415g price", "Asda baked beans 4 x 415g price"])

        let openAI = #"""
        {"output":[{"type":"web_search_call","action":{"type":"search","query":"oat milk 1 l Sainsbury's"}},
          {"type":"web_search_call","action":{"type":"search","query":"oat milk 1 l Sainsbury's"}},
          {"type":"message","content":[{"type":"output_text","text":"PRICE|1|sainsburys|150|1 l"}]}]}
        """#
        #expect(try PriceCheck.reply(from: Data(openAI.utf8), kind: .openAI).searches == ["oat milk 1 l Sainsbury's"])

        let gemini = #"""
        {"candidates":[{"content":{"parts":[{"text":"PRICE|1|aldi|90|500 g"}]},
          "groundingMetadata":{"webSearchQueries":["Aldi spaghetti 500g price"]}}]}
        """#
        #expect(try PriceCheck.reply(from: Data(gemini.utf8), kind: .gemini).searches == ["Aldi spaghetti 500g price"])
    }

    @Test func searchWordsGoOnTheLineAndAreDroppedAfterThirtyDays() {
        var vault = Vault()
        let id = UUID()
        vault.record(line(id))
        vault.finishSend(id, outcome: .answered, searches: ["Tesco baked beans price"])
        vault.finishSend(id, outcome: .answered, searches: ["Tesco baked beans price", "Asda baked beans price"])
        #expect(vault.ledger.first?.searches == ["Tesco baked beans price", "Asda baked beans price"])
        vault.dropOldSearchText(now: start.addingTimeInterval(Double(SendLog.searchTextDays - 1) * 86_400))
        #expect(vault.ledger.first?.searches != nil)
        vault.dropOldSearchText(now: start.addingTimeInterval(Double(SendLog.searchTextDays + 1) * 86_400))
        #expect(vault.ledger.first?.searches == nil)
        #expect(vault.ledger.count == 1)
    }
}
