import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

// The everyday lane's request, the reply as it streams and the answer's layout (Michael, 31 Dec 2026). Every line of the
// stream is written by hand, and everything here is invented (rule 7).

private func body(_ request: URLRequest) throws -> [String: Any] {
    let sent = try #require(request.httpBody)
    return try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
}

private let atNoon = ShieldFamily.now

@Suite("Everyday questions: what is sent")
struct EverydayRequestTests {
    private let history = [ConversationTurn(role: .user, text: "How do I make pancakes?"),
                           ConversationTurn(role: .assistant, text: "Whisk flour, egg and milk.")]

    private func make(model: String = "claude-sonnet-5-6", searches: Int = 3) throws -> URLRequest {
        let system = EverydayRequest.system(web: searches > 0, spoken: false, now: atNoon, timeZone: TimeZone(identifier: "UTC")!)
        return try EverydayRequest.make(model: model, apiKey: "test-key", system: system, history: history,
                                        question: "Which one?", searches: searches)
    }

    @Test func theBodyCarriesTheTalkAndNothingElse() throws {
        let sent = try body(try make())
        #expect(Set(sent.keys) == ["model", "max_tokens", "stream", "system", "messages", "tools"])
        let messages = try #require(sent["messages"] as? [[String: Any]])
        let words = messages.compactMap { $0["content"] as? String }
        #expect(words == ["How do I make pancakes?", "Whisk flour, egg and milk.", "Which one?"])
        let roles = messages.compactMap { $0["role"] as? String }
        #expect(roles == ["user", "assistant", "user"])
        let tools = try #require(sent["tools"] as? [[String: Any]])
        let names = tools.compactMap { $0["name"] as? String }
        // Claude's own two tools, and none that could change anything.
        #expect(names == ["web_search", "web_fetch"])
    }

    @Test func theRequestGoesToClaudeOnly() throws {
        let request = try make()
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "test-key")
    }

    @Test func withoutWebSearchThereAreNoTools() throws {
        let sent = try body(try make(searches: 0))
        #expect(sent["tools"] == nil)
        let system = try #require(sent["system"] as? String)
        #expect(system.contains("You can't search the web"))
    }

    @Test func anEarlierModelTakesTheEarlierTools() throws {
        let now = EverydayRequest.tools(model: "claude-sonnet-4-6", searches: 2)
        let nowTypes = now.compactMap { $0["type"] as? String }
        #expect(nowTypes == ["web_search_20260318", "web_fetch_20260318"])
        let before = EverydayRequest.tools(model: "claude-haiku-4-5-20251001", searches: 2)
        let beforeTypes = before.compactMap { $0["type"] as? String }
        #expect(beforeTypes == ["web_search_20250305", "web_fetch_20250910"])
        #expect(before.first?["allowed_callers"] == nil)
    }

    @Test func noKeyNoRequest() {
        #expect(throws: BrainError.self) {
            try EverydayRequest.make(model: "claude-sonnet-5-6", apiKey: " ", system: "", history: [], question: "Hello", searches: 0)
        }
    }

    @Test func theSignalIsTheWholeAnswerOrNothing() {
        #expect(EverydayHandBack.isSignal(EverydayHandBack.signal))
        #expect(EverydayHandBack.isSignal("```json\n{\"family\": true}\n```"))
        #expect(!EverydayHandBack.isSignal("A family of four"))
        #expect(!EverydayHandBack.isSignal("{\"family\": false}"))
        #expect(EverydayHandBack.mayBeSignal("{\"fam"))
        #expect(!EverydayHandBack.mayBeSignal("Whisk the flour."))
    }

    @Test func whatWasSentSaysWhatWasSearchedFor() {
        let sent = WhatWasSent.everyday(searched: ["pancake recipe"])
        #expect(sent.searched == "pancake recipe")
        #expect(sent.listedInSentLog)
        #expect(EverydayWords.sentReadBack(["pancake recipe"]).contains("pancake recipe"))
    }

    @Test func aTurnKeptBeforeTheLanesStillOpens() throws {
        let old = KeptExchange(question: "What's on Saturday?", reply: "Swimming for Ella.")
        let data = try JSONEncoder().encode(old)
        let back = try JSONDecoder().decode(KeptExchange.self, from: data)
        #expect(back.everyday == nil)
        var new = old
        new.everyday = true
        let kept = try JSONDecoder().decode(KeptExchange.self, from: try JSONEncoder().encode(new))
        #expect(kept.everyday == true)
    }
}

@Suite("Everyday questions: the reply as it streams")
struct EverydayStreamTests {
    private func read(_ lines: [String], into stream: inout EverydayStream) throws -> [EverydayStream.Event] {
        var events: [EverydayStream.Event] = []
        for line in lines {
            if let event = try stream.read("data: " + line) { events.append(event) }
        }
        return events
    }

    private let searching = [
        #"{"type":"message_start","message":{"usage":{"input_tokens":10,"output_tokens":1}}}"#,
        #"{"type":"content_block_start","index":0,"content_block":{"type":"server_tool_use","id":"a","name":"web_search","input":{}}}"#,
        #"{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"query\": \"pancake "}}"#,
        #"{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"recipe\"}"}}"#,
        #"{"type":"content_block_stop","index":0}"#,
        #"{"type":"content_block_start","index":1,"content_block":{"type":"web_search_tool_result","tool_use_id":"a","content":[{"type":"web_search_result","url":"https://example.com/pancakes","title":"Easy pancakes","encrypted_content":"xyz"},{"type":"web_search_result","url":"https://example.org/batter","title":"Batter"}]}}"#
    ]

    @Test func searchesWordsAndSourcesAreRead() throws {
        var stream = EverydayStream()
        let events = try read(searching + [
            #"{"type":"content_block_start","index":2,"content_block":{"type":"text","text":""}}"#,
            #"{"type":"content_block_delta","index":2,"delta":{"type":"citations_delta","citation":{"type":"web_search_result_location","url":"https://example.org/batter","title":"Batter"}}}"#,
            #"{"type":"content_block_delta","index":2,"delta":{"type":"text_delta","text":"Whisk it."}}"#,
            #"{"type":"something_new"}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":5}}"#,
            #"{"type":"message_stop"}"#
        ], into: &stream)
        #expect(events == [.step(.searching("pancake recipe")), .words])
        #expect(stream.text == "Whisk it.")
        #expect(stream.searched == ["pancake recipe"])
        #expect(stream.finished)
        #expect(!stream.cutOff)
        #expect(stream.paused == nil)
        let urls = stream.sources.map(\.url)
        // The page it cited comes first.
        #expect(urls == ["https://example.org/batter", "https://example.com/pancakes"])
        #expect(stream.sources.first?.site == "example.org")
    }

    @Test func aPageOpenedIsNamedAndAFailedSearchIsNot() throws {
        var stream = EverydayStream()
        let events = try read([
            #"{"type":"content_block_start","index":0,"content_block":{"type":"server_tool_use","id":"b","name":"web_fetch","input":{}}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"url\": \"https://www.example.com/guide\"}"}}"#,
            #"{"type":"content_block_stop","index":0}"#,
            #"{"type":"content_block_start","index":1,"content_block":{"type":"web_fetch_tool_result","tool_use_id":"b","content":{"type":"web_fetch_result","url":"https://www.example.com/guide","content":{"type":"document","title":"A guide"}}}}"#,
            #"{"type":"content_block_start","index":2,"content_block":{"type":"web_search_tool_result","tool_use_id":"c","content":{"type":"web_search_tool_result_error","error_code":"max_uses_exceeded"}}}"#
        ], into: &stream)
        #expect(events == [.step(.reading("example.com"))])
        let titles = stream.sources.map(\.title)
        #expect(titles == ["A guide"])
    }

    @Test func aPauseIsSentBackAsItCame() throws {
        var stream = EverydayStream()
        _ = try read(searching + [#"{"type":"message_delta","delta":{"stop_reason":"pause_turn"}}"#, #"{"type":"message_stop"}"#], into: &stream)
        let blocks = try #require(stream.paused)
        #expect(blocks.count == 2)
        let input = blocks.first?["input"] as? [String: Any]
        #expect(input?["query"] as? String == "pancake recipe")
        let results = blocks.last?["content"] as? [[String: Any]]
        #expect(results?.first?["encrypted_content"] as? String == "xyz")
        stream.carryOn()
        #expect(!stream.finished)
        #expect(stream.paused == nil)
    }

    @Test func aCutOffAnswerSaysSo() throws {
        var stream = EverydayStream()
        _ = try read([#"{"type":"message_delta","delta":{"stop_reason":"max_tokens"}}"#], into: &stream)
        #expect(stream.cutOff)
    }

    @Test func anErrorIsThrown() {
        var stream = EverydayStream()
        #expect(throws: BrainError.self) {
            _ = try stream.read(#"data: {"type":"error","error":{"type":"overloaded_error","message":"busy"}}"#)
        }
    }

    @Test func onlyOrdinaryWebPagesAreSources() {
        #expect(AnswerSource(url: "file:///etc/hosts", title: "x") == nil)
        #expect(AnswerSource(url: "https://example.com", title: "")?.title == "example.com")
    }
}

@Suite("Everyday questions: the answer's layout")
struct AnswerTextTests {
    @Test func headingsListsAndATable() {
        let blocks = AnswerText.parse("""
        ## Pancakes

        1. Whisk.
        2. Rest.

        - Use **butter**.

        | Kind | Time |
        |---|---|
        | Thin | 15 minutes |
        """)
        #expect(blocks.count == 3)
        #expect(blocks.first == .heading(2, [AnswerSpan("Pancakes")]))
        #expect(blocks.last == .table(header: [[AnswerSpan("Kind")], [AnswerSpan("Time")]],
                                      rows: [[[AnswerSpan("Thin")], [AnswerSpan("15 minutes")]]]))
        let plain = AnswerText.plain("**Bold** and `code`")
        #expect(plain == "Bold and code")
    }

    @Test func linksAreOnlyOrdinaryWebAddresses() {
        let good = AnswerText.spans("See [the guide](https://example.com/a).")
        #expect(good.contains { $0.link == "https://example.com/a" })
        let bad = AnswerText.spans("See [this](javascript:alert)")
        #expect(!bad.contains { $0.link != nil })
    }

    @Test func halfWrittenReadsToo() {
        for text in ["## Pan", "**Bol", "`cod", "[a link](https://exa", "| Kind | Ti", "```\nlet a = 1", "- ", "*"] {
            _ = AnswerText.parse(text)
        }
        #expect(AnswerText.parse("```\nlet a = 1") == [.code("let a = 1")])
        #expect(AnswerText.plain("5 * 3 = 15") == "5 * 3 = 15")
    }
}
