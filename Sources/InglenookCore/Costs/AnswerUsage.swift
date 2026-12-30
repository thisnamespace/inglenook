import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// What each provider says an answer used, read from the answer itself. The fields are the ones on each
// provider's pages on 30 Dec 2026:
// - Claude: `usage` in a message, and in `message_start` and `message_delta` when streamed, where the second
//   counts from the start. Searches are in `server_tool_use.web_search_requests`.
// - ChatGPT: `usage` in a chat completion or a response, and in one last chunk when a stream asks for it
//   (`stream_options`). Thinking is inside what was written. Searches are the calls listed in the answer.
// - Gemini: `usageMetadata`, on each chunk of a stream. Thinking is counted beside what was written.

/// What one answer used.
public struct AnswerUsage: Sendable, Equatable {
    /// Tokens read afresh, in no cache.
    public var input = 0
    public var cached = 0
    public var cacheWrite = 0
    public var longCacheWrite = 0
    /// Tokens written, thinking included.
    public var output = 0
    /// How many of those were thinking.
    public var thinking = 0
    public var searches = 0
    /// The model that answered, by the provider's own name for it.
    public var model: String?
    /// Some or all of it never came back, so it is worked out from what was sent and written.
    public var isEstimate = false

    public init(input: Int = 0, cached: Int = 0, cacheWrite: Int = 0, longCacheWrite: Int = 0, output: Int = 0, thinking: Int = 0,
                searches: Int = 0, model: String? = nil, isEstimate: Bool = false) {
        self.input = input
        self.cached = cached
        self.cacheWrite = cacheWrite
        self.longCacheWrite = longCacheWrite
        self.output = output
        self.thinking = thinking
        self.searches = searches
        self.model = model
        self.isEstimate = isEstimate
    }

    /// Everything read.
    public var tokensIn: Int { input + cached + cacheWrite + longCacheWrite }

    /// What a whole answer says it used, or nil when it doesn't say.
    public static func read(_ data: Data, kind: BrainKind) -> AnswerUsage? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var meter = UsageMeter(kind: kind)
        meter.read(json)
        return meter.isWhole ? meter.reported : nil
    }

    /// The model a request asks for: in its body, or in its address for Gemini.
    public static func model(askedFor request: URLRequest) -> String? {
        if let path = request.url?.path, let name = path.components(separatedBy: "/models/").last, path.contains("/models/") {
            return name.components(separatedBy: ":").first
        }
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return body?["model"] as? String
    }
}

/// Puts together what an answer used, as it comes.
public struct UsageMeter: Sendable, Equatable {
    public let kind: BrainKind
    /// What has been said so far.
    public private(set) var reported: AnswerUsage?
    /// The provider has given its last word on it.
    public private(set) var isWhole = false

    public init(kind: BrainKind) { self.kind = kind }

    /// One event of a stream, or a whole answer.
    public mutating func read(_ json: [String: Any]) {
        switch kind {
        case .onDevice, .privateCloud, .ollama: break
        case .claude: readClaude(json)
        case .openAI: readOpenAI(json)
        case .gemini: readGemini(json)
        }
    }

    /// What to count. Where the last word never came, what is missing is worked out, a little on the high side.
    /// - Parameter written: the words that did come.
    /// - Parameter request: what was sent.
    public func used(written: String, request: Data?) -> AnswerUsage {
        if isWhole, let reported { return reported }
        var usage = reported ?? AnswerUsage()
        usage.isEstimate = true
        if usage.tokensIn == 0 { usage.input = CostEstimate.tokens(inRequest: request) }
        // Nothing written may only mean that nothing arrived: the provider may have written an answer all the same.
        usage.output = max(usage.output, written.isEmpty ? CostEstimate.unheardAnswer : CostEstimate.tokens(in: written))
        return usage
    }

    /// What to count for a send that failed, or nil when nothing can have been charged: it never left this
    /// device, or the provider turned it down before it began. One that was cut off, that ran out of time or that
    /// was stopped counts, since the provider was writing by then.
    public func used(after error: Error, written: String, request: Data?) -> AnswerUsage? {
        if reported != nil || !written.isEmpty { return used(written: written, request: request) }
        if error is NetworkGuardError { return nil }
        if case BrainError.provider = error { return nil }
        let neverLeft: [URLError.Code] = [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
                                          .internationalRoamingOff, .secureConnectionFailed, .badURL, .unsupportedURL]
        if let error = error as? URLError, neverLeft.contains(error.code) { return nil }
        return used(written: written, request: request)
    }

    private static func number(_ value: Any?) -> Int? { (value as? Int) ?? (value as? NSNumber)?.intValue }
    private static func count(_ value: Any?) -> Int { max(number(value) ?? 0, 0) }

    private mutating func readClaude(_ json: [String: Any]) {
        let start = json["message"] as? [String: Any]
        guard let usage = (json["usage"] ?? start?["usage"]) as? [String: Any] else { return }
        var now = reported ?? AnswerUsage()
        if let model = (json["model"] ?? start?["model"]) as? String { now.model = model }
        // A later count is of everything so far, and leaves out what hasn't changed.
        if let input = Self.number(usage["input_tokens"]) { now.input = max(input, 0) }
        if let cached = Self.number(usage["cache_read_input_tokens"]) { now.cached = max(cached, 0) }
        if let written = Self.number(usage["cache_creation_input_tokens"]) {
            let long = Self.count((usage["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"])
            now.longCacheWrite = long
            now.cacheWrite = max(written - long, 0)
        }
        if let output = Self.number(usage["output_tokens"]) { now.output = max(output, 0) }
        if let tools = usage["server_tool_use"] as? [String: Any] { now.searches = Self.count(tools["web_search_requests"]) }
        reported = now
        // The whole message, or a stream's last count. Its first says only what was read.
        if start == nil { isWhole = true }
    }

    private mutating func readOpenAI(_ json: [String: Any]) {
        guard let usage = json["usage"] as? [String: Any] else { return }
        // A chat completion says prompt and completion; a response, input and output.
        let read = usage["prompt_tokens_details"] ?? usage["input_tokens_details"]
        let wrote = usage["completion_tokens_details"] ?? usage["output_tokens_details"]
        let details = read as? [String: Any] ?? [:]
        var now = AnswerUsage(cached: Self.count(details["cached_tokens"]), cacheWrite: Self.count(details["cache_write_tokens"]),
                              output: Self.count(usage["completion_tokens"] ?? usage["output_tokens"]),
                              thinking: Self.count((wrote as? [String: Any])?["reasoning_tokens"]), model: json["model"] as? String)
        // The total read holds the cached ones, which are charged once, at their own rate.
        now.input = max(Self.count(usage["prompt_tokens"] ?? usage["input_tokens"]) - now.cached - now.cacheWrite, 0)
        now.searches = (json["output"] as? [[String: Any]] ?? []).filter { item in
            // Only a search is charged for: opening a page it found is not.
            item["type"] as? String == "web_search_call" && ((item["action"] as? [String: Any])?["type"] as? String ?? "search") == "search"
        }.count
        reported = now
        isWhole = true
    }

    private mutating func readGemini(_ json: [String: Any]) {
        let candidate = (json["candidates"] as? [[String: Any]])?.first
        var now = reported ?? AnswerUsage()
        if let model = json["modelVersion"] as? String { now.model = model }
        if let queries = (candidate?["groundingMetadata"] as? [String: Any])?["webSearchQueries"] as? [String] {
            now.searches = max(now.searches, queries.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count)
        }
        if let usage = json["usageMetadata"] as? [String: Any] {
            let thinking = Self.count(usage["thoughtsTokenCount"])
            // The total read holds the cached ones. What a search brought back is counted beside it.
            now.cached = Self.count(usage["cachedContentTokenCount"])
            now.input = max(Self.count(usage["promptTokenCount"]) - now.cached, 0) + Self.count(usage["toolUsePromptTokenCount"])
            now.thinking = thinking
            now.output = Self.count(usage["candidatesTokenCount"]) + thinking
            // Every chunk has a count so far. The last is the one that says why it ended, or that the question was blocked.
            if candidate?["finishReason"] is String || json["promptFeedback"] != nil { isWhole = true }
        }
        // An error, or a chunk that says nothing of it, isn't a report of nothing.
        if now != AnswerUsage() { reported = now }
    }
}
