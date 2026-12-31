import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

struct StreamedAnswerTests {
    // MARK: What each provider sends

    @Test func claudesEventsMakeOneAnswer() throws {
        var stream = BrainStream(kind: .claude)
        for line in ["event: message_start", #"data: {"type":"message_start","message":{"id":"m"}}"#, "",
                     #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"{\"reply\": \"Swimming"}}"#,
                     #"data: {"type":"ping"}"#,
                     #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":" is at five.\"}"}}"#,
                     #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#] {
            _ = try stream.read(line)
        }
        #expect(throws: BrainError.self) { try stream.whole() }
        _ = try stream.read(#"data: {"type":"message_stop"}"#)
        let whole = try stream.whole()
        #expect(BrainReply.parse(whole).reply == "Swimming is at five.")
        #expect(!stream.cutOff)
    }

    @Test func theOthersEventsMakeOneAnswerToo() throws {
        let lines: [(BrainKind, [String])] = [
            (.openAI, [#"data: {"choices":[{"delta":{"role":"assistant","content":""}}]}"#,
                       #"data: {"choices":[{"delta":{"content":"At "}}]}"#,
                       #"data: {"choices":[{"delta":{"content":"five."}}]}"#,
                       #"data: {"choices":[{"delta":{},"finish_reason":"length"}]}"#, "data: [DONE]"]),
            (.gemini, [#"data: {"candidates":[{"content":{"parts":[{"text":"At "}]}}]}"#,
                       #"data: {"candidates":[{"content":{"parts":[{"text":"five."}]},"finishReason":"MAX_TOKENS"}]}"#]),
            (.ollama, [#"{"message":{"content":"At "},"done":false}"#, #"{"message":{"content":"five."},"done":false}"#,
                       #"{"message":{"content":""},"done":true,"done_reason":"length"}"#])
        ]
        for (kind, sent) in lines {
            var stream = BrainStream(kind: kind)
            for line in sent { _ = try stream.read(line) }
            let whole = try stream.whole()
            #expect(whole == "At five.")
            #expect(stream.cutOff && stream.finished)
        }
    }

    @Test func anErrorPartWayIsAnError() {
        var stream = BrainStream(kind: .claude)
        #expect(throws: BrainError.provider(status: 429, message: "Overloaded")) {
            _ = try stream.read(#"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)
        }
    }

    private func fields(_ request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @Test func askingForAStreamChangesOnlyThat() throws {
        for kind in [BrainKind.claude, .openAI, .ollama] {
            let settings = BrainSettings(kind: kind, ollamaHost: "10.0.0.5:11434")
            let plain = try BrainRequest.make(settings: settings, apiKey: "k", system: "s", user: "u")
            let streamed = try BrainRequest.make(settings: settings, apiKey: "k", system: "s", user: "u", streaming: true)
            #expect(streamed.url == plain.url)
            var body = try fields(streamed)
            #expect(body["stream"] as? Bool == true)
            var other = try fields(plain)
            // ChatGPT is also asked to say what the answer used.
            #expect((body["stream_options"] as? [String: Any])?["include_usage"] as? Bool == (kind == .openAI ? true : nil))
            body["stream"] = nil
            body["stream_options"] = nil
            other["stream"] = nil
            #expect(NSDictionary(dictionary: body) == NSDictionary(dictionary: other))
        }
        let gemini = try BrainRequest.make(settings: BrainSettings(kind: .gemini), apiKey: "k", system: "s", user: "u", streaming: true)
        #expect(gemini.url?.absoluteString.hasSuffix(":streamGenerateContent?alt=sse") == true)
        #expect(gemini.url?.host == "generativelanguage.googleapis.com")
    }

    // MARK: Half an answer

    @Test func theWordsAreReadOutOfHalfAnAnswer() {
        #expect(PartialReply(in: #"{"reply": "Swimming is at"#) == PartialReply(words: "Swimming is at", finished: false))
        #expect(PartialReply(in: "```json\n{\"reply\": \"Yes.\", \"actions\": [{\"to") == PartialReply(words: "Yes.", finished: true))
        #expect(PartialReply(in: #"{"reply": "She said \"yes\" at caf\u00e9"#)?.words == "She said \"yes\" at café")
        // An escape cut in half waits for the rest of it.
        #expect(PartialReply(in: #"{"reply": "One\"#)?.words == "One")
        #expect(PartialReply(in: #"{"reply": "One \u00"#)?.words == "One ")
        #expect(PartialReply(in: #"{"reply": "One \ud83d"#)?.words == "One ")
        #expect(PartialReply(in: #"{"reply": "One \ud83d\ude00"#)?.words == "One 😀")
    }

    @Test func anythingElseWaitsForTheWhole() {
        for raw in ["", "{", #"{"rep"#, "Sure, here it is: {", #"{"actions": [{"tool": "calendar.create"}], "reply": "Done"#,
                    #"{"reply": {"text": "#, #"{"reply": "{\"reply\": \"Hello"#] {
            #expect(PartialReply(in: raw) == nil, "\(raw)")
        }
    }

    // MARK: What may show

    private func shown(_ words: String, finished: Bool = false) -> String {
        StreamedWords.safe(PartialReply(words: words, finished: finished))
    }

    @Test func onlyWholeSentencesShow() {
        #expect(shown("Child B swims at 5.") == "")
        #expect(shown("Child B swims at 5.30 on Tuesday. Child") == "Child B swims at 5.30 on Tuesday.")
        #expect(shown("See Dr. Patel at ten. Then") == "See Dr. Patel at ten.")
        #expect(shown("One.\n\nTwo") == "One.")
        #expect(shown("One. Two", finished: true) == "One. Two")
    }

    @Test func aClaimedChangeWaitsForTheWholeAnswer() {
        #expect(shown("Tuesday is free. Adding it now. Anything else? ", finished: true) == "Tuesday is free.")
        for claim in ["I've put that in.", "I\u{2019}ll book it.", "Added!", "It's in the calendar now.", "I have moved it.", "Done."] {
            #expect(shown(claim, finished: true) == "", "\(claim)")
        }
        // Ordinary answers aren't held up by words that only look like it.
        let plain = "The address is 12 Mill Lane. The movie starts at six. There's a reminder to buy fish food."
        #expect(shown(plain, finished: true) == plain)
    }

    @Test func anAnswerThatCanChangeNothingShowsEachWholeSentence() {
        let recipe = PartialReply(words: "Put the pan on. Now add the onions. Set a ti", finished: false)
        #expect(StreamedWords.safe(recipe, canChange: false) == "Put the pan on. Now add the onions.")
        #expect(StreamedWords.safe(recipe) == "")
    }
}
