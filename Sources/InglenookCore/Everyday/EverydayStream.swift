import Foundation

// Claude's streamed reply to an everyday question, put together line by line: the words, what it searched for and
// opened while it worked, and the pages the answer can name. Everything from the web is someone else's words. It is
// shown as words and links, and nothing here reads it as an instruction (rule 4). An event it doesn't know is skipped.

/// A page an answer drew on. Only ones the search returned, cited or opened.
public struct AnswerSource: Sendable, Hashable, Codable, Identifiable {
    public var url: String
    public var title: String
    public var id: String { url }
    /// "nhs.uk".
    public var site: String { URL(string: url)?.host.map(WebSearch.bareHost) ?? url }

    /// Nil for anything that isn't an ordinary web page.
    public init?(url: String, title: String?) {
        guard let link = URL(string: url), ["https", "http"].contains(link.scheme?.lowercased() ?? ""), link.host != nil else { return nil }
        self.url = url
        let name = WebSearch.oneLine(title ?? "", max: 120)
        self.title = name.isEmpty ? WebSearch.bareHost(link.host ?? url) : name
    }
}

/// What is shown under an everyday answer, and what Inglenook put into it. In memory only, but for `putBack`, which is
/// kept with a kept answer (`KeptExchange.putBack`).
public struct EverydayTurn: Sendable, Equatable {
    public var sources: [AnswerSource]
    /// What Claude searched for, in its words.
    public var searched: [String]
    /// The question could do with the web, and web search is off.
    public var offersWebSearch: Bool
    /// The details put back into the answer on this device (`ConversationTurn.putBack`). Nil until an AI off the device
    /// has answered, and for words of Inglenook's own.
    public var putBack: [String]?

    public init(sources: [AnswerSource] = [], searched: [String] = [], offersWebSearch: Bool = false, putBack: [String]? = nil) {
        self.sources = sources
        self.searched = searched
        self.offersWebSearch = offersWebSearch
        self.putBack = putBack
    }

    /// The pages shown before "All sources".
    public static let shownSources = 5
}

public struct EverydayStream {
    public enum Step: Sendable, Equatable {
        case searching(String)
        /// The site of a page being read.
        case reading(String)
    }

    public enum Event: Sendable, Equatable {
        case words
        case step(Step)
    }

    /// Everything written so far.
    public private(set) var text = ""
    public private(set) var usage = UsageMeter(kind: .claude)
    public private(set) var stopReason: String?
    public private(set) var finished = false
    public private(set) var searched: [String] = []
    private var cited: [AnswerSource] = []
    private var opened: [AnswerSource] = []
    private var returned: [AnswerSource] = []
    /// The blocks of replies before this one, when it paused, and of this one by their place.
    private var earlier: [[String: Any]] = []
    private var blocks: [Int: [String: Any]] = [:]
    private var inputs: [Int: String] = [:]
    /// A tool was used since the last words, so what comes next starts a new paragraph.
    private var isAfterTool = false

    public init() {}

    public var cutOff: Bool { stopReason == "max_tokens" }

    /// What to send back to carry on, or nil when it has stopped for good.
    public var paused: [[String: Any]]? {
        stopReason == "pause_turn" ? earlier + blocks.keys.sorted().compactMap { blocks[$0] } : nil
    }

    /// Cited first, then opened, then only found, each page once.
    public var sources: [AnswerSource] {
        let first = cited + opened
        var seen = Set<String>()
        return (first.isEmpty ? returned : first + returned).filter { seen.insert(WebSearch.pageKey($0.url)).inserted }
    }

    /// Starts the next request's reply after a pause. Each request's use is counted apart.
    public mutating func carryOn() {
        earlier += blocks.keys.sorted().compactMap { blocks[$0] }
        blocks = [:]
        inputs = [:]
        stopReason = nil
        finished = false
        usage = UsageMeter(kind: .claude)
    }

    public mutating func read(_ line: String) throws -> Event? {
        var line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        // Server-sent events: only the data lines matter, and each holds one JSON object.
        guard line.hasPrefix("data:") else { return nil }
        line = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard let data = line.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        usage.read(json)
        if let error = json["error"] as? [String: Any] {
            let busy = ["overloaded_error", "rate_limit_error"].contains(error["type"] as? String ?? "")
            throw BrainError.provider(status: busy ? 429 : 500, message: String((error["message"] as? String ?? "").prefix(300)))
        }
        let index = json["index"] as? Int ?? 0
        switch json["type"] as? String {
        case "content_block_start":
            guard let block = json["content_block"] as? [String: Any] else { return nil }
            blocks[index] = block
            return started(block)
        case "content_block_delta":
            guard let delta = json["delta"] as? [String: Any] else { return nil }
            return added(delta, at: index)
        case "content_block_stop":
            return stopped(index)
        case "message_delta":
            if let reason = (json["delta"] as? [String: Any])?["stop_reason"] as? String { stopReason = reason }
            return nil
        case "message_stop":
            finished = true
            return nil
        default:
            return nil
        }
    }

    private mutating func started(_ block: [String: Any]) -> Event? {
        switch block["type"] as? String {
        case "text":
            for citation in block["citations"] as? [[String: Any]] ?? [] { cite(citation) }
            return write(block["text"] as? String ?? "")
        case "web_search_tool_result":
            // A list of results, or one error object.
            for result in block["content"] as? [[String: Any]] ?? [] {
                if let url = result["url"] as? String, let source = AnswerSource(url: url, title: result["title"] as? String) {
                    returned.append(source)
                }
            }
            isAfterTool = true
        case "web_fetch_tool_result":
            let result = block["content"] as? [String: Any]
            let title = (result?["content"] as? [String: Any])?["title"] as? String
            if let url = result?["url"] as? String, let source = AnswerSource(url: url, title: title) { opened.append(source) }
            isAfterTool = true
        case "server_tool_use":
            isAfterTool = true
        default:
            break
        }
        return nil
    }

    private mutating func added(_ delta: [String: Any], at index: Int) -> Event? {
        var block = blocks[index] ?? [:]
        defer { blocks[index] = block }
        switch delta["type"] as? String {
        case "text_delta":
            let words = delta["text"] as? String ?? ""
            block["text"] = (block["text"] as? String ?? "") + words
            return write(words)
        case "input_json_delta":
            inputs[index, default: ""] += delta["partial_json"] as? String ?? ""
        case "citations_delta":
            if let citation = delta["citation"] as? [String: Any] {
                block["citations"] = (block["citations"] as? [[String: Any]] ?? []) + [citation]
                cite(citation)
            }
        case "thinking_delta":
            block["thinking"] = (block["thinking"] as? String ?? "") + (delta["thinking"] as? String ?? "")
        case "signature_delta":
            block["signature"] = (block["signature"] as? String ?? "") + (delta["signature"] as? String ?? "")
        default:
            break
        }
        return nil
    }

    private mutating func stopped(_ index: Int) -> Event? {
        guard var block = blocks[index], block["type"] as? String == "server_tool_use" else { return nil }
        if let written = inputs[index], let data = written.data(using: .utf8),
           let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            block["input"] = input
            blocks[index] = block
        }
        let input = block["input"] as? [String: Any]
        if block["name"] as? String == "web_search", let query = input?["query"] as? String, !query.isEmpty {
            searched.append(query)
            return .step(.searching(query))
        }
        if block["name"] as? String == "web_fetch", let url = input?["url"] as? String, let host = URL(string: url)?.host {
            return .step(.reading(WebSearch.bareHost(host)))
        }
        return nil
    }

    private mutating func write(_ words: String) -> Event? {
        guard !words.isEmpty else { return nil }
        if isAfterTool, !text.isEmpty, !text.hasSuffix("\n") { text += "\n\n" }
        isAfterTool = false
        text += words
        return .words
    }

    /// A search's citation names its page. A fetched page's names only its title, and that page is in `opened`.
    private mutating func cite(_ citation: [String: Any]) {
        guard let url = citation["url"] as? String,
              let source = AnswerSource(url: url, title: citation["title"] as? String) else { return }
        cited.append(source)
    }
}
