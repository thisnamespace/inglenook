import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

/// What each provider says an answer used, whole and streamed, and what that comes to. The answers are made up, in
/// the shape each provider's own pages give (30 Dec 2026).
@Suite("What an answer cost: usage and prices")
struct CostUsageTests {
    static let day = CostDay(year: 2026, month: 12, day: 30)

    private func read(_ json: String, _ kind: BrainKind) throws -> AnswerUsage {
        try #require(AnswerUsage.read(Data(json.utf8), kind: kind))
    }

    // MARK: Whole answers

    @Test func claudeSaysWhatItUsed() throws {
        let usage = try read("""
        {"model":"claude-sonnet-5-5","content":[{"type":"text","text":"Hello"}],"stop_reason":"end_turn",
         "usage":{"input_tokens":105,"output_tokens":6039,"cache_read_input_tokens":7123,"cache_creation_input_tokens":7345,
                  "cache_creation":{"ephemeral_5m_input_tokens":7000,"ephemeral_1h_input_tokens":345},"server_tool_use":{"web_search_requests":2}}}
        """, .claude)
        #expect(usage == AnswerUsage(input: 105, cached: 7_123, cacheWrite: 7_000, longCacheWrite: 345, output: 6_039, searches: 2, model: "claude-sonnet-5-5"))
        #expect(usage.tokensIn == 14_573)
        // 105 at $2, 7,123 at $0.10, 7,000 at $2.50, 345 at $4, 6,039 at $10, and two searches at a cent.
        let price = try #require(ModelPrices.price("claude-sonnet-5-5", kind: .claude, on: Self.day))
        #expect(price.cost(of: usage) == 210 + 713 + 17_500 + 1_380 + 60_390 + 20_000)
    }

    @Test func chatGPTCountsTheCachedOnceAndThinkingInsideWhatIsWritten() throws {
        let chat = try read("""
        {"model":"gpt-6.2-sol","choices":[{"message":{"content":"Hi"},"finish_reason":"stop"}],
         "usage":{"prompt_tokens":15000,"completion_tokens":900,"total_tokens":15900,
                  "prompt_tokens_details":{"cached_tokens":12000,"cache_write_tokens":1000},"completion_tokens_details":{"reasoning_tokens":600}}}
        """, .openAI)
        #expect(chat == AnswerUsage(input: 2_000, cached: 12_000, cacheWrite: 1_000, output: 900, thinking: 600, model: "gpt-6.2-sol"))

        // The Responses API, with a search, and a page opened that isn't charged for.
        let searched = try read("""
        {"model":"gpt-6.2-sol","output":[
          {"type":"web_search_call","action":{"type":"search","query":"wellies"}},
          {"type":"web_search_call","action":{"type":"open_page","url":"https://example.com"}},
          {"type":"message","content":[{"type":"output_text","text":"Found"}]}],
         "usage":{"input_tokens":8000,"output_tokens":400,"input_tokens_details":{"cached_tokens":0},"output_tokens_details":{"reasoning_tokens":100}}}
        """, .openAI)
        #expect(searched.searches == 1 && searched.input == 8_000 && searched.output == 400)
        let price = try #require(ModelPrices.price("gpt-6.2-sol", kind: .openAI, on: Self.day))
        #expect(price.cost(of: searched) == 16_000 + 4_000 + 10_000)
    }

    @Test func geminiCountsThinkingAndWhatASearchBroughtBack() throws {
        let usage = try read("""
        {"modelVersion":"gemini-3.8-flash","candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"Hi"}]},
           "groundingMetadata":{"webSearchQueries":["wellies size 12"," ","kids wellies"]}}],
         "usageMetadata":{"promptTokenCount":1000,"cachedContentTokenCount":200,"toolUsePromptTokenCount":3000,"candidatesTokenCount":50,"thoughtsTokenCount":450}}
        """, .gemini)
        #expect(usage == AnswerUsage(input: 3_800, cached: 200, output: 500, thinking: 450, searches: 2, model: "gemini-3.8-flash"))
        let price = try #require(ModelPrices.price("gemini-3.8-flash", kind: .gemini, on: Self.day))
        // Half price until the year ends: 3,800 at $0.75, 200 at $0.075, 500 at $3.75, and two searches at $0.014.
        #expect(price.cost(of: usage) == 2_850 + 15 + 1_875 + 28_000)
    }

    @Test func aRefusalStillCounts() throws {
        let claude = try read(#"{"model":"claude-opus-5-6","content":[],"stop_reason":"refusal","usage":{"input_tokens":500,"output_tokens":0}}"#, .claude)
        #expect(claude.input == 500 && !claude.isEstimate)
        let gemini = try read(#"{"promptFeedback":{"blockReason":"SAFETY"},"usageMetadata":{"promptTokenCount":40}}"#, .gemini)
        #expect(gemini.input == 40 && gemini.output == 0)
    }

    @Test func anAnswerThatSaysNothingIsNotRead() {
        for (kind, json) in [(BrainKind.claude, #"{"content":[]}"#), (.openAI, #"{"choices":[]}"#), (.gemini, #"{"candidates":[]}"#), (.ollama, #"{"message":{}}"#)] {
            #expect(AnswerUsage.read(Data(json.utf8), kind: kind) == nil, "\(kind)")
        }
        #expect(AnswerUsage.read(Data("not json".utf8), kind: .claude) == nil)
    }

    // MARK: Streamed

    private func stream(_ kind: BrainKind, _ lines: [String]) throws -> BrainStream {
        var stream = BrainStream(kind: kind)
        for line in lines { _ = try stream.read("data: " + line) }
        return stream
    }

    @Test func aStreamFromEachSaysWhatItUsed() throws {
        let claude = try stream(.claude, [
            #"{"type":"message_start","message":{"model":"claude-sonnet-5-5","usage":{"input_tokens":2679,"cache_read_input_tokens":100,"output_tokens":3}}}"#,
            #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hello"}}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":510}}"#,
            #"{"type":"message_stop"}"#
        ])
        // The last count is of the whole, and what it leaves out hasn't changed.
        #expect(claude.usage.used(written: claude.text, request: nil) == AnswerUsage(input: 2_679, cached: 100, output: 510, model: "claude-sonnet-5-5"))

        let chat = try stream(.openAI, [
            #"{"model":"gpt-6.2-sol","choices":[{"delta":{"content":"Hello"}}],"usage":null}"#,
            #"{"model":"gpt-6.2-sol","choices":[{"delta":{},"finish_reason":"stop"}],"usage":null}"#,
            #"{"model":"gpt-6.2-sol","choices":[],"usage":{"prompt_tokens":100,"completion_tokens":20}}"#, "[DONE]"
        ])
        #expect(try chat.whole() == "Hello")
        #expect(chat.usage.used(written: chat.text, request: nil) == AnswerUsage(input: 100, output: 20, model: "gpt-6.2-sol"))

        let gemini = try stream(.gemini, [
            #"{"modelVersion":"gemini-3.8-flash","candidates":[{"content":{"parts":[{"text":"Hel"}]}}],"usageMetadata":{"promptTokenCount":90,"candidatesTokenCount":2}}"#,
            #"{"modelVersion":"gemini-3.8-flash","candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"lo"}]}}],"usageMetadata":{"promptTokenCount":90,"candidatesTokenCount":4,"thoughtsTokenCount":30}}"#
        ])
        #expect(gemini.usage.used(written: gemini.text, request: nil) == AnswerUsage(input: 90, output: 34, thinking: 30, model: "gemini-3.8-flash"))
    }

    @Test func aStreamCutOffIsACarefulGuess() throws {
        let words = String(repeating: "word ", count: 60)
        let claude = try stream(.claude, [
            #"{"type":"message_start","message":{"model":"claude-sonnet-5-5","usage":{"input_tokens":900,"output_tokens":3}}}"#,
            #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"\#(words)"}}"#
        ])
        let half = try #require(claude.usage.used(after: URLError(.networkConnectionLost), written: claude.text, request: nil))
        #expect(half.input == 900 && half.output == 100 && half.isEstimate)

        // ChatGPT says nothing until the end, so what was sent is counted too.
        let chat = try stream(.openAI, [#"{"choices":[{"delta":{"content":"Hello there"}}],"usage":null}"#])
        let request = try BrainRequest.make(settings: BrainSettings(kind: .openAI), apiKey: "k", system: words, user: words)
        let guess = try #require(chat.usage.used(after: URLError(.timedOut), written: chat.text, request: request.httpBody))
        #expect(guess.input > 200 && guess.output >= 3 && guess.isEstimate)
    }

    @Test func whatNeverLeftOrWasTurnedDownCostsNothing() {
        let meter = UsageMeter(kind: .gemini)
        let errors: [any Error] = [NetworkGuardError.noHost, BrainError.provider(status: 429, message: ""), URLError(.notConnectedToInternet), URLError(.cannotFindHost)]
        for error in errors {
            #expect(meter.used(after: error, written: "", request: Data(#"{"a":"b"}"#.utf8)) == nil, "\(error)")
        }
        // Out of time isn't: the provider may have written a whole answer nobody heard.
        let lost = meter.used(after: URLError(.timedOut), written: "", request: Data(#"{"contents":"a question of some length"}"#.utf8))
        #expect(lost?.output == CostEstimate.unheardAnswer && lost?.isEstimate == true)
    }

    @Test func aPictureIsNotReadAsWords() {
        let picture = String(repeating: "A", count: 400_000)
        #expect(CostEstimate.tokens(inRequest: Data(#"{"messages":[{"source":{"data":"\#(picture)"}}]}"#.utf8)) == CostEstimate.picture)
    }

    @Test func theModelAskedForIsRead() throws {
        for kind in [BrainKind.claude, .openAI, .gemini] {
            let request = try BrainRequest.make(settings: BrainSettings(kind: kind), apiKey: "k", system: "s", user: "u")
            #expect(AnswerUsage.model(askedFor: request) == kind.defaultModel)
        }
    }

    // MARK: Prices

    @Test func everyModelInglenookStartsWithHasAPrice() {
        for kind in BrainKind.allCases where kind.usesYourKey {
            #expect(ModelPrices.price(kind.defaultModel, kind: kind, on: Self.day) != nil, "\(kind.defaultModel)")
            #expect(ModelPrices.page(kind)?.hasPrefix("https://") == true && ModelPrices.bill(kind)?.hasPrefix("https://") == true)
        }
        #expect(ModelPrices.price(FoodPhotoAsk.startModel, kind: .claude, on: Self.day) != nil)
        for price in ModelPrices.table {
            #expect(price.rates.input > 0 && price.rates.output > price.rates.input && price.rates.cached <= price.rates.input, "\(price.model)")
        }
    }

    @Test func aPriceThatChangesOnADayDoes() throws {
        let before = try #require(ModelPrices.price("gemini-3.8-flash", kind: .gemini, on: CostDay(year: 2026, month: 12, day: 31)))
        let after = try #require(ModelPrices.price("gemini-3.8-flash", kind: .gemini, on: CostDay(year: 2027, month: 1, day: 1)))
        #expect(before.rates.output == 3.75 && after.rates.output == 7.50)
    }

    @Test func aDatedNameIsTheSameModelAndAnUnknownOneHasNoPrice() throws {
        #expect(try #require(ModelPrices.price("claude-sonnet-4-5-20250929", kind: .claude, on: Self.day)).model == "claude-sonnet-4-5")
        #expect(try #require(ModelPrices.price("models/gemini-3.8-flash", kind: .gemini, on: Self.day)).model == "gemini-3.8-flash")
        #expect(ModelPrices.price("claude-someday-9", kind: .claude, on: Self.day) == nil)
        #expect(ModelPrices.price("claude-sonnet-5-5", kind: .openAI, on: Self.day) == nil)
    }

    @Test func aLongRequestGoesByTheLongPrices() throws {
        let haiku = try #require(ModelPrices.price("claude-haiku-5-5", kind: .claude, on: Self.day))
        #expect(haiku.cost(of: AnswerUsage(input: 100_000, output: 1_000)) == 10_000 + 500)
        #expect(haiku.cost(of: AnswerUsage(input: 100_000, cached: 1, output: 1_000)) == 50_000 + 1 + 2_500)
    }

    @Test func aModelNobodyKnowsIsNeverFree() throws {
        var book = CostBook.empty
        let usage = AnswerUsage(input: 1_000_000, output: 100_000, model: "gemini-next")
        let now = Date(timeIntervalSince1970: 1_798_600_000), calendar = Calendar(identifier: .gregorian)
        #expect(book.cost(of: usage, askedFor: "gemini-next", kind: .gemini, on: Self.day) == nil)
        let use = book.use(usage, for: .questions, askedFor: "gemini-next", kind: .gemini, at: now, calendar: calendar)
        #expect(use.cost == nil)
        book.record(use, keyMark: nil, deviceName: "")
        let today = CostDay(now, calendar: calendar)
        let sum = book.sum(.gemini, from: today, before: today.adding(1))
        #expect(sum.unpriced == 1 && CostWords.sum(sum) == "Cost not known")

        // Typed in, it counts from then on.
        book.setPrice(TypedPrice(input: 2_500_000, output: 10_000_000), for: "gemini-next", kind: .gemini)
        let priced = try #require(book.cost(of: usage, askedFor: "gemini-next", kind: .gemini, on: Self.day))
        #expect(priced.cost == 3_500_000 && !priced.isEstimate)
    }

    @Test func aNameThatMovesIsPricedByTheModelThatWrote() throws {
        let book = CostBook.empty
        let said = try #require(book.cost(of: AnswerUsage(input: 1_000, model: "gemini-3.5-flash-lite"), askedFor: "gemini-flash-latest", kind: .gemini, on: Self.day))
        #expect(said.cost == 300 && !said.isEstimate)
        let unsaid = try #require(book.cost(of: AnswerUsage(input: 1_000), askedFor: "gemini-flash-latest", kind: .gemini, on: Self.day))
        #expect(unsaid.isEstimate)
        // The one that wrote has no price: the one asked for stands in, and it is a guess.
        let other = try #require(book.cost(of: AnswerUsage(input: 1_000, model: "gemini-unheard-of"), askedFor: "gemini-3.8-flash", kind: .gemini, on: Self.day))
        #expect(other.isEstimate)
    }
}
